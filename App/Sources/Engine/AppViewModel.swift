import Foundation
import LiveKitWebRTC
import SwiftUI
import XboxRemoteCore

public enum RemotePlayPhase: Equatable, Sendable {
    case idle
    case wakingConsole(String)
    case provisioningSession(String)
    case authenticatingConsole
    case negotiatingWebRTC
    case streaming
    case reconnecting(attempt: Int, detail: String)
    case failed(String)

    public var statusTitle: String {
        switch self {
        case .idle:
            return "Ready to Connect"
        case .wakingConsole(let name):
            return "Waking \(name)…"
        case .provisioningSession(let state):
            return "Starting Session (\(state))…"
        case .authenticatingConsole:
            return "Authorizing Xbox Series S…"
        case .negotiatingWebRTC:
            return "Establishing Audio & Video Stream…"
        case .streaming:
            return "Streaming Live"
        case .reconnecting(let attempt, let detail):
            return "Reconnecting (Attempt \(attempt)) — \(detail)"
        case .failed(let message):
            return "Connection Error: \(message)"
        }
    }

    public var isActiveOrConnecting: Bool {
        switch self {
        case .idle, .failed:
            return false
        default:
            return true
        }
    }
}

@MainActor
public final class AppViewModel: ObservableObject {
    // Authentication & Account State
    @Published public private(set) var isCheckingSavedSession: Bool = true
    @Published public private(set) var credentials: XboxSessionCredentials?
    @Published public private(set) var userProfile: XboxUserProfile?
    @Published public private(set) var activeDeviceCode: DeviceCodeResponse?
    @Published public private(set) var isPollingDeviceCode: Bool = false
    @Published public var authErrorMessage: String?

    // Console Discovery & Recent Games
    @Published public private(set) var consoles: [XboxConsole] = []
    @Published public var selectedConsoleId: String?
    @Published public private(set) var recentTitles: [RecentGameTitle] = []
    @Published public private(set) var isRefreshingDashboard: Bool = false
    @Published public var dashboardBannerMessage: String?

    // Streaming & Diagnostics State
    @Published public var qualitySettings: StreamingQualitySettings {
        didSet { qualitySettings.save() }
    }
    @Published public private(set) var streamPhase: RemotePlayPhase = .idle
    @Published public private(set) var activeVideoTrack: LKRTCVideoTrack?
    @Published public private(set) var streamStatistics = StreamStatisticsSnapshot()
    @Published public var isPresentingStreamScreen: Bool = false
    @Published public var isStreamHUDVisible: Bool = false
    @Published public private(set) var diagnosticResults: [EndpointProbeResult] = []
    @Published public private(set) var isRunningDiagnostics: Bool = false

    public let controllerManager = GameControllerManager()

    private let tokenStore: TokenStoreProtocol
    private let authenticator: MicrosoftDeviceAuthenticator
    private let discoveryService: XboxConsoleDiscoveryService
    private let diagnosticsService: NetworkDiagnosticsService
    private let reconnectionPolicy = ReconnectionPolicy()

    private var deviceCodeTask: Task<Void, Never>?
    private var streamConnectTask: Task<Void, Never>?
    private var keepaliveTask: Task<Void, Never>?
    private var recoveryTask: Task<Void, Never>?

    private var signalingClient: XboxSignalingClient?
    private var webRTCClient: XboxWebRTCClient?
    private var activeSessionPath: String?
    private var activeConsole: XboxConsole?
    private var iceRestartCount: Int = 0
    private var fullReconnectCount: Int = 0
    private var isUserInitiatedStop: Bool = false

    public init(
        tokenStore: TokenStoreProtocol = KeychainTokenStore(),
        httpClient: HTTPClientProtocol = URLSessionHTTPClient()
    ) {
        self.tokenStore = tokenStore
        self.authenticator = MicrosoftDeviceAuthenticator(httpClient: httpClient, tokenStore: tokenStore)
        self.discoveryService = XboxConsoleDiscoveryService(httpClient: httpClient)
        self.diagnosticsService = NetworkDiagnosticsService(httpClient: httpClient)
        self.qualitySettings = StreamingQualitySettings.load()

        controllerManager.onGamepadStateSampled = { [weak self] state in
            self?.webRTCClient?.enqueueGamepadState(state)
        }
        controllerManager.onToggleOverlayRequested = { [weak self] in
            guard let self, self.isPresentingStreamScreen else { return }
            self.isStreamHUDVisible.toggle()
        }
    }

