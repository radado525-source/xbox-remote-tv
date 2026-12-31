import Foundation

protocol PrehrajToServiceProtocol: Sendable {
    func login(username: String, password: String) async throws -> AccountSession
    func fetchAccountStatus() async throws -> AccountProfile
    func importSessionCookies(rawCookieHeader: String) async throws -> AccountProfile
    func logout() async
    func searchMirrors(query: String, year: Int?, season: Int?, episode: Int?) async throws -> [StreamMirror]
    func searchMirrorsSmart(
        localizedTitle: String,
        originalTitle: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ) async throws -> [StreamMirror]
    func resolveStreamURL(for mirror: StreamMirror) async throws -> ResolvedStream
    func restorePersistedCookies() async
}

final class PrehrajToService: PrehrajToServiceProtocol, @unchecked Sendable {
    private let session: URLSession
    private let cookieStorage: HTTPCookieStorage
    private let keychain: KeychainHelper
    private var lastKnownUsername: String?
    private var cachedIsPremium: Bool = false

    init(
        cookieStorage: HTTPCookieStorage = .shared,
        keychain: KeychainHelper = KeychainHelper()
    ) {
        self.cookieStorage = cookieStorage
        self.keychain = keychain

        let config = URLSessionConfiguration.default
        config.httpCookieStorage = cookieStorage
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 25
        config.httpAdditionalHeaders = [
            "User-Agent": APIConfig.prehrajToUserAgent,
            "Accept-Language": "sk-SK,sk;q=0.9,cs;q=0.8,en;q=0.7"
        ]
        self.session = URLSession(configuration: config)
    }

    // MARK: - Cookie Persistence

    func restorePersistedCookies() async {
        guard let saved = keychain.loadCookies() else { return }
        for cookie in saved {
            cookieStorage.setCookie(cookie)
        }
        if let profile = keychain.loadProfile() {
            lastKnownUsername = profile.username
            cachedIsPremium = profile.isPremium
        }
    }

    private func persistCurrentCookies() {
        let cookies = cookieStorage.cookies(for: APIConfig.prehrajToBaseURL) ?? []
        if !cookies.isEmpty {
            keychain.saveCookies(cookies)
        }
    }

