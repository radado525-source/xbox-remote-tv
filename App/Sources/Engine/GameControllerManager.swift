import CoreHaptics
import Foundation
import GameController
import XboxRemoteCore

@MainActor
public final class GameControllerManager: ObservableObject {
    @Published public private(set) var connectedControllerName: String?
    @Published public private(set) var isXboxControllerConnected: Bool = false
    @Published public private(set) var connectedControllersCount: Int = 0
    @Published public private(set) var isSiriRemoteOnly: Bool = false

    public var onGamepadStateSampled: ((GamepadInputState) -> Void)?
    public var onToggleOverlayRequested: (() -> Void)?

    private let mapper = ControllerInputMapper()
    private var activeController: GCController?
    private var pollTimer: DispatchSourceTimer?
    private let pollQueue = DispatchQueue(label: "com.xboxremotetv.controller.poll", qos: .userInteractive)

    private var hapticsEngines: [GCHapticsLocality: CHHapticEngine] = [:]
    private let deadzoneStore = ThreadSafeDeadzone(0.08)
    private var hapticsEnabled: Bool = true
    private var isStreamingCaptureActive: Bool = false

    public init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleControllerDidConnect(_:)),
            name: .GCControllerDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleControllerDidDisconnect(_:)),
            name: .GCControllerDidDisconnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleControllerDidBecomeCurrent(_:)),
            name: .GCControllerDidBecomeCurrent,
            object: nil
        )

        GCController.shouldMonitorBackgroundEvents = false
        GCController.startWirelessControllerDiscovery(completionHandler: nil)
        refreshControllers()
    }

    deinit {
        pollTimer?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    public func refreshControllers() {
        let all = GCController.controllers()
        let fullGamepads = all.filter { $0.extendedGamepad != nil }
        connectedControllersCount = fullGamepads.count

        if let preferred = fullGamepads.first(where: { $0.extendedGamepad is GCXboxGamepad }) ?? fullGamepads.first {
            bindActiveController(preferred)
            isSiriRemoteOnly = false
        } else {
            activeController = nil
            connectedControllerName = nil
            isXboxControllerConnected = false
            isSiriRemoteOnly = !all.isEmpty
            teardownHaptics()
        }
    }

    public func startContinuousStreamingCapture(settings: StreamingQualitySettings) {
        deadzoneStore.set(settings.stickDeadzone)
        self.hapticsEnabled = settings.enableHaptics
        self.isStreamingCaptureActive = true

        stopPollingTimer()
        let hz = max(60, min(250, settings.controllerPollingHz))
        let intervalNs = Int(1_000_000_000 / hz)

        let timer = DispatchSource.makeTimerSource(queue: pollQueue)
        timer.schedule(deadline: .now(), repeating: .nanoseconds(intervalNs), leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            self?.sampleAndDispatchController()
        }
        timer.resume()
        self.pollTimer = timer
    }

    public func stopContinuousStreamingCapture() {
        isStreamingCaptureActive = false
        stopPollingTimer()
    }

    public func sendSyntheticXboxGuideButton() {
        mapper.triggerSyntheticNexusPulse(frameCount: 15)
    }

    public func playVibration(_ report: VibrationFeedbackReport) {
        guard hapticsEnabled else { return }

        let durationSec = max(0.03, min(2.5, Double(report.durationMs) / 1_000.0))
        if report.leftMotorPercent > 0.01 {
            playTransientOrContinuousHaptic(locality: .leftHandle, intensity: report.leftMotorPercent, duration: durationSec)
        }
        if report.rightMotorPercent > 0.01 {
            playTransientOrContinuousHaptic(locality: .rightHandle, intensity: report.rightMotorPercent, duration: durationSec)
        }
        if report.leftTriggerMotorPercent > 0.01 {
            playTransientOrContinuousHaptic(locality: .leftTrigger, intensity: report.leftTriggerMotorPercent, duration: durationSec)
        }
        if report.rightTriggerMotorPercent > 0.01 {
            playTransientOrContinuousHaptic(locality: .rightTrigger, intensity: report.rightTriggerMotorPercent, duration: durationSec)
        }
    }

    // MARK: - Private Controller Binding & Sampling

    private func bindActiveController(_ controller: GCController) {
        guard activeController !== controller else { return }
        activeController = controller
        connectedControllerName = controller.vendorName ?? "Wireless Controller"
        isXboxControllerConnected = (controller.extendedGamepad is GCXboxGamepad)
            || (controller.productCategory.lowercased().contains("xbox"))

        controller.extendedGamepad?.valueChangedHandler = { [weak self] _, _ in
            guard let self, self.isStreamingCaptureActive else { return }
            self.pollQueue.async {
                self.sampleAndDispatchController()
            }
        }

        prepareHaptics(for: controller)
    }

    nonisolated private func sampleAndDispatchController() {
        // Snapshot GCExtendedGamepad thread-safely via capture()
        guard let gamepad = currentExtendedGamepadSnapshot() else { return }

        let xboxPad = gamepad as? GCXboxGamepad
        let guidePressed = xboxPad?.buttonHome?.isPressed ?? gamepad.buttonHome?.isPressed ?? false

        let raw = RawGamepadSnapshot(
            a: gamepad.buttonA.isPressed,
            b: gamepad.buttonB.isPressed,
            x: gamepad.buttonX.isPressed,
            y: gamepad.buttonY.isPressed,
            dpadUp: gamepad.dpad.up.isPressed,
            dpadDown: gamepad.dpad.down.isPressed,
            dpadLeft: gamepad.dpad.left.isPressed,
            dpadRight: gamepad.dpad.right.isPressed,
            leftShoulder: gamepad.leftShoulder.isPressed,
            rightShoulder: gamepad.rightShoulder.isPressed,
            leftThumbClick: gamepad.leftThumbstickButton?.isPressed ?? false,
            rightThumbClick: gamepad.rightThumbstickButton?.isPressed ?? false,
            menu: gamepad.buttonMenu.isPressed,
            view: gamepad.buttonOptions?.isPressed ?? false,
            guide: guidePressed,
            leftThumbX: gamepad.leftThumbstick.xAxis.value,
            leftThumbY: gamepad.leftThumbstick.yAxis.value,
            rightThumbX: gamepad.rightThumbstick.xAxis.value,
            rightThumbY: gamepad.rightThumbstick.yAxis.value,
            leftTrigger: gamepad.leftTrigger.value,
            rightTrigger: gamepad.rightTrigger.value
        )

        let (mappedState, specialAction) = mapper.mapSnapshot(
            raw,
            gamepadIndex: 0,
            deadzone: currentDeadzoneValue(),
            timestampSeconds: CFAbsoluteTimeGetCurrent()
        )

        dispatchSampledState(mappedState, action: specialAction)
    }

    nonisolated private func currentExtendedGamepadSnapshot() -> GCExtendedGamepad? {
        let controllers = GCController.controllers()
        let selected = controllers.first(where: { $0.extendedGamepad is GCXboxGamepad })
            ?? controllers.first(where: { $0.extendedGamepad != nil })
        return selected?.extendedGamepad?.capture()
    }

    nonisolated private func currentDeadzoneValue() -> Float {
        deadzoneStore.get()
    }

    nonisolated private func dispatchSampledState(_ state: GamepadInputState, action: ControllerSpecialAction) {
        Task { @MainActor [weak self] in
            guard let self, self.isStreamingCaptureActive else { return }
            self.onGamepadStateSampled?(state)
            if action == .toggleStreamOverlay {
                self.onToggleOverlayRequested?()
            }
        }
    }

    private func stopPollingTimer() {
        pollTimer?.cancel()
        pollTimer = nil
    }

    // MARK: - CoreHaptics 4-Motor Xbox Wireless Controller Rumble

    private func prepareHaptics(for controller: GCController) {
        teardownHaptics()
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let deviceHaptics = controller.haptics else {
            return
        }

        let localities: [GCHapticsLocality] = [.default, .leftHandle, .rightHandle, .leftTrigger, .rightTrigger]
        for locality in localities where deviceHaptics.supportedLocalities.contains(locality) {
            if let engine = deviceHaptics.createEngine(withLocality: locality) {
                engine.isAutoShutdownEnabled = true
                try? engine.start()
                hapticsEngines[locality] = engine
            }
        }
    }

    private func teardownHaptics() {
        for (_, engine) in hapticsEngines {
            engine.stop(completionHandler: nil)
        }
        hapticsEngines.removeAll()
    }

    private func playTransientOrContinuousHaptic(
        locality: GCHapticsLocality,
        intensity: Float,
        duration: TimeInterval
    ) {
        guard let engine = hapticsEngines[locality] ?? hapticsEngines[.default] else { return }

        let clampedIntensity = min(1.0, max(0.05, intensity))
        let event = CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: clampedIntensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.45)
            ],
            relativeTime: 0,
            duration: duration
        )

        guard let pattern = try? CHHapticPattern(events: [event], parameters: []),
              let player = try? engine.makePlayer(with: pattern) else {
            return
        }
        try? engine.start()
        try? player.start(atTime: CHHapticTimeImmediate)
    }

    // MARK: - Notifications

    @objc private func handleControllerDidConnect(_ notification: Notification) {
        refreshControllers()
    }

    @objc private func handleControllerDidDisconnect(_ notification: Notification) {
        refreshControllers()
    }

    @objc private func handleControllerDidBecomeCurrent(_ notification: Notification) {
        refreshControllers()
    }
}

private final class ThreadSafeDeadzone: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Float

    init(_ initial: Float) {
        self.value = initial
    }

    func get() -> Float {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Float) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}