    public var selectedConsole: XboxConsole? {
        if let id = selectedConsoleId,
           let match = consoles.first(where: { $0.serverId == id }) {
            return match
        }
        return consoles.first
    }

    public var isSignedIn: Bool {
        credentials != nil
    }

    // MARK: - Startup & Authentication

    public func bootstrapOnAppear() async {
        guard isCheckingSavedSession else { return }
        defer { isCheckingSavedSession = false }

        do {
            if let restored = try await authenticator.restoreSession() {
                self.credentials = restored
                await refreshDashboard()
            }
        } catch {
            self.authErrorMessage = error.localizedDescription
        }
    }

    public func beginDeviceCodeSignIn() {
        deviceCodeTask?.cancel()
        authErrorMessage = nil
        activeDeviceCode = nil
        isPollingDeviceCode = true

        deviceCodeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let code = try await self.authenticator.requestDeviceCode()
                guard !Task.isCancelled else { return }
                self.activeDeviceCode = code

                let storedTokens = try await self.authenticator.pollForOAuthTokens(deviceCode: code)
                guard !Task.isCancelled else { return }

                let sessionCreds = try await self.authenticator.buildSessionCredentials(from: storedTokens)
                guard !Task.isCancelled else { return }

                self.credentials = sessionCreds
                self.activeDeviceCode = nil
                self.isPollingDeviceCode = false
                await self.refreshDashboard()
            } catch is CancellationError {
                self.isPollingDeviceCode = false
            } catch {
                self.isPollingDeviceCode = false
                self.authErrorMessage = error.localizedDescription
            }
        }
    }

    public func cancelDeviceCodeSignIn() {
        deviceCodeTask?.cancel()
        deviceCodeTask = nil
        activeDeviceCode = nil
        isPollingDeviceCode = false
    }

    public func signOut() {
        Task {
            await disconnectStream()
            cancelDeviceCodeSignIn()
            try? await authenticator.logout()
            credentials = nil
            userProfile = nil
            consoles = []
            recentTitles = []
            selectedConsoleId = nil
            authErrorMessage = nil
            dashboardBannerMessage = nil
        }
    }

    // MARK: - Console Discovery, Wake-Up & Recent Titles

    public func refreshDashboard() async {
        guard var creds = credentials else { return }
        isRefreshingDashboard = true
        dashboardBannerMessage = nil
        defer { isRefreshingDashboard = false }

        do {
            if creds.isXHomeTokenExpired() {
                creds = try await authenticator.buildSessionCredentials(from: creds.oauthTokens)
                self.credentials = creds
            }

            async let consolesTask = discoveryService.discoverConsoles(credentials: creds)
            async let profileTask = discoveryService.fetchUserProfile(webToken: creds.webToken)

            let discoveredConsoles = try await consolesTask
            self.consoles = discoveredConsoles
            if selectedConsoleId == nil || !discoveredConsoles.contains(where: { $0.serverId == selectedConsoleId }) {
                selectedConsoleId = discoveredConsoles.first?.serverId
            }

            if let profile = try? await profileTask {
                self.userProfile = profile
                self.recentTitles = (try? await discoveryService.fetchRecentTitles(
                    webToken: creds.webToken,
                    xuid: profile.xuid
                )) ?? []
            } else {
                self.recentTitles = (try? await discoveryService.fetchRecentTitles(webToken: creds.webToken)) ?? []
            }

            if discoveredConsoles.isEmpty {
                dashboardBannerMessage = "No consoles found. Enable 'Remote features' on your Xbox Series S under Settings → Devices & connections → Remote features."
            }
        } catch {
            dashboardBannerMessage = error.localizedDescription
        }
    }

    public func wakeSelectedConsole() async {
        guard let console = selectedConsole, let creds = credentials else { return }
        dashboardBannerMessage = "Sending Instant-On wake command to \(console.deviceName)…"
        do {
            let updated = try await discoveryService.wakeAndWaitUntilReady(
                consoleId: console.serverId,
                credentials: creds,
                maxAttempts: 10,
                pollIntervalSeconds: 2
            )
            if let idx = consoles.firstIndex(where: { $0.serverId == updated.serverId }) {
                consoles[idx] = updated
            }
            dashboardBannerMessage = "\(updated.deviceName) is now \(updated.powerState.displayLabel)."
        } catch {
            dashboardBannerMessage = "Wake command sent, waiting for console: \(error.localizedDescription)"
        }
    }

    // MARK: - Network Diagnostics

    public func runNetworkDiagnostics() async {
        isRunningDiagnostics = true
        defer { isRunningDiagnostics = false }
        let gateway = credentials?.xHomeToken.defaultRegion?.normalizedBaseURL
        diagnosticResults = await diagnosticsService.runDiagnostics(regionalGatewayURL: gateway)
    }

    // MARK: - Remote Play Session Lifecycle

    public func connectAndStream(console: XboxConsole? = nil) {
        guard let target = console ?? selectedConsole else {
            dashboardBannerMessage = "Select an Xbox console first."
            return
        }

        streamConnectTask?.cancel()
        recoveryTask?.cancel()
        isUserInitiatedStop = false
        iceRestartCount = 0
        fullReconnectCount = 0
        activeConsole = target
        isStreamHUDVisible = false
        isPresentingStreamScreen = true

        streamConnectTask = Task { [weak self] in
            await self?.establishRemotePlaySession(for: target, isReconnect: false)
        }
    }

    public func disconnectStream() async {
        isUserInitiatedStop = true
        streamConnectTask?.cancel()
        recoveryTask?.cancel()
        keepaliveTask?.cancel()
        keepaliveTask = nil

        controllerManager.stopContinuousStreamingCapture()

        let pathToStop = activeSessionPath
        let clientToStop = signalingClient
        let resolution = qualitySettings.resolution

        activeSessionPath = nil
        signalingClient = nil
        activeVideoTrack = nil

        webRTCClient?.close()
        webRTCClient = nil

        streamPhase = .idle
        isStreamHUDVisible = false
        isPresentingStreamScreen = false

        if let pathToStop, let clientToStop {
            try? await clientToStop.stopSession(sessionPath: pathToStop, resolution: resolution)
        }
    }

    public func sendXboxGuideFromHUD() {
        controllerManager.sendSyntheticXboxGuideButton()
        isStreamHUDVisible = false
    }

    public func forceKeyframeFromHUD() {
        webRTCClient?.requestVideoKeyframe()
        isStreamHUDVisible = false
    }

    public func triggerManualReconnect() {
        guard let target = activeConsole ?? selectedConsole else { return }
        isStreamHUDVisible = false
        streamConnectTask?.cancel()
        recoveryTask?.cancel()
        streamConnectTask = Task { [weak self] in
            await self?.teardownCurrentTransportOnly()
            await self?.establishRemotePlaySession(for: target, isReconnect: true)
        }
    }

    // MARK: - Private Session Establishment & Recovery

    private func establishRemotePlaySession(for console: XboxConsole, isReconnect: Bool) async {
        guard var creds = credentials else {
            streamPhase = .failed("Not signed into Xbox Live.")
            return
        }

        do {
            if creds.isXHomeTokenExpired() {
                creds = try await authenticator.buildSessionCredentials(from: creds.oauthTokens)
                self.credentials = creds
            }

            // Wake console automatically if currently in Standby / Off
            if !console.powerState.isReadyToStream && !isReconnect {
                streamPhase = .wakingConsole(console.deviceName)
                _ = try? await discoveryService.wakeAndWaitUntilReady(
                    consoleId: console.serverId,
                    credentials: creds,
                    maxAttempts: 12,
                    pollIntervalSeconds: 2
                )
            }

            try Task.checkCancellation()

            let authenticatorRef = self.authenticator
            let latestOAuth = creds.oauthTokens
            let signaling = try XboxSignalingClient.from(
                credentials: creds,
                tokenRefreshHandler: {
                    let refreshed = try await authenticatorRef.buildSessionCredentials(from: latestOAuth)
                    guard let url = refreshed.xHomeToken.defaultRegion?.normalizedBaseURL else {
                        throw XboxSignalingError.missingBaseRegionURL
                    }
                    return (url, refreshed.xHomeToken.gsToken)
                }
            )
            self.signalingClient = signaling

            streamPhase = .provisioningSession("Requesting")
            let startResult = try await signaling.startHomeSession(
                consoleServerId: console.serverId,
                settings: qualitySettings
            )
            let sessionPath = startResult.normalizedPath
            self.activeSessionPath = sessionPath

            try await signaling.waitUntilProvisioned(
                sessionPath: sessionPath,
                resolution: qualitySettings.resolution,
                transferTokenProvider: {
                    try await authenticatorRef.fetchConsoleTransferToken(refreshToken: latestOAuth.refreshToken)
                },
                onStateChanged: { [weak self] state in
                    await MainActor.run {
                        guard let self else { return }
                        if state == .readyToConnect {
                            self.streamPhase = .authenticatingConsole
                        } else {
                            self.streamPhase = .provisioningSession(state.rawValue)
                        }
                    }
                }
            )

            try Task.checkCancellation()
            streamPhase = .negotiatingWebRTC

            let rtc = XboxWebRTCClient(settings: qualitySettings)
            rtc.delegate = self
            try rtc.prepareConnection()
            self.webRTCClient = rtc

            let offerSDP = try await rtc.createMutatedOffer()
            let sdpAnswer = try await signaling.exchangeSDP(
                sessionPath: sessionPath,
                offerSDP: offerSDP,
                resolution: qualitySettings.resolution
            )
            try await rtc.setRemoteAnswer(sdp: sdpAnswer.sdp)

            let localICE = await rtc.gatherLocalICECandidates(timeoutSeconds: 2.2)
            let remoteICE = try await signaling.exchangeICE(
                sessionPath: sessionPath,
                localCandidates: localICE,
                preferIPv6: qualitySettings.preferIPv6,
                resolution: qualitySettings.resolution
            )

            // If a LAN host candidate is prioritized first, feed it first and follow shortly with fallback candidates
            if remoteICE.count > 1, remoteICE.first?.preferLan == true {
                await rtc.addRemoteICECandidates([remoteICE[0]])
                let fallbacks = Array(remoteICE.dropFirst())
                Task { [weak rtc] in
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    await rtc?.addRemoteICECandidates(fallbacks)
                }
            } else {
                await rtc.addRemoteICECandidates(remoteICE)
            }

            controllerManager.startContinuousStreamingCapture(settings: qualitySettings)
            startKeepaliveLoop(sessionPath: sessionPath, signaling: signaling)
        } catch is CancellationError {
            return
        } catch {
            if !isUserInitiatedStop {
                handleTransportFailure(reason: error.localizedDescription, isTransientDisconnect: false)
            }
        }
    }

    private func startKeepaliveLoop(sessionPath: String, signaling: XboxSignalingClient) {
        keepaliveTask?.cancel()
        let resolution = qualitySettings.resolution
        keepaliveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30 * 1_000_000_000)
                guard !Task.isCancelled else { break }
                do {
                    try await signaling.sendKeepalive(sessionPath: sessionPath, resolution: resolution)
                } catch {
                    await MainActor.run {
                        self?.keepaliveTask?.cancel()
                    }
                    break
                }
            }
        }
    }

    private func teardownCurrentTransportOnly() async {
        keepaliveTask?.cancel()
        keepaliveTask = nil
        controllerManager.stopContinuousStreamingCapture()

        let oldPath = activeSessionPath
        let oldSignaling = signalingClient
        let res = qualitySettings.resolution
        activeSessionPath = nil
        activeVideoTrack = nil

        webRTCClient?.close()
        webRTCClient = nil

        if let oldPath, let oldSignaling {
            try? await oldSignaling.stopSession(sessionPath: oldPath, resolution: res)
        }
    }

    private func handleTransportFailure(reason: String, isTransientDisconnect: Bool) {
        guard !isUserInitiatedStop, let targetConsole = activeConsole else { return }

        let action = reconnectionPolicy.nextAction(
            isTransientDisconnect: isTransientDisconnect,
            iceRestartCount: iceRestartCount,
            fullReconnectCount: fullReconnectCount,
            autoReconnectEnabled: qualitySettings.autoReconnect
        )

        recoveryTask?.cancel()
        switch action {
        case .waitGracePeriod(let seconds):
            recoveryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard let self, !Task.isCancelled, !self.isUserInitiatedStop else { return }
                if self.streamPhase != .streaming {
                    self.handleTransportFailure(reason: reason, isTransientDisconnect: false)
                }
            }

        case .attemptICERestart(let attempt, let delay):
            iceRestartCount = attempt
            streamPhase = .reconnecting(attempt: attempt, detail: "Restarting ICE transport")
            recoveryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, !Task.isCancelled, !self.isUserInitiatedStop else { return }
                self.webRTCClient?.restartICE()
                try? await Task.sleep(nanoseconds: 3_500_000_000)
                guard !Task.isCancelled, !self.isUserInitiatedStop else { return }
                if self.streamPhase != .streaming {
                    self.handleTransportFailure(reason: "ICE restart timed out", isTransientDisconnect: false)
                }
            }

        case .attemptFullSessionReconnect(let attempt, let delay):
            fullReconnectCount = attempt
            streamPhase = .reconnecting(attempt: attempt, detail: "Re-establishing console session")
            recoveryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self, !Task.isCancelled, !self.isUserInitiatedStop else { return }
                await self.teardownCurrentTransportOnly()
                await self.establishRemotePlaySession(for: targetConsole, isReconnect: true)
            }

        case .giveUp(let finalReason):
            streamPhase = .failed("\(finalReason) (\(reason))")
        }
    }
}