    private func currentCookieHeader(for url: URL = APIConfig.prehrajToBaseURL) -> String? {
        let cookies = cookieStorage.cookies(for: url) ?? cookieStorage.cookies(for: APIConfig.prehrajToBaseURL) ?? []
        guard !cookies.isEmpty else { return nil }
        return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    // MARK: - Authentication

    func login(username: String, password: String) async throws -> AccountSession {
        let cleanUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanUser.isEmpty, !password.isEmpty else {
            throw PrehrajToError.invalidCredentials
        }

        // Step 1: GET homepage/login page to acquire CSRF / Nette hidden form fields and initial session cookie
        let initialHTML = try await fetchHTML(url: APIConfig.prehrajToBaseURL)
        if PrehrajToParser.containsCaptchaOrTwoFactor(in: initialHTML) {
            throw PrehrajToError.captchaOrTwoFactorRequired
        }

        let form = PrehrajToParser.parseLoginForm(from: initialHTML)
        guard let postURL = URL(string: form.actionPath, relativeTo: APIConfig.prehrajToBaseURL)?.absoluteURL else {
            throw PrehrajToError.networkError("Neplatná prihlasovacia adresa")
        }

        var fields = form.hiddenFields
        fields[form.emailFieldName] = cleanUser
        fields[form.passwordFieldName] = password
        fields["remember"] = "1"

        let bodyString = fields
            .map { key, value in
                "\(formURLEncode(key))=\(formURLEncode(value))"
            }
            .joined(separator: "&")

        var request = URLRequest(url: postURL)
        request.httpMethod = "POST"
        request.httpBody = bodyString.data(using: .utf8)
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(APIConfig.prehrajToBaseURL.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue(APIConfig.prehrajToBaseURL.absoluteString, forHTTPHeaderField: "Referer")
        request.setValue(APIConfig.prehrajToUserAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await performDataRequest(request)
        guard let http = response as? HTTPURLResponse else {
            throw PrehrajToError.networkError("Neplatná HTTP odpoveď")
        }

        if let responseURL = http.url, let headers = http.allHeaderFields as? [String: String] {
            let responseCookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: responseURL)
            for cookie in responseCookies {
                cookieStorage.setCookie(cookie)
            }
        }

        let responseHTML = String(data: data, encoding: .utf8) ?? ""
        if PrehrajToParser.containsCaptchaOrTwoFactor(in: responseHTML) {
            throw PrehrajToError.captchaOrTwoFactorRequired
        }
        if PrehrajToParser.containsInvalidLoginMessage(in: responseHTML) {
            throw PrehrajToError.invalidCredentials
        }

        // Verify authenticated status
        let profile = try await fetchAccountStatus()
        lastKnownUsername = profile.username
        cachedIsPremium = profile.isPremium
        persistCurrentCookies()
        keychain.saveProfile(profile)

        let cookieCount = cookieStorage.cookies(for: APIConfig.prehrajToBaseURL)?.count ?? 0
        return AccountSession(
            username: profile.username,
            cookiesCount: cookieCount,
            authenticatedAt: Date(),
            isImportedCookieSession: false
        )
    }

    func importSessionCookies(rawCookieHeader: String) async throws -> AccountProfile {
        let pairs = rawCookieHeader
            .split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var imported: [HTTPCookie] = []
        for pair in pairs {
            guard let eqIndex = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<eqIndex]).trimmingCharacters(in: .whitespaces)
            let value = String(pair[pair.index(after: eqIndex)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }

            let properties: [HTTPCookiePropertyKey: Any] = [
                .domain: ".prehraj.to",
                .path: "/",
                .name: name,
                .value: value,
                .secure: "TRUE",
                .expires: Date().addingTimeInterval(60 * 60 * 24 * 30)
            ]
            if let cookie = HTTPCookie(properties: properties) {
                cookieStorage.setCookie(cookie)
                imported.append(cookie)
            }
        }

        guard !imported.isEmpty else {
            throw PrehrajToError.invalidCookieInput
        }

        let profile = try await fetchAccountStatus()
        lastKnownUsername = profile.username
        cachedIsPremium = profile.isPremium
        persistCurrentCookies()
        keychain.saveProfile(profile)
        return profile
    }

    func fetchAccountStatus() async throws -> AccountProfile {
        let candidatePaths = ["/muj-ucet", "/profil", "/"]
        for path in candidatePaths {
            guard let url = URL(string: path, relativeTo: APIConfig.prehrajToBaseURL)?.absoluteURL else { continue }
            let html = try await fetchHTML(url: url)
            if let profile = PrehrajToParser.parseAccountProfile(from: html, fallbackUsername: lastKnownUsername) {
                lastKnownUsername = profile.username
                cachedIsPremium = profile.isPremium
                persistCurrentCookies()
                keychain.saveProfile(profile)
                return profile
            }
        }

        throw PrehrajToError.sessionExpired
    }

    func logout() async {
        if let logoutURL = URL(string: "/?do=logout", relativeTo: APIConfig.prehrajToBaseURL)?.absoluteURL {
            _ = try? await fetchHTML(url: logoutURL)
        }
        if let cookies = cookieStorage.cookies(for: APIConfig.prehrajToBaseURL) {
            for cookie in cookies {
                cookieStorage.deleteCookie(cookie)
            }
        }
        keychain.clearAll()
        lastKnownUsername = nil
        cachedIsPremium = false
    }

    // MARK: - Search & Smart Mirror Matching

    func searchMirrors(
        query: String,
        year: Int? = nil,
        season: Int? = nil,
        episode: Int? = nil
    ) async throws -> [StreamMirror] {
        var fullQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !fullQuery.isEmpty else { return [] }

        if let season, let episode {
            fullQuery += " " + String(format: "S%02dE%02d", season, episode)
        } else if let year {
            fullQuery += " \(year)"
        }

        guard let encoded = fullQuery.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let searchURL = URL(string: "/hledej/\(encoded)", relativeTo: APIConfig.prehrajToBaseURL)?.absoluteURL else {
            throw PrehrajToError.networkError("Neplatný vyhľadávací dotaz")
        }

        let html = try await fetchHTML(url: searchURL)
        return PrehrajToParser.parseSearchResults(
            from: html,
            query: query,
            year: year,
            season: season,
            episode: episode,
            isPremiumAccount: cachedIsPremium
        )
    }

    func searchMirrorsSmart(
        localizedTitle: String,
        originalTitle: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ) async throws -> [StreamMirror] {
        var queries: [(String, Int?)] = []
        let cleanOrig = originalTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLoc = localizedTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        if !cleanOrig.isEmpty {
            queries.append((cleanOrig, season == nil ? year : nil))
        }
        if !cleanLoc.isEmpty && cleanLoc.caseInsensitiveCompare(cleanOrig) != .orderedSame {
            queries.append((cleanLoc, season == nil ? year : nil))
        }
        // Fallback without year if movie
        if season == nil, !cleanOrig.isEmpty {
            queries.append((cleanOrig, nil))
        }

        var merged: [String: StreamMirror] = [:]
        for (q, yr) in queries {
            let batch = try await searchMirrors(query: q, year: yr, season: season, episode: episode)
            for mirror in batch {
                if let existing = merged[mirror.id] {
                    if mirror.matchScore > existing.matchScore {
                        merged[mirror.id] = mirror
                    }
                } else {
                    merged[mirror.id] = mirror
                }
            }
            if merged.count >= 12 {
                break
            }
        }

        return merged.values.sorted { lhs, rhs in
            if lhs.matchScore != rhs.matchScore { return lhs.matchScore > rhs.matchScore }
            if lhs.resolution != rhs.resolution { return lhs.resolution > rhs.resolution }
            return (lhs.fileSizeBytes ?? 0) > (rhs.fileSizeBytes ?? 0)
        }
    }

    // MARK: - Direct Stream Resolution

    func resolveStreamURL(for mirror: StreamMirror) async throws -> ResolvedStream {
        let html = try await fetchHTML(url: mirror.pageURL)

        let lower = html.lowercased()
        if lower.contains("premium účet vypršel") || lower.contains("vypršelo premium") {
            throw PrehrajToError.premiumExpired
        }

        guard let extracted = PrehrajToParser.parseDirectStreamSources(from: html, pageURL: mirror.pageURL) else {
            throw PrehrajToError.sourceUnavailable
        }

        var headers: [String: String] = [
            "User-Agent": APIConfig.prehrajToUserAgent,
            "Referer": mirror.pageURL.absoluteString,
            "Origin": APIConfig.prehrajToBaseURL.absoluteString
        ]
        if let cookieHeader = currentCookieHeader(for: extracted.streamURL) {
            headers["Cookie"] = cookieHeader
        }

        return ResolvedStream(
            mirror: mirror,
            streamURL: extracted.streamURL,
            httpHeaders: headers,
            externalSubtitles: extracted.subtitles,
            isVIPResolved: cachedIsPremium || mirror.isVIPFastStream,
            resolvedAt: Date()
        )
    }

    // MARK: - Networking Helpers

    private func fetchHTML(url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(APIConfig.prehrajToUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let cookieHeader = currentCookieHeader(for: url) {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await performDataRequest(request)
        guard let http = response as? HTTPURLResponse else {
            throw PrehrajToError.networkError("Neplatná odpoveď")
        }
        guard (200...399).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw PrehrajToError.sessionExpired
            }
            if http.statusCode == 404 || http.statusCode == 410 {
                throw PrehrajToError.sourceUnavailable
            }
            throw PrehrajToError.networkError("HTTP \(http.statusCode)")
        }

        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw PrehrajToError.parsingError("Nečitateľné kódovanie")
        }
        return html
    }

    private func performDataRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw PrehrajToError.networkError(error.localizedDescription)
        }
    }

    private func formURLEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
