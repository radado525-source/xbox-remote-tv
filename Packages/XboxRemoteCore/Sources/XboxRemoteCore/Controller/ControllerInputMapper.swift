import Foundation

public struct RawGamepadSnapshot: Equatable, Sendable {
    public var a: Bool
    public var b: Bool
    public var x: Bool
    public var y: Bool
    public var dpadUp: Bool
    public var dpadDown: Bool
    public var dpadLeft: Bool
    public var dpadRight: Bool
    public var leftShoulder: Bool
    public var rightShoulder: Bool
    public var leftThumbClick: Bool
    public var rightThumbClick: Bool
    public var menu: Bool
    public var view: Bool
    public var guide: Bool
    public var leftThumbX: Float
    public var leftThumbY: Float
    public var rightThumbX: Float
    public var rightThumbY: Float
    public var leftTrigger: Float
    public var rightTrigger: Float

    public init(
        a: Bool = false,
        b: Bool = false,
        x: Bool = false,
        y: Bool = false,
        dpadUp: Bool = false,
        dpadDown: Bool = false,
        dpadLeft: Bool = false,
        dpadRight: Bool = false,
        leftShoulder: Bool = false,
        rightShoulder: Bool = false,
        leftThumbClick: Bool = false,
        rightThumbClick: Bool = false,
        menu: Bool = false,
        view: Bool = false,
        guide: Bool = false,
        leftThumbX: Float = 0,
        leftThumbY: Float = 0,
        rightThumbX: Float = 0,
        rightThumbY: Float = 0,
        leftTrigger: Float = 0,
        rightTrigger: Float = 0
    ) {
        self.a = a
        self.b = b
        self.x = x
        self.y = y
        self.dpadUp = dpadUp
        self.dpadDown = dpadDown
        self.dpadLeft = dpadLeft
        self.dpadRight = dpadRight
        self.leftShoulder = leftShoulder
        self.rightShoulder = rightShoulder
        self.leftThumbClick = leftThumbClick
        self.rightThumbClick = rightThumbClick
        self.menu = menu
        self.view = view
        self.guide = guide
        self.leftThumbX = leftThumbX
        self.leftThumbY = leftThumbY
        self.rightThumbX = rightThumbX
        self.rightThumbY = rightThumbY
        self.leftTrigger = leftTrigger
        self.rightTrigger = rightTrigger
    }
}

public enum ControllerSpecialAction: Equatable, Sendable {
    case none
    case toggleStreamOverlay
}

public final class ControllerInputMapper: @unchecked Sendable {
    private let lock = NSLock()
    private var chordStartTimestamp: TimeInterval?
    private var chordTriggeredOverlay = false
    private var syntheticNexusFramesRemaining: Int = 0

    public var overlayHoldDurationSeconds: TimeInterval = 0.9

    public init() {}

    /// Queues a synthetic Xbox Guide (Nexus) button pulse (used from the in-stream HUD or quick chord).
    public func triggerSyntheticNexusPulse(frameCount: Int = 12) {
        lock.lock()
        defer { lock.unlock() }
        syntheticNexusFramesRemaining = max(syntheticNexusFramesRemaining, frameCount)
    }

    public func mapSnapshot(
        _ raw: RawGamepadSnapshot,
        gamepadIndex: UInt8 = 0,
        deadzone: Float = 0.08,
        timestampSeconds: TimeInterval
    ) -> (state: GamepadInputState, action: ControllerSpecialAction) {
        lock.lock()
        defer { lock.unlock() }

        var action: ControllerSpecialAction = .none
        var suppressMenuAndView = false

        // View + Menu chord handling on tvOS:
        // - Hold >= 0.9s -> summon in-stream HUD / Disconnect overlay
        // - Quick tap (< 0.9s) and release -> send synthetic Xbox Guide (Nexus) press
        if raw.menu && raw.view {
            suppressMenuAndView = true
            if let start = chordStartTimestamp {
                if !chordTriggeredOverlay && (timestampSeconds - start) >= overlayHoldDurationSeconds {
                    chordTriggeredOverlay = true
                    action = .toggleStreamOverlay
                }
            } else {
                chordStartTimestamp = timestampSeconds
                chordTriggeredOverlay = false
            }
        } else if chordStartTimestamp != nil {
            if !chordTriggeredOverlay {
                syntheticNexusFramesRemaining = max(syntheticNexusFramesRemaining, 10)
            }
            chordStartTimestamp = nil
            chordTriggeredOverlay = false
        }

        var buttons: GamepadButtonMask = []
        if raw.a { buttons.insert(.a) }
        if raw.b { buttons.insert(.b) }
        if raw.x { buttons.insert(.x) }
        if raw.y { buttons.insert(.y) }
        if raw.dpadUp { buttons.insert(.dpadUp) }
        if raw.dpadDown { buttons.insert(.dpadDown) }
        if raw.dpadLeft { buttons.insert(.dpadLeft) }
        if raw.dpadRight { buttons.insert(.dpadRight) }
        if raw.leftShoulder { buttons.insert(.leftShoulder) }
        if raw.rightShoulder { buttons.insert(.rightShoulder) }
        if raw.leftThumbClick { buttons.insert(.leftThumb) }
        if raw.rightThumbClick { buttons.insert(.rightThumb) }

        if !suppressMenuAndView {
            if raw.menu { buttons.insert(.menu) }
            if raw.view { buttons.insert(.view) }
        }

        if raw.guide || syntheticNexusFramesRemaining > 0 {
            buttons.insert(.nexus)
            if syntheticNexusFramesRemaining > 0 {
                syntheticNexusFramesRemaining -= 1
            }
        }

        let (lx, ly) = Self.applyRadialDeadzone(x: raw.leftThumbX, y: raw.leftThumbY, deadzone: deadzone)
        let (rx, ry) = Self.applyRadialDeadzone(x: raw.rightThumbX, y: raw.rightThumbY, deadzone: deadzone)
        let lt = Self.clampUnitPositive(raw.leftTrigger)
        let rt = Self.clampUnitPositive(raw.rightTrigger)

        let state = GamepadInputState(
            gamepadIndex: gamepadIndex,
            buttons: buttons,
            leftThumbX: lx,
            leftThumbY: ly,
            rightThumbX: rx,
            rightThumbY: ry,
            leftTrigger: lt,
            rightTrigger: rt
        )

        return (state, action)
    }

    /// Applies a smooth radial deadzone that rescales values beyond the deadzone smoothly across `[0, 1]` without axial snapping.
    public static func applyRadialDeadzone(
        x: Float,
        y: Float,
        deadzone: Float
    ) -> (Float, Float) {
        guard x.isFinite, y.isFinite else { return (0, 0) }
        let clampedDZ = min(0.45, max(0, deadzone))
        let magnitude = hypot(x, y)
        guard magnitude > clampedDZ, magnitude > 0.0001 else {
            return (0, 0)
        }

        let normalizedMagnitude = min(1.0, (magnitude - clampedDZ) / (1.0 - clampedDZ))
        let scale = normalizedMagnitude / magnitude
        let outX = min(1.0, max(-1.0, x * scale))
        let outY = min(1.0, max(-1.0, y * scale))
        return (outX, outY)
    }

    public static func clampUnitPositive(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return min(1.0, max(0.0, value))
    }
}