// MARK: - XboxWebRTCClientDelegate

extension AppViewModel: XboxWebRTCClientDelegate {
    public func webRTCClient(_ client: XboxWebRTCClient, didChangeConnectionState state: LKRTCPeerConnectionState) {
        guard client === webRTCClient, !isUserInitiatedStop else { return }
        switch state {
        case .connected:
            iceRestartCount = 0
            fullReconnectCount = 0
            recoveryTask?.cancel()
            streamPhase = .streaming
        case .disconnected:
            if streamPhase == .streaming {
                streamPhase = .reconnecting(attempt: max(1, iceRestartCount + 1), detail: "Network interruption detected")
            }
            handleTransportFailure(reason: "Peer connection temporarily disconnected", isTransientDisconnect: true)
        case .failed:
            handleTransportFailure(reason: "WebRTC peer transport failed", isTransientDisconnect: false)
        default:
            break
        }
    }

    public func webRTCClient(_ client: XboxWebRTCClient, didAttachVideoTrack videoTrack: LKRTCVideoTrack) {
        guard client === webRTCClient else { return }
        self.activeVideoTrack = videoTrack
    }

    public func webRTCClient(_ client: XboxWebRTCClient, didUpdateVideoSize size: CGSize) {
        guard client === webRTCClient else { return }
        streamStatistics.frameWidth = Int(size.width)
        streamStatistics.frameHeight = Int(size.height)
    }

