import Foundation

public struct DeviceCodeResponse: Codable, Equatable, Sendable {
    public let userCode: String
    public let deviceCode: String
    public let verificationURI: String
    public let expiresIn: Int
    public let interval: Int
    public let message: String

    enum CodingKeys: String, CodingKey {
        case userCode = "user_code"
        case deviceCode = "device_code"
        case verificationURI = "verification_uri"
        case expiresIn = "expires_in"
        case interval
        case message
    }

    public init(
        userCode: String,
        deviceCode: String,
        verificationURI: String,
        expiresIn: Int,
        interval: Int,
        message: String
    ) {
        self.userCode = userCode
        self.deviceCode = deviceCode
        self.verificationURI = verificationURI
        self.expiresIn = expiresIn
        self.interval = interval
        self.message = message
    }
}

public struct OAuthTokenResponse: Codable, Equatable, Sendable {
    public let tokenType: String
    public let scope: String
    public let expiresIn: Int
    public let extExpiresIn: Int?
    public let accessToken: String
    public let refreshToken: String
    public let idToken: String?
    public let userId: String?

    enum CodingKeys: String, CodingKey {
        case tokenType = "token_type"
        case scope
        case expiresIn = "expires_in"
        case extExpiresIn = "ext_expires_in"
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case userId = "user_id"
    }

    public init(
        tokenType: String,
        scope: String,
        expiresIn: Int,
        extExpiresIn: Int? = nil,
        accessToken: String,
        refreshToken: String,
        idToken: String? = nil,
        userId: String? = nil
    ) {
        self.tokenType = tokenType
        self.scope = scope
        self.expiresIn = expiresIn
        self.extExpiresIn = extExpiresIn
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.idToken = idToken
        self.userId = userId
    }
}

public struct OAuthErrorResponse: Codable, Equatable, Sendable {
    public let error: String
    public let errorDescription: String?

    enum CodingKeys: String, CodingKey {
        case error
        case errorDescription = "error_description"
    }
}

public struct StoredOAuthTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let scope: String
    public let expiresAt: Date

    public init(
        accessToken: String,
        refreshToken: String,
        scope: String,
        expiresAt: Date
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.scope = scope
        self.expiresAt = expiresAt
    }

    public init(from response: OAuthTokenResponse, now: Date = Date()) {
        self.accessToken = response.accessToken
        self.refreshToken = response.refreshToken
        self.scope = response.scope
        self.expiresAt = now.addingTimeInterval(TimeInterval(response.expiresIn))
    }

    public func isExpired(now: Date = Date(), leewaySeconds: TimeInterval = 60) -> Bool {
        now.addingTimeInterval(leewaySeconds) >= expiresAt
    }
}

public struct XboxLiveTokenResponse: Codable, Equatable, Sendable {
    public struct DisplayClaims: Codable, Equatable, Sendable {
        public struct XUI: Codable, Equatable, Sendable {
            public let uhs: String
            public let xid: String?
            public let gtg: String?

            public init(uhs: String, xid: String? = nil, gtg: String? = nil) {
                self.uhs = uhs
                self.xid = xid
                self.gtg = gtg
            }
        }

        public let xui: [XUI]

        public init(xui: [XUI]) {
            self.xui = xui
        }
    }

    public let issueInstant: String
    public let notAfter: String
    public let token: String
    public let displayClaims: DisplayClaims

    enum CodingKeys: String, CodingKey {
        case issueInstant = "IssueInstant"
        case notAfter = "NotAfter"
        case token = "Token"
        case displayClaims = "DisplayClaims"
    }

    public init(
        issueInstant: String,
        notAfter: String,
        token: String,
        displayClaims: DisplayClaims
    ) {
        self.issueInstant = issueInstant
        self.notAfter = notAfter
        self.token = token
        self.displayClaims = displayClaims
    }

    public var userHash: String? {
        displayClaims.xui.first?.uhs
    }

    public var xuid: String? {
        displayClaims.xui.first?.xid
    }

    public var gamertag: String? {
        displayClaims.xui.first?.gtg
    }

    public var authorizationHeaderValue: String? {
        guard let uhs = userHash, !uhs.isEmpty else { return nil }
        return "XBL3.0 x=\(uhs);\(token)"
    }
}

public struct XSTSErrorResponse: Codable, Equatable, Sendable {
    public let identity: String?
    public let xErr: UInt64?
    public let message: String?
    public let redirect: String?

    enum CodingKeys: String, CodingKey {
        case identity = "Identity"
        case xErr = "XErr"
        case message = "Message"
        case redirect = "Redirect"
    }
}

