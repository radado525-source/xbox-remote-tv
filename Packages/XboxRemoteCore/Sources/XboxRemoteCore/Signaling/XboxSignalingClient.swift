import Foundation

public struct StartStreamResponse: Codable, Equatable, Sendable {
    public let sessionPath: String
    public let sessionId: String?
    public let state: String?

    public var resolvedSessionId: String {
        if let sessionId, !sessionId.isEmpty {
            return sessionId
        }
        let parts = sessionPath.split(separator: "/").map(String.init)
        return parts.last ?? sessionPath
    }

    public var normalizedPath: String {
        sessionPath.hasPrefix("/") ? sessionPath : "/\(sessionPath)"
    }
}

public enum StreamSessionStateType: String, Codable, Equatable, Sendable {
    case provisioning = "Provisioning"
    case readyToConnect = "ReadyToConnect"
    case waitingForResources = "WaitingForResources"
    case provisioned = "Provisioned"
    case failed = "Failed"
    case unknown = "Unknown"

    public init(rawOrUnknown: String) {
        self = StreamSessionStateType(rawValue: rawOrUnknown) ?? .unknown
    }
}

public struct StreamSessionStateResponse: Codable, Equatable, Sendable {
    public struct ErrorDetails: Codable, Equatable, Sendable {
        public let code: String?
        public let message: String?
    }

    public let state: String
    public let errorDetails: ErrorDetails?

    public var typedState: StreamSessionStateType {
        StreamSessionStateType(rawOrUnknown: state)
    }
}

public struct ExchangeEnvelopeResponse: Codable, Equatable, Sendable {
    public struct ErrorDetails: Codable, Equatable, Sendable {
        public let code: String?
        public let message: String?
    }

    public let exchangeResponse: String?
    public let errorDetails: ErrorDetails?
}

public struct SDPExchangeAnswer: Codable, Equatable, Sendable {
    public let messageType: String?
    public let sdp: String
    public let status: String?
}

public enum XboxSignalingError: LocalizedError, Equatable, Sendable {
    case missingBaseRegionURL
    case sessionFailed(code: String?, message: String?)
    case sdpAnswerMissing
    case iceExchangeTimedOut
    case sdpExchangeTimedOut

    public var errorDescription: String? {
        switch self {
        case .missingBaseRegionURL:
            return "No regional Xbox streaming gateway URL is available."
        case .sessionFailed(let code, let message):
            let detail = [code, message].compactMap { $0 }.joined(separator: ": ")
            return "Xbox Remote Play session failed\(detail.isEmpty ? "." : " (\(detail)).")"
        case .sdpAnswerMissing:
            return "Xbox console returned an invalid WebRTC SDP answer."
        case .iceExchangeTimedOut:
            return "Timed out waiting for ICE candidates from Xbox console."
        case .sdpExchangeTimedOut:
            return "Timed out waiting for WebRTC SDP answer from Xbox console."
        }
    }
}

