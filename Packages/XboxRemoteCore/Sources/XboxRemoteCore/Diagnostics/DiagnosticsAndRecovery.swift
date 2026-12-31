import Foundation

public struct StreamStatisticsSnapshot: Equatable, Sendable {
    public var frameWidth: Int
    public var frameHeight: Int
    public var framesPerSecond: Double
    public var videoBitrateKbps: Double
    public var audioBitrateKbps: Double
    public var roundTripTimeMs: Double
    public var jitterMs: Double
    public var packetsLost: Int64
    public var packetsReceived: Int64
    public var framesDecoded: Int64
    public var framesDropped: Int64
    public var videoCodec: String
    public var audioCodec: String
    public var controllerPollRateHz: Int

    public init(
        frameWidth: Int = 0,
        frameHeight: Int = 0,
        framesPerSecond: Double = 0,
        videoBitrateKbps: Double = 0,
        audioBitrateKbps: Double = 0,
        roundTripTimeMs: Double = 0,
        jitterMs: Double = 0,
        packetsLost: Int64 = 0,
        packetsReceived: Int64 = 0,
        framesDecoded: Int64 = 0,
        framesDropped: Int64 = 0,
        videoCodec: String = "H264",
        audioCodec: String = "opus",
        controllerPollRateHz: Int = 125
    ) {
        self.frameWidth = frameWidth
        self.frameHeight = frameHeight
        self.framesPerSecond = framesPerSecond
        self.videoBitrateKbps = videoBitrateKbps
        self.audioBitrateKbps = audioBitrateKbps
        self.roundTripTimeMs = roundTripTimeMs
        self.jitterMs = jitterMs
        self.packetsLost = packetsLost
        self.packetsReceived = packetsReceived
        self.framesDecoded = framesDecoded
        self.framesDropped = framesDropped
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.controllerPollRateHz = controllerPollRateHz
    }

    public var packetLossPercentage: Double {
        let total = packetsReceived + max(0, packetsLost)
        guard total > 0 else { return 0 }
        return (Double(max(0, packetsLost)) / Double(total)) * 100.0
    }

    public var videoBitrateMbps: Double {
        videoBitrateKbps / 1_000.0
    }

    public var resolutionText: String {
        guard frameWidth > 0, frameHeight > 0 else { return "Negotiating…" }
        return "\(frameWidth)×\(frameHeight)"
    }
}

public struct BitrateSampleAccumulator: Sendable {
    private var previousVideoBytes: UInt64?
    private var previousAudioBytes: UInt64?
    private var previousTimestampSeconds: TimeInterval?

    public init() {}

    public mutating func update(
        videoBytesReceived: UInt64,
        audioBytesReceived: UInt64,
        timestampSeconds: TimeInterval
    ) -> (videoKbps: Double, audioKbps: Double) {
        defer {
            previousVideoBytes = videoBytesReceived
            previousAudioBytes = audioBytesReceived
            previousTimestampSeconds = timestampSeconds
        }

        guard let prevTs = previousTimestampSeconds,
              let prevVideo = previousVideoBytes,
              let prevAudio = previousAudioBytes,
              timestampSeconds > prevTs else {
            return (0, 0)
        }

        let deltaSeconds = timestampSeconds - prevTs
        let videoDelta = videoBytesReceived >= prevVideo ? (videoBytesReceived - prevVideo) : 0
        let audioDelta = audioBytesReceived >= prevAudio ? (audioBytesReceived - prevAudio) : 0

        let videoKbps = (Double(videoDelta) * 8.0) / (deltaSeconds * 1_000.0)
        let audioKbps = (Double(audioDelta) * 8.0) / (deltaSeconds * 1_000.0)
        return (videoKbps, audioKbps)
    }
}

public struct BitrateAdaptationEngine: Sendable {
    public let minBitrateKbps: Int
    public let maxBitrateKbps: Int

    public init(minBitrateKbps: Int = 4_000, maxBitrateKbps: Int = 18_000) {
        self.minBitrateKbps = minBitrateKbps
        self.maxBitrateKbps = maxBitrateKbps
    }

    /// Computes recommended max bitrate (kbps) and whether an immediate IDR keyframe should be requested.
    public func evaluate(
        currentTargetKbps: Int,
        stats: StreamStatisticsSnapshot,
        previousPacketsLost: Int64
    ) -> (recommendedKbps: Int, shouldRequestKeyframe: Bool) {
        let deltaLost = max(0, stats.packetsLost - previousPacketsLost)
        let lossPct = stats.packetLossPercentage

        if deltaLost >= 20 || lossPct >= 3.5 || stats.roundTripTimeMs > 90 {
            let reduced = max(minBitrateKbps, Int(Double(currentTargetKbps) * 0.80))
            return (reduced, deltaLost >= 8)
        }

        if deltaLost > 0 || lossPct >= 1.2 || stats.jitterMs > 25 {
            let slightlyReduced = max(minBitrateKbps, Int(Double(currentTargetKbps) * 0.92))
            return (slightlyReduced, deltaLost >= 5)
        }

        if deltaLost == 0 && stats.roundTripTimeMs < 35 && stats.jitterMs < 12 {
            let increased = min(maxBitrateKbps, currentTargetKbps + 1_000)
            return (increased, false)
        }

        return (min(maxBitrateKbps, max(minBitrateKbps, currentTargetKbps)), false)
    }
}

