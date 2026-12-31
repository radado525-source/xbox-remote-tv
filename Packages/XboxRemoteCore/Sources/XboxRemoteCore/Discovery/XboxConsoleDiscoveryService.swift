import Foundation

public final class XboxConsoleDiscoveryService: Sendable {
    private let httpClient: HTTPClientProtocol
    private let sleepClosure: @Sendable (UInt64) async throws -> Void

    public init(
        httpClient: HTTPClientProtocol = URLSessionHTTPClient(),
        sleepClosure: @escaping @Sendable (UInt64) async throws -> Void = { ns in
            try await Task.sleep(nanoseconds: ns)
        }
    ) {
        self.httpClient = httpClient
        self.sleepClosure = sleepClosure
    }

    // MARK: - Discover Consoles (GSSV /v6/servers/home + XCCS /lists/devices fallback)

    public func discoverConsoles(credentials: XboxSessionCredentials) async throws -> [XboxConsole] {
        var discovered: [XboxConsole] = []

        if let regionURL = credentials.xHomeToken.defaultRegion?.normalizedBaseURL,
           let url = URL(string: "/v6/servers/home?mr=50", relativeTo: regionURL)?.absoluteURL {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("XboxComBrowser", forHTTPHeaderField: "X-Gssv-Client")
            request.setValue(DeviceInfoHeader.jsonString(resolution: .p1080), forHTTPHeaderField: "X-MS-Device-Info")
            request.setValue("Bearer \(credentials.xHomeToken.gsToken)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await httpClient.send(request)
            if response.statusCode == 401 || response.statusCode == 403 {
                throw XboxNetworkError.unauthorized("GSSV console list rejected streaming token.")
            }
            if (200..<300).contains(response.statusCode),
               let parsed = try? JSONDecoder().decode(HomeServersResponse.self, from: data) {
                discovered = parsed.results
            }
        }

        if !discovered.isEmpty {
            return discovered
        }

        return try await fetchConsolesViaXCCS(webToken: credentials.webToken)
    }

    public func fetchConsolesViaXCCS(webToken: XboxLiveTokenResponse) async throws -> [XboxConsole] {
        guard let authHeader = webToken.authorizationHeaderValue else {
            throw XboxAuthError.missingUserHash
        }
        guard let url = URL(string: "https://xccs.xboxlive.com/lists/devices?queryCurrentDevice=false&includeStorageDevices=true") else {
            throw XboxNetworkError.invalidURL("xccs.xboxlive.com/lists/devices")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("2", forHTTPHeaderField: "x-xbl-contract-version")
        request.setValue("XboxApp", forHTTPHeaderField: "x-xbl-client-name")
        request.setValue("UWA", forHTTPHeaderField: "x-xbl-client-type")
        request.setValue("39.39.22001.0", forHTTPHeaderField: "x-xbl-client-version")

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        let decoded = try JSONDecoder().decode(XCCSDevicesResponse.self, from: data)
        return decoded.result ?? []
    }

    // MARK: - Console Wake-Up (SmartGlass XCCS Power/WakeUp Command)

    public func wakeConsole(
        consoleId: String,
        webToken: XboxLiveTokenResponse
    ) async throws {
        guard let authHeader = webToken.authorizationHeaderValue else {
            throw XboxAuthError.missingUserHash
        }
        guard let url = URL(string: "https://xccs.xboxlive.com/commands") else {
            throw XboxNetworkError.invalidURL("xccs.xboxlive.com/commands")
        }

        let payload: [String: Any] = [
            "destination": "Xbox",
            "type": "Power",
            "command": "WakeUp",
            "sessionId": UUID().uuidString.lowercased(),
            "sourceId": "com.microsoft.smartglass",
            "parameters": [],
            "linkedXboxId": consoleId
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("RemoteManagement", forHTTPHeaderField: "skillplatform")
        request.setValue("4", forHTTPHeaderField: "x-xbl-contract-version")
        request.setValue("XboxApp", forHTTPHeaderField: "x-xbl-client-name")
        request.setValue("UWA", forHTTPHeaderField: "x-xbl-client-type")
        request.setValue("39.39.22001.0", forHTTPHeaderField: "x-xbl-client-version")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }
    }

    public func wakeAndWaitUntilReady(
        consoleId: String,
        credentials: XboxSessionCredentials,
        maxAttempts: Int = 15,
        pollIntervalSeconds: UInt64 = 2
    ) async throws -> XboxConsole {
        try await wakeConsole(consoleId: consoleId, webToken: credentials.webToken)

        var latestConsole: XboxConsole?
        for _ in 0..<maxAttempts {
            try Task.checkCancellation()
            try await sleepClosure(pollIntervalSeconds * 1_000_000_000)
            let consoles = try await discoverConsoles(credentials: credentials)
            if let match = consoles.first(where: { $0.serverId == consoleId }) {
                latestConsole = match
                if match.powerState.isReadyToStream {
                    return match
                }
            }
        }

        if let latestConsole {
            return latestConsole
        }
        throw XboxNetworkError.timeout("console \(consoleId) wake-up")
    }

    // MARK: - User Profile & Recently Played Titles

    public func fetchUserProfile(webToken: XboxLiveTokenResponse) async throws -> XboxUserProfile {
        guard let authHeader = webToken.authorizationHeaderValue else {
            throw XboxAuthError.missingUserHash
        }
        guard let url = URL(string: "https://profile.xboxlive.com/users/me/profile/settings?settings=GameDisplayName,GameDisplayPicRaw,Gamerscore,Gamertag") else {
            throw XboxNetworkError.invalidURL("profile.xboxlive.com")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("3", forHTTPHeaderField: "x-xbl-contract-version")
        request.setValue("XboxApp", forHTTPHeaderField: "x-xbl-client-name")
        request.setValue("UWA", forHTTPHeaderField: "x-xbl-client-type")
        request.setValue("39.39.22001.0", forHTTPHeaderField: "x-xbl-client-version")

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            throw XboxNetworkError.httpError(
                statusCode: response.statusCode,
                body: String(data: data, encoding: .utf8) ?? ""
            )
        }

        struct RawProfileResponse: Decodable {
            struct ProfileUser: Decodable {
                struct Setting: Decodable {
                    let id: String
                    let value: String
                }
                let id: String
                let settings: [Setting]
            }
            let profileUsers: [ProfileUser]
        }

        let decoded = try JSONDecoder().decode(RawProfileResponse.self, from: data)
        guard let user = decoded.profileUsers.first else {
            return XboxUserProfile(
                xuid: webToken.xuid ?? "",
                gamertag: webToken.gamertag ?? "Xbox Player",
                displayName: webToken.gamertag ?? "Xbox Player",
                gamerscore: "0"
            )
        }

        var map: [String: String] = [:]
        for item in user.settings {
            map[item.id] = item.value
        }

        let gamertag = map["Gamertag"] ?? webToken.gamertag ?? "Xbox Player"
        let displayName = map["GameDisplayName"] ?? gamertag
        let gamerscore = map["Gamerscore"] ?? "0"
        let picURL = map["GameDisplayPicRaw"].flatMap(URL.init(string:))

        return XboxUserProfile(
            xuid: user.id,
            gamertag: gamertag,
            displayName: displayName,
            gamerscore: gamerscore,
            gamerpicURL: picURL
        )
    }

    public func fetchRecentTitles(
        webToken: XboxLiveTokenResponse,
        xuid: String? = nil,
        limit: Int = 12
    ) async throws -> [RecentGameTitle] {
        guard let authHeader = webToken.authorizationHeaderValue else {
            throw XboxAuthError.missingUserHash
        }
        let resolvedXuid = xuid ?? webToken.xuid ?? ""
        guard !resolvedXuid.isEmpty,
              resolvedXuid.allSatisfy(\.isNumber) else {
            return []
        }

        guard let url = URL(string: "https://titlehub.xboxlive.com/users/xuid(\(resolvedXuid))/titles/titlehistory/decoration/image,achievement") else {
            throw XboxNetworkError.invalidURL("titlehub.xboxlive.com")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(authHeader, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        request.setValue("2", forHTTPHeaderField: "x-xbl-contract-version")

        let (data, response) = try await httpClient.send(request)
        guard (200..<300).contains(response.statusCode) else {
            return []
        }

        struct RawTitleHubResponse: Decodable {
            struct TitleItem: Decodable {
                struct AchievementInfo: Decodable {
                    let currentGamerscore: Int?
                    let totalGamerscore: Int?
                }
                struct TitleHistoryInfo: Decodable {
                    let lastTimePlayed: String?
                }
                let titleId: String
                let name: String
                let displayImage: String?
                let achievement: AchievementInfo?
                let titleHistory: TitleHistoryInfo?
            }
            let titles: [TitleItem]?
        }

        let decoded = try JSONDecoder().decode(RawTitleHubResponse.self, from: data)
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let fallbackFormatter = ISO8601DateFormatter()

        return (decoded.titles ?? []).prefix(limit).map { item in
            let playedDate = item.titleHistory?.lastTimePlayed.flatMap {
                isoFormatter.date(from: $0) ?? fallbackFormatter.date(from: $0)
            }
            return RecentGameTitle(
                titleId: item.titleId,
                name: item.name,
                displayImageURL: item.displayImage.flatMap(URL.init(string:)),
                lastTimePlayed: playedDate,
                currentGamerscore: item.achievement?.currentGamerscore,
                maxGamerscore: item.achievement?.totalGamerscore
            )
        }
    }
}