public actor XboxSignalingClient {
    private let httpClient: HTTPClientProtocol
    private var baseURL: URL
    private var gsToken: String
    private let tokenRefreshHandler: (@Sendable () async throws -> (URL, String))?
    private let sleepClosure: @Sendable (UInt64) async throws -> Void
    private let decoder = JSONDecoder()

    public init(
        baseURL: URL,
        gsToken: String,
        httpClient: HTTPClientProtocol = URLSessionHTTPClient(),
        tokenRefreshHandler: (@Sendable () async throws -> (URL, String))? = nil,
        sleepClosure: @escaping @Sendable (UInt64) async throws -> Void = { ns in
            try await Task.sleep(nanoseconds: ns)
        }
    ) {
        self.baseURL = baseURL
        self.gsToken = gsToken
        self.httpClient = httpClient
        self.tokenRefreshHandler = tokenRefreshHandler
        self.sleepClosure = sleepClosure
    }

    public static func from(
        credentials: XboxSessionCredentials,
        httpClient: HTTPClientProtocol = URLSessionHTTPClient(),
        tokenRefreshHandler: (@Sendable () async throws -> (URL, String))? = nil,
        sleepClosure: @escaping @Sendable (UInt64) async throws -> Void = { ns in
            try await Task.sleep(nanoseconds: ns)
        }
    ) throws -> XboxSignalingClient {
        guard let url = credentials.xHomeToken.defaultRegion?.normalizedBaseURL else {
            throw XboxSignalingError.missingBaseRegionURL
        }
        return XboxSignalingClient(
            baseURL: url,
            gsToken: credentials.xHomeToken.gsToken,
            httpClient: httpClient,
            tokenRefreshHandler: tokenRefreshHandler,
            sleepClosure: sleepClosure
        )
    }

    // MARK: - 1. Start Home Remote Play Session

    public func startHomeSession(
        consoleServerId: String,
        settings: StreamingQualitySettings
    ) async throws -> StartStreamResponse {
        let timezoneMinutes = TimeZone.current.secondsFromGMT() / 60
        let payload: [String: Any] = [
            "titleId": "",
            "systemUpdateGroup": "",
            "clientSessionId": "",
            "settings": [
                "nanoVersion": "V3;WebrtcTransport.dll",
                "enableOptionalDataCollection": false,
                "enableTextToSpeech": false,
                "highContrast": 0,
                "locale": settings.preferredLocale,
                "useIceConnection": false,
                "timezoneOffsetMinutes": timezoneMinutes,
                "sdkType": "web",
                "osName": settings.resolution.reportedOSName
            ],
            "serverId": consoleServerId,
            "fallbackRegionNames": []
        ]

        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await authorizedRequest(
            path: "/v5/sessions/home/play",
            method: "POST",
            body: body,
            resolution: settings.resolution
        )
        return try decoder.decode(StartStreamResponse.self, from: data)
    }

    // MARK: - 2. Poll State & Perform MSAL Connect Handshake

    public func getSessionState(
        sessionPath: String,
        resolution: StreamResolutionPreset = .p1080
    ) async throws -> StreamSessionStateResponse {
        let normalized = normalize(sessionPath)
        let (data, _) = try await authorizedRequest(
            path: "\(normalized)/state",
            method: "GET",
            body: nil,
            resolution: resolution
        )
        return try decoder.decode(StreamSessionStateResponse.self, from: data)
    }

    public func sendConnectAuth(
        sessionPath: String,
        transferToken: String,
        resolution: StreamResolutionPreset = .p1080
    ) async throws {
        let normalized = normalize(sessionPath)
        let body = try JSONSerialization.data(withJSONObject: [
            "userToken": transferToken
        ])
        _ = try await authorizedRequest(
            path: "\(normalized)/connect",
            method: "POST",
            body: body,
            resolution: resolution
        )
    }

    public func waitUntilProvisioned(
        sessionPath: String,
        resolution: StreamResolutionPreset = .p1080,
        maxPolls: Int = 60,
        pollIntervalMs: UInt64 = 1_000,
        transferTokenProvider: @Sendable () async throws -> String,
        onStateChanged: (@Sendable (StreamSessionStateType) async -> Void)? = nil
    ) async throws {
        var didSendConnectToken = false

        for _ in 0..<maxPolls {
            try Task.checkCancellation()
            let stateResponse = try await getSessionState(sessionPath: sessionPath, resolution: resolution)
            let state = stateResponse.typedState
            await onStateChanged?(state)

            switch state {
            case .provisioned:
                return
            case .readyToConnect:
                if !didSendConnectToken {
                    let transferToken = try await transferTokenProvider()
                    try await sendConnectAuth(
                        sessionPath: sessionPath,
                        transferToken: transferToken,
                        resolution: resolution
                    )
                    didSendConnectToken = true
                }
            case .failed:
                throw XboxSignalingError.sessionFailed(
                    code: stateResponse.errorDetails?.code,
                    message: stateResponse.errorDetails?.message
                )
            case .provisioning, .waitingForResources, .unknown:
                break
            }

            try await sleepClosure(pollIntervalMs * 1_000_000)
        }

        throw XboxNetworkError.timeout("Remote Play session provisioning")
    }

    // MARK: - 3. WebRTC SDP Offer / Answer Exchange

    public func exchangeSDP(
        sessionPath: String,
        offerSDP: String,
        isChatRenegotiation: Bool = false,
        resolution: StreamResolutionPreset = .p1080,
        maxPolls: Int = 40,
        pollIntervalMs: UInt64 = 500
    ) async throws -> SDPExchangeAnswer {
        let normalized = normalize(sessionPath)

        let configuration: [String: Any]
        if isChatRenegotiation {
            configuration = [
                "isMediaStreamsChatRenegotiation": true
            ]
        } else {
            configuration = [
                "chatConfiguration": [
                    "bytesPerSample": 2,
                    "expectedClipDurationMs": 20,
                    "format": [
                        "codec": "opus",
                        "container": "webm"
                    ],
                    "numChannels": 1,
                    "sampleFrequencyHz": 24_000
                ],
                "chat": ["minVersion": 1, "maxVersion": 1],
                "control": ["minVersion": 1, "maxVersion": 3],
                "input": ["minVersion": 1, "maxVersion": 8],
                "message": ["minVersion": 1, "maxVersion": 1]
            ]
        }

        let payload: [String: Any] = [
            "messageType": "offer",
            "sdp": offerSDP,
            "requestId": isChatRenegotiation ? "2" : "1",
            "configuration": configuration
        ]

        let body = try JSONSerialization.data(withJSONObject: payload)
        _ = try await authorizedRequest(
            path: "\(normalized)/sdp",
            method: "POST",
            body: body,
            resolution: resolution
        )

        for _ in 0..<maxPolls {
            try Task.checkCancellation()
            let (data, response) = try await authorizedRequest(
                path: "\(normalized)/sdp",
                method: "GET",
                body: nil,
                resolution: resolution
            )

            if response.statusCode != 204 && !data.isEmpty {
                if let envelope = try? decoder.decode(ExchangeEnvelopeResponse.self, from: data),
                   let rawExchange = envelope.exchangeResponse,
                   let innerData = rawExchange.data(using: .utf8),
                   let answer = try? decoder.decode(SDPExchangeAnswer.self, from: innerData) {
                    return answer
                }
                if let direct = try? decoder.decode(SDPExchangeAnswer.self, from: data) {
                    return direct
                }
            }

            try await sleepClosure(pollIntervalMs * 1_000_000)
        }

        throw XboxSignalingError.sdpExchangeTimedOut
    }

    // MARK: - 4. WebRTC ICE Candidate Exchange (with Teredo & LAN Expansion)

    public func exchangeICE(
        sessionPath: String,
        localCandidates: [SignalingICECandidate],
        preferIPv6: Bool = false,
        resolution: StreamResolutionPreset = .p1080,
        maxPolls: Int = 30,
        pollIntervalMs: UInt64 = 750
    ) async throws -> [SignalingICECandidate] {
        let normalized = normalize(sessionPath)

        let candidateDicts: [[String: Any]] = localCandidates.map { item in
            [
                "candidate": item.candidate,
                "sdpMLineIndex": item.sdpMLineIndex,
                "sdpMid": item.sdpMid
            ]
        }

        let postBody = try JSONSerialization.data(withJSONObject: [
            "messageType": "iceCandidate",
            "candidate": candidateDicts
        ])

        _ = try await authorizedRequest(
            path: "\(normalized)/ice",
            method: "POST",
            body: postBody,
            resolution: resolution
        )

        for _ in 0..<maxPolls {
            try Task.checkCancellation()
            let (data, response) = try await authorizedRequest(
                path: "\(normalized)/ice",
                method: "GET",
                body: nil,
                resolution: resolution
            )

            if response.statusCode != 204 && !data.isEmpty {
                let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !text.isEmpty {
                    if let envelope = try? decoder.decode(ExchangeEnvelopeResponse.self, from: data),
                       let rawExchange = envelope.exchangeResponse,
                       let innerData = rawExchange.data(using: .utf8),
                       let remoteCandidates = try? decoder.decode([SignalingICECandidate].self, from: innerData) {
                        return ICECandidateProcessor.expandAndPrioritizeRemoteCandidates(
                            remoteCandidates,
                            preferIPv6: preferIPv6
                        )
                    }
                    if let directCandidates = try? decoder.decode([SignalingICECandidate].self, from: data) {
                        return ICECandidateProcessor.expandAndPrioritizeRemoteCandidates(
                            directCandidates,
                            preferIPv6: preferIPv6
                        )
                    }
                }
            }

            try await sleepClosure(pollIntervalMs * 1_000_000)
        }

        throw XboxSignalingError.iceExchangeTimedOut
    }

    // MARK: - 5. Session Keepalive & Teardown

    public func sendKeepalive(
        sessionPath: String,
        resolution: StreamResolutionPreset = .p1080
    ) async throws {
        let normalized = normalize(sessionPath)
        _ = try await authorizedRequest(
            path: "\(normalized)/keepalive",
            method: "POST",
            body: Data("{}".utf8),
            resolution: resolution
        )
    }

    public func stopSession(
        sessionPath: String,
        resolution: StreamResolutionPreset = .p1080
    ) async throws {
        let normalized = normalize(sessionPath)
        _ = try await authorizedRequest(
            path: normalized,
            method: "DELETE",
            body: nil,
            resolution: resolution
        )
    }

    // MARK: - Authenticated Request Helper with Automatic 401/403 Refresh

    private func normalize(_ sessionPath: String) -> String {
        sessionPath.hasPrefix("/") ? sessionPath : "/\(sessionPath)"
    }

    private func authorizedRequest(
        path: String,
        method: String,
        body: Data?,
        resolution: StreamResolutionPreset
    ) async throws -> (Data, HTTPURLResponse) {
        let attempt = try await performSingleRequest(path: path, method: method, body: body, resolution: resolution)
        if (attempt.1.statusCode == 401 || attempt.1.statusCode == 403),
           let refreshHandler = tokenRefreshHandler {
            let (newURL, newToken) = try await refreshHandler()
            self.baseURL = newURL
            self.gsToken = newToken
            let retried = try await performSingleRequest(path: path, method: method, body: body, resolution: resolution)
            try validateStatus(data: retried.0, response: retried.1)
            return retried
        }

        try validateStatus(data: attempt.0, response: attempt.1)
        return attempt
    }

    private func performSingleRequest(
        path: String,
        method: String,
        body: Data?,
        resolution: StreamResolutionPreset
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw XboxNetworkError.invalidURL(path)
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("XboxComBrowser", forHTTPHeaderField: "X-Gssv-Client")
        request.setValue(DeviceInfoHeader.jsonString(resolution: resolution), forHTTPHeaderField: "X-MS-Device-Info")
        request.setValue("Bearer \(gsToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = body

        return try await httpClient.send(request)
    }

    private func validateStatus(data: Data, response: HTTPURLResponse) throws {
        guard (200..<300).contains(response.statusCode) else {
            let bodyText = String(data: data, encoding: .utf8) ?? ""
            if response.statusCode == 401 || response.statusCode == 403 {
                throw XboxNetworkError.unauthorized(bodyText)
            }
            throw XboxNetworkError.httpError(statusCode: response.statusCode, body: bodyText)
        }
    }
}