    public func webRTCClient(_ client: XboxWebRTCClient, didReceiveVibration report: VibrationFeedbackReport) {
        controllerManager.playVibration(report)
    }

    public func webRTCClient(_ client: XboxWebRTCClient, didReceiveTitleUpdate titleHexId: String?) {}

    public func webRTCClient(_ client: XboxWebRTCClient, didReceiveServerDisconnect reason: String?) {
        guard !isUserInitiatedStop else { return }
        Task {
            await disconnectStream()
            dashboardBannerMessage = "Xbox Series S ended the Remote Play session."
        }
    }

    public func webRTCClient(_ client: XboxWebRTCClient, didUpdateStatistics snapshot: StreamStatisticsSnapshot) {
        guard client === webRTCClient else { return }
        self.streamStatistics = snapshot
    }

    public func webRTCClient(_ client: XboxWebRTCClient, didRequestChatRenegotiation offerSDP: String) {
        guard let sessionPath = activeSessionPath, let signaling = signalingClient else { return }
        let res = qualitySettings.resolution
        Task { [weak self, weak client] in
            if let answer = try? await signaling.exchangeSDP(
                sessionPath: sessionPath,
                offerSDP: offerSDP,
                isChatRenegotiation: true,
                resolution: res
            ) {
                try? await client?.setRemoteAnswer(sdp: answer.sdp)
            }
            _ = self
        }
    }
}