public enum RecoveryAction: Equatable, Sendable {
    case waitGracePeriod(seconds: TimeInterval)
    case attemptICERestart(attempt: Int, delaySeconds: TimeInterval)
    case attemptFullSessionReconnect(attempt: Int, delaySeconds: TimeInterval)
    case giveUp(reason: String)
}

public struct ReconnectionPolicy: Equatable, Sendable {
    public let maxICERestartAttempts: Int
    public let maxFullReconnectAttempts: Int
    public let baseBackoffSeconds: TimeInterval
    public let maxBackoffSeconds: TimeInterval
    public let transientDisconnectGraceSeconds: TimeInterval

    public init(
        maxICERestartAttempts: Int = 2,
        maxFullReconnectAttempts: Int = 4,
        baseBackoffSeconds: TimeInterval = 1.5,
        maxBackoffSeconds: TimeInterval = 12.0,
        transientDisconnectGraceSeconds: TimeInterval = 3.0
    ) {
        self.maxICERestartAttempts = maxICERestartAttempts
        self.maxFullReconnectAttempts = maxFullReconnectAttempts
        self.baseBackoffSeconds = baseBackoffSeconds
        self.maxBackoffSeconds = maxBackoffSeconds
        self.transientDisconnectGraceSeconds = transientDisconnectGraceSeconds
    }

    public func backoffDelay(forAttempt attempt: Int) -> TimeInterval {
        let exponent = max(0, attempt - 1)
        let raw = baseBackoffSeconds * pow(2.0, Double(exponent))
        return min(maxBackoffSeconds, raw)
    }

    public func nextAction(
        isTransientDisconnect: Bool,
        iceRestartCount: Int,
        fullReconnectCount: Int,
        autoReconnectEnabled: Bool
    ) -> RecoveryAction {
        guard autoReconnectEnabled else {
            return .giveUp(reason: "Automatic reconnection is disabled in Settings.")
        }

        if isTransientDisconnect && iceRestartCount == 0 && fullReconnectCount == 0 {
            return .waitGracePeriod(seconds: transientDisconnectGraceSeconds)
        }

        if iceRestartCount < maxICERestartAttempts {
            let next = iceRestartCount + 1
            return .attemptICERestart(attempt: next, delaySeconds: backoffDelay(forAttempt: next))
        }

        if fullReconnectCount < maxFullReconnectAttempts {
            let next = fullReconnectCount + 1
            return .attemptFullSessionReconnect(attempt: next, delaySeconds: backoffDelay(forAttempt: next))
        }

        return .giveUp(reason: "Connection to Xbox Series S could not be restored after \(maxICERestartAttempts + maxFullReconnectAttempts) recovery attempts.")
    }
}

public struct EndpointProbeResult: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let host: String
    public let reachable: Bool
    public let latencyMs: Double?
    public let statusDescription: String

    public init(
        name: String,
        host: String,
        reachable: Bool,
        latencyMs: Double?,
        statusDescription: String
    ) {
        self.name = name
        self.host = host
        self.reachable = reachable
        self.latencyMs = latencyMs
        self.statusDescription = statusDescription
    }
}

public final class NetworkDiagnosticsService: Sendable {
    private let httpClient: HTTPClientProtocol

    public init(httpClient: HTTPClientProtocol = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    public func runDiagnostics(regionalGatewayURL: URL? = nil) async -> [EndpointProbeResult] {
        var targets: [(String, URL)] = [
            ("Microsoft OAuth (Login)", URL(string: "https://login.microsoftonline.com/consumers/v2.0/.well-known/openid-configuration")!),
            ("Xbox Live XSTS Auth", URL(string: "https://xsts.auth.xboxlive.com")!),
            ("xHome Streaming Login", URL(string: "https://xhome.gssv-play-prod.xboxlive.com")!),
            ("Xbox Console Commands (XCCS)", URL(string: "https://xccs.xboxlive.com")!)
        ]

        if let regionalGatewayURL {
            targets.append(("Active Streaming Gateway", regionalGatewayURL))
        }

        var results: [EndpointProbeResult] = []
        for (name, url) in targets {
            results.append(await probe(name: name, url: url))
        }
        return results
    }

    private func probe(name: String, url: URL) async -> EndpointProbeResult {
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 6.0

        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (_, response) = try await httpClient.send(request)
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1_000.0
            // Any HTTP response (even 401/404 on bare root gateway) confirms DNS + TLS + TCP reachability.
            let ok = response.statusCode > 0 && response.statusCode < 502
            return EndpointProbeResult(
                name: name,
                host: url.host ?? url.absoluteString,
                reachable: ok,
                latencyMs: elapsedMs,
                statusDescription: String(format: "HTTP %d • %.0f ms", response.statusCode, elapsedMs)
            )
        } catch {
            return EndpointProbeResult(
                name: name,
                host: url.host ?? url.absoluteString,
                reachable: false,
                latencyMs: nil,
                statusDescription: "Unreachable (\(error.localizedDescription))"
            )
        }
    }
}