public struct StreamingRegion: Codable, Equatable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let baseUri: String
    public let networkTestHostname: String?
    public let isDefault: Bool
    public let fallbackPriority: Int?

    public init(
        name: String,
        baseUri: String,
        networkTestHostname: String? = nil,
        isDefault: Bool,
        fallbackPriority: Int? = nil
    ) {
        self.name = name
        self.baseUri = baseUri
        self.networkTestHostname = networkTestHostname
        self.isDefault = isDefault
        self.fallbackPriority = fallbackPriority
    }

    public var normalizedBaseURL: URL? {
        if baseUri.hasPrefix("http://") || baseUri.hasPrefix("https://") {
            return URL(string: baseUri)
        }
        return URL(string: "https://\(baseUri)")
    }
}

public struct StreamingTokenResponse: Codable, Equatable, Sendable {
    public struct OfferingSettings: Codable, Equatable, Sendable {
        public let allowRegionSelection: Bool?
        public let regions: [StreamingRegion]

        public init(allowRegionSelection: Bool? = nil, regions: [StreamingRegion]) {
            self.allowRegionSelection = allowRegionSelection
            self.regions = regions
        }
    }

    public let offeringSettings: OfferingSettings
    public let market: String
    public let gsToken: String
    public let tokenType: String
    public let durationInSeconds: Int

    public init(
        offeringSettings: OfferingSettings,
        market: String,
        gsToken: String,
        tokenType: String,
        durationInSeconds: Int
    ) {
        self.offeringSettings = offeringSettings
        self.market = market
        self.gsToken = gsToken
        self.tokenType = tokenType
        self.durationInSeconds = durationInSeconds
    }

    public var defaultRegion: StreamingRegion? {
        offeringSettings.regions.first(where: \.isDefault) ?? offeringSettings.regions.first
    }
}

public struct XboxSessionCredentials: Equatable, Sendable {
    public let oauthTokens: StoredOAuthTokens
    public let webToken: XboxLiveTokenResponse
    public let xHomeToken: StreamingTokenResponse
    public let xHomeObtainedAt: Date

    public init(
        oauthTokens: StoredOAuthTokens,
        webToken: XboxLiveTokenResponse,
        xHomeToken: StreamingTokenResponse,
        xHomeObtainedAt: Date = Date()
    ) {
        self.oauthTokens = oauthTokens
        self.webToken = webToken
        self.xHomeToken = xHomeToken
        self.xHomeObtainedAt = xHomeObtainedAt
    }

    public func isXHomeTokenExpired(now: Date = Date(), leewaySeconds: TimeInterval = 60) -> Bool {
        let expiresAt = xHomeObtainedAt.addingTimeInterval(TimeInterval(xHomeToken.durationInSeconds))
        return now.addingTimeInterval(leewaySeconds) >= expiresAt
    }
}

public enum XboxAuthError: LocalizedError, Equatable, Sendable {
    case deviceCodeExpired
    case authorizationDeclined
    case badVerificationCode
    case missingStoredTokens
    case missingUserHash
    case missingStreamingRegion
    case xstsAccountMissing
    case xstsChildAccountRestricted
    case xstsBannedOrUnavailable(UInt64)
    case tokenRefreshFailed(String)
    case unexpectedResponse(String)

    public var errorDescription: String? {
        switch self {
        case .deviceCodeExpired:
            return "The sign-in code expired. Generate a new code and try again."
        case .authorizationDeclined:
            return "Sign-in was declined on the Microsoft verification page."
        case .badVerificationCode:
            return "Microsoft rejected the device verification code."
        case .missingStoredTokens:
            return "No saved Xbox credentials found. Please sign in."
        case .missingUserHash:
            return "Xbox Live response did not include a valid user hash (uhs)."
        case .missingStreamingRegion:
            return "Xbox Remote Play token did not return any streaming gateway regions."
        case .xstsAccountMissing:
            return "This Microsoft account does not have an Xbox profile yet. Sign into xbox.com once to create a Gamertag."
        case .xstsChildAccountRestricted:
            return "Child or family-restricted Microsoft accounts require adult consent on xbox.com before Remote Play."
        case .xstsBannedOrUnavailable(let code):
            return "Xbox Live XSTS authorization failed (XErr \(code))."
        case .tokenRefreshFailed(let reason):
            return "Your Xbox session expired and could not be refreshed (\(reason)). Please sign in again."
        case .unexpectedResponse(let detail):
            return "Authentication failed: \(detail)"
        }
    }
}
