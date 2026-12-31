import Foundation

public actor MicrosoftDeviceAuthenticator {
    public static let defaultClientID = "1f907974-e22b-4810-a9de-d9647380c97e"
    public static let defaultScope = "xboxlive.signin openid profile offline_access"
    public static let consoleTransferScope = "service::http://Passport.NET/purpose::PURPOSE_XBOX_CLOUD_CONSOLE_TRANSFER_TOKEN"

    private let httpClient: HTTPClientProtocol
    private let tokenStore: TokenStoreProtocol
    private let clientID: String
    private let sleepClosure: @Sendable (UInt64) async throws -> Void
    private let decoder = JSONDecoder()

    public init(
        httpClient: HTTPClientProtocol = URLSessionHTTPClient(),
        tokenStore: TokenStoreProtocol,
        clientID: String = MicrosoftDeviceAuthenticator.defaultClientID,
        sleepClosure: @escaping @Sendable (UInt64) async throws -> Void = { nanoseconds in
            try await Task.sleep(nanoseconds: nanoseconds)
        }
    ) {
        self.httpClient = httpClient
        self.tokenStore = tokenStore
        self.clientID = clientID
        self.sleepClosure = sleepClosure
    }

    // MARK: - Step 1: OAuth 2.0 Device Code Request (tvOS Browserless Flow)

    public func requestDeviceCode() async throws -> DeviceCodeResponse {
        guard let url = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode") else {
            throw XboxNetworkError.invalidURL("devicecode")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store, no-cache", forHTTPHeaderField: "Cache-Control")
        request.httpBody = FormURLEncoder.encode([
            ("client_id", clientID),
            ("scope", Self.defaultScope)
        ])

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        do {
            return try decoder.decode(DeviceCodeResponse.self, from: data)
        } catch {
            throw XboxNetworkError.decodingFailed(error.localizedDescription)
        }
    }

    // MARK: - Step 2: Poll for User Authorization (RFC 8628)

    public func pollForOAuthTokens(
        deviceCode: DeviceCodeResponse,
        nowProvider: @Sendable () -> Date = { Date() }
    ) async throws -> StoredOAuthTokens {
        guard let url = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/token") else {
            throw XboxNetworkError.invalidURL("oauth2/v2.0/token")
        }

        let deadline = nowProvider().addingTimeInterval(TimeInterval(deviceCode.expiresIn))
        var pollIntervalSeconds = max(1, deviceCode.interval)

        while nowProvider() < deadline {
            try Task.checkCancellation()
            try await sleepClosure(UInt64(pollIntervalSeconds) * 1_000_000_000)
            try Task.checkCancellation()

            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue("no-store, no-cache", forHTTPHeaderField: "Cache-Control")
            request.httpBody = FormURLEncoder.encode([
                ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
                ("client_id", clientID),
                ("device_code", deviceCode.deviceCode)
            ])

            let (data, response) = try await httpClient.send(request)
            if (200..<300).contains(response.statusCode) {
                let tokenResponse = try decoder.decode(OAuthTokenResponse.self, from: data)
                let stored = StoredOAuthTokens(from: tokenResponse, now: nowProvider())
                try tokenStore.saveOAuthTokens(stored)
                return stored
            }

            if let oauthError = try? decoder.decode(OAuthErrorResponse.self, from: data) {
                switch oauthError.error {
                case "authorization_pending":
                    continue
                case "slow_down":
                    pollIntervalSeconds += 5
                    continue
                case "authorization_declined":
                    throw XboxAuthError.authorizationDeclined
                case "expired_token":
                    throw XboxAuthError.deviceCodeExpired
                case "bad_verification_code":
                    throw XboxAuthError.badVerificationCode
                default:
                    throw XboxAuthError.unexpectedResponse(
                        oauthError.errorDescription ?? oauthError.error
                    )
                }
            }

            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        throw XboxAuthError.deviceCodeExpired
    }

    // MARK: - Step 3: Refresh OAuth Token

    public func refreshOAuthTokens(
        using refreshToken: String,
        now: Date = Date()
    ) async throws -> StoredOAuthTokens {
        guard let url = URL(string: "https://login.microsoftonline.com/consumers/oauth2/v2.0/token") else {
            throw XboxNetworkError.invalidURL("oauth2/v2.0/token")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store, must-revalidate, no-cache", forHTTPHeaderField: "Cache-Control")
        request.httpBody = FormURLEncoder.encode([
            ("client_id", clientID),
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("scope", Self.defaultScope)
        ])

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 400 || response.statusCode == 401 {
                try? tokenStore.clearAll()
                let msg = (try? decoder.decode(OAuthErrorResponse.self, from: data))?.error ?? "HTTP \(response.statusCode)"
                throw XboxAuthError.tokenRefreshFailed(msg)
            }
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        let decoded = try decoder.decode(OAuthTokenResponse.self, from: data)
        let stored = StoredOAuthTokens(from: decoded, now: now)
        try tokenStore.saveOAuthTokens(stored)
        return stored
    }

    // MARK: - Step 4: Xbox Live RPS User Authentication & XSTS Authorization

    public func authenticateXboxLiveUser(oauthAccessToken: String) async throws -> XboxLiveTokenResponse {
        guard let url = URL(string: "https://user.auth.xboxlive.com/user/authenticate") else {
            throw XboxNetworkError.invalidURL("user.auth.xboxlive.com")
        }

        let payload: [String: Any] = [
            "Properties": [
                "AuthMethod": "RPS",
                "RpsTicket": "d=\(oauthAccessToken)",
                "SiteName": "user.auth.xboxlive.com"
            ],
            "RelyingParty": "http://auth.xboxlive.com",
            "TokenType": "JWT"
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("1", forHTTPHeaderField: "x-xbl-contract-version")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("https://www.xbox.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.xbox.com/", forHTTPHeaderField: "Referer")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        return try decoder.decode(XboxLiveTokenResponse.self, from: data)
    }

    public func authorizeXSTS(
        xboxUserToken: String,
        relyingParty: String
    ) async throws -> XboxLiveTokenResponse {
        guard let url = URL(string: "https://xsts.auth.xboxlive.com/xsts/authorize") else {
            throw XboxNetworkError.invalidURL("xsts.auth.xboxlive.com")
        }

        let payload: [String: Any] = [
            "Properties": [
                "SandboxId": "RETAIL",
                "UserTokens": [xboxUserToken]
            ],
            "RelyingParty": relyingParty,
            "TokenType": "JWT"
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("1", forHTTPHeaderField: "x-xbl-contract-version")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("https://www.xbox.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.xbox.com/", forHTTPHeaderField: "Referer")
        request.setValue("0", forHTTPHeaderField: "ms-cv")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            if let xstsErr = try? decoder.decode(XSTSErrorResponse.self, from: data),
               let code = xstsErr.xErr {
                switch code {
                case 2_148_916_233:
                    throw XboxAuthError.xstsAccountMissing
                case 2_148_916_238:
                    throw XboxAuthError.xstsChildAccountRestricted
                default:
                    throw XboxAuthError.xstsBannedOrUnavailable(code)
                }
            }
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        return try decoder.decode(XboxLiveTokenResponse.self, from: data)
    }

    // MARK: - Step 5: xHome Game Streaming Token (GSSV)

    public func fetchXHomeStreamingToken(
        gssvXSTSToken: String,
        forceRegionIP: String? = nil
    ) async throws -> StreamingTokenResponse {
        guard let url = URL(string: "https://xhome.gssv-play-prod.xboxlive.com/v2/login/user") else {
            throw XboxNetworkError.invalidURL("xhome.gssv-play-prod.xboxlive.com")
        }

        let payload: [String: String] = [
            "token": gssvXSTSToken,
            "offeringId": "xhome"
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store, must-revalidate, no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("XboxComBrowser", forHTTPHeaderField: "x-gssv-client")
        if let ip = forceRegionIP?.trimmingCharacters(in: .whitespacesAndNewlines), !ip.isEmpty {
            request.setValue(ip, forHTTPHeaderField: "X-Forwarded-For")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        let streamToken = try decoder.decode(StreamingTokenResponse.self, from: data)
        guard streamToken.defaultRegion != nil else {
            throw XboxAuthError.missingStreamingRegion
        }
        return streamToken
    }

    // MARK: - Step 6: Console Transfer Token (for ReadyToConnect /connect)

    public func fetchConsoleTransferToken(refreshToken: String? = nil) async throws -> String {
        let tokenToUse: String
        if let refreshToken, !refreshToken.isEmpty {
            tokenToUse = refreshToken
        } else if let saved = try tokenStore.loadOAuthTokens() {
            tokenToUse = saved.refreshToken
        } else {
            throw XboxAuthError.missingStoredTokens
        }

        guard let url = URL(string: "https://login.live.com/oauth20_token.srf") else {
            throw XboxNetworkError.invalidURL("login.live.com/oauth20_token.srf")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("no-store, must-revalidate, no-cache", forHTTPHeaderField: "Cache-Control")
        request.httpBody = FormURLEncoder.encode([
            ("client_id", clientID),
            ("scope", Self.consoleTransferScope),
            ("grant_type", "refresh_token"),
            ("refresh_token", tokenToUse)
        ])

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        let decoded = try decoder.decode(OAuthTokenResponse.self, from: data)
        return decoded.accessToken
    }

    // MARK: - High-Level Session Resolution & Logout

    public func buildSessionCredentials(
        from oauthTokens: StoredOAuthTokens,
        forceRegionIP: String? = nil,
        now: Date = Date()
    ) async throws -> XboxSessionCredentials {
        let activeOAuth: StoredOAuthTokens
        if oauthTokens.isExpired(now: now) {
            activeOAuth = try await refreshOAuthTokens(using: oauthTokens.refreshToken, now: now)
        } else {
            activeOAuth = oauthTokens
        }

        let userToken = try await authenticateXboxLiveUser(oauthAccessToken: activeOAuth.accessToken)
        async let webXSTS = authorizeXSTS(xboxUserToken: userToken.token, relyingParty: "http://xboxlive.com")
        async let gssvXSTS = authorizeXSTS(xboxUserToken: userToken.token, relyingParty: "http://gssv.xboxlive.com/")

        let (resolvedWebToken, resolvedGSSVToken) = try await (webXSTS, gssvXSTS)
        guard resolvedWebToken.userHash != nil else {
            throw XboxAuthError.missingUserHash
        }

        let xHomeToken = try await fetchXHomeStreamingToken(
            gssvXSTSToken: resolvedGSSVToken.token,
            forceRegionIP: forceRegionIP
        )

        return XboxSessionCredentials(
            oauthTokens: activeOAuth,
            webToken: resolvedWebToken,
            xHomeToken: xHomeToken,
            xHomeObtainedAt: now
        )
    }

    public func restoreSession(
        forceRegionIP: String? = nil,
        now: Date = Date()
    ) async throws -> XboxSessionCredentials? {
        guard let stored = try tokenStore.loadOAuthTokens() else {
            return nil
        }
        return try await buildSessionCredentials(
            from: stored,
            forceRegionIP: forceRegionIP,
            now: now
        )
    }

    public func logout() throws {
        try tokenStore.clearAll()
    }
}
