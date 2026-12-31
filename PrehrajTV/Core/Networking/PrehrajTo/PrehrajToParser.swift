import Foundation

/// Isolated HTML/JSON parser helpers for Prehraj.to.
/// If Prehraj.to updates its frontend markup or class names, adjust the regex patterns here.
enum PrehrajToParser {

    struct LoginFormDetails: Sendable {
        let actionPath: String
        let hiddenFields: [String: String]
        let emailFieldName: String
        let passwordFieldName: String
    }

    // MARK: - Login Form & Auth Detection

    static func parseLoginForm(from html: String) -> LoginFormDetails {
        var hiddenFields: [String: String] = [:]

        // Match hidden inputs such as CSRF / Nette `_do` tokens
        let hiddenInputPattern = #"<input[^>]*type=["']hidden["'][^>]*>"#
        for tag in matches(for: hiddenInputPattern, in: html) {
            if let name = firstCapture(for: #"name=["']([^"']+)["']"#, in: tag),
               let value = firstCapture(for: #"value=["']([^"']*)["']"#, in: tag) {
                hiddenFields[name] = decodeHTMLEntities(value)
            }
        }

        // Default Nette / Prehraj.to form action if present
        let actionPath = firstCapture(
            for: #"<form[^>]*id=["'][^"']*login[^"']*["'][^>]*action=["']([^"']+)["']"#,
            in: html
        ) ?? firstCapture(
            for: #"<form[^>]*action=["']([^"']*(?:login|prihlaseni|sign)[^"']*)["']"#,
            in: html
        ) ?? "/?do=login-loginForm-submit"

        let emailField = firstCapture(
            for: #"<input[^>]*type=["']email["'][^>]*name=["']([^"']+)["']"#,
            in: html
        ) ?? "email"

        let passwordField = firstCapture(
            for: #"<input[^>]*type=["']password["'][^>]*name=["']([^"']+)["']"#,
            in: html
        ) ?? "password"

        return LoginFormDetails(
            actionPath: decodeHTMLEntities(actionPath),
            hiddenFields: hiddenFields,
            emailFieldName: emailField,
            passwordFieldName: passwordField
        )
    }

    static func containsCaptchaOrTwoFactor(in html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("g-recaptcha")
            || lower.contains("cf-turnstile")
            || lower.contains("h-captcha")
            || lower.contains("captcha")
            || lower.contains("two-factor")
            || lower.contains("dvoufázové")
    }

    static func containsInvalidLoginMessage(in html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("nesprávné heslo")
            || lower.contains("nesprávný e-mail")
            || lower.contains("neplatné přihlašovací")
            || lower.contains("špatné heslo")
            || lower.contains("invalid credentials")
            || lower.contains("uživatel neexistuje")
    }

    static func isAuthenticatedHTML(_ html: String) -> Bool {
        let lower = html.lowercased()
        return lower.contains("odhlasit")
            || lower.contains("odhlásit")
            || lower.contains("logout")
            || lower.contains("/muj-ucet")
            || lower.contains("/profil")
            || lower.contains("premium aktivní")
            || lower.contains("vip účet")
    }

    // MARK: - Account Profile Parsing

    static func parseAccountProfile(from html: String, fallbackUsername: String?) -> AccountProfile? {
        guard isAuthenticatedHTML(html) else { return nil }

        let email = firstCapture(
            for: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#,
            in: html
        )

        let username = firstCapture(
            for: #"class=["'][^"']*(?:user-name|profile-name|account-email)[^"']*["'][^>]*>([^<]+)<"#,
            in: html
        )?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? email
            ?? fallbackUsername
            ?? "Prehraj.to účet"

        let lower = html.lowercased()
        let hasPremium = lower.contains("premium aktiv")
            || lower.contains("vip aktiv")
            || lower.contains("premium účet")
            || lower.contains("neomezené stahování")
            || lower.contains("bez omezení")
            || lower.contains("premium do")
            || lower.contains("platnost do")

        let expiresAt = firstCapture(
            for: #"(?:platnost\s+do|premium\s+do|vyprší|aktivní\s+do)[^0-9]{0,20}(\d{1,2}\.\s*\d{1,2}\.\s*\d{4}(?:\s+\d{1,2}:\d{2})?)"#,
            in: html,
            options: [.caseInsensitive]
        )

        let credit = firstCapture(
            for: #"(?:kredit|zbývá|data|kvóta)[^0-9]{0,20}(\d+(?:[.,]\d+)?\s*(?:GB|MB|TB|Kč|€|dní|dnů))"#,
            in: html,
            options: [.caseInsensitive]
        )

        return AccountProfile(
            username: decodeHTMLEntities(username),
            email: email,
            tier: hasPremium ? .premium : .standard,
            expiresAtText: expiresAt,
            remainingCreditText: credit,
            lastVerifiedAt: Date()
        )
    }

    // MARK: - Search Results Parsing

    static func parseSearchResults(
        from html: String,
        query: String,
        year: Int?,
        season: Int?,
        episode: Int?,
        isPremiumAccount: Bool
    ) -> [StreamMirror] {
        var mirrors: [StreamMirror] = []
        var seenURLs = Set<String>()

        // Primary pattern: Prehraj.to video item anchors/cards
        let cardPatterns = [
            #"<a[^>]*class=["'][^"']*video--link[^"']*["'][^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#,
            #"<div[^>]*class=["'][^"']*video__item[^"']*["'][^>]*>([\s\S]*?)</div>\s*</div>"#,
            #"<a[^>]*href=["'](/file/[^"']+|/[^"']+/[a-f0-9]{10,})["'][^>]*title=["']([^"']+)["'][^>]*>"#
        ]

        // 1) Try structured video--link blocks
        let linkRegex = try? NSRegularExpression(pattern: cardPatterns[0], options: [.caseInsensitive])
        let nsHTML = html as NSString
        if let linkRegex {
            let results = linkRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
            for match in results {
                guard match.numberOfRanges >= 3 else { continue }
                let href = nsHTML.substring(with: match.range(at: 1))
                let inner = nsHTML.substring(with: match.range(at: 2))
                guard let mirror = buildMirror(
                    href: href,
                    blockHTML: inner,
                    fallbackTitle: nil,
                    query: query,
                    year: year,
                    season: season,
                    episode: episode,
                    isPremiumAccount: isPremiumAccount
                ) else { continue }

                if seenURLs.insert(mirror.pageURL.absoluteString).inserted {
                    mirrors.append(mirror)
                }
            }
        }

        // 2) Fallback: anchor links with title attribute pointing to Prehraj.to video slugs
        if mirrors.isEmpty {
            let fallbackRegex = try? NSRegularExpression(pattern: cardPatterns[2], options: [.caseInsensitive])
            if let fallbackRegex {
                let results = fallbackRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
                for match in results {
                    guard match.numberOfRanges >= 3 else { continue }
                    let href = nsHTML.substring(with: match.range(at: 1))
                    let title = nsHTML.substring(with: match.range(at: 2))
                    guard let mirror = buildMirror(
                        href: href,
                        blockHTML: title,
                        fallbackTitle: title,
                        query: query,
                        year: year,
                        season: season,
                        episode: episode,
                        isPremiumAccount: isPremiumAccount
                    ) else { continue }

                    if seenURLs.insert(mirror.pageURL.absoluteString).inserted {
                        mirrors.append(mirror)
                    }
                }
            }
        }

        return mirrors.sorted { lhs, rhs in
            if lhs.matchScore != rhs.matchScore {
                return lhs.matchScore > rhs.matchScore
            }
            if lhs.resolution != rhs.resolution {
                return lhs.resolution > rhs.resolution
            }
            return (lhs.fileSizeBytes ?? 0) > (rhs.fileSizeBytes ?? 0)
        }
    }

    private static func buildMirror(
        href: String,
        blockHTML: String,
        fallbackTitle: String?,
        query: String,
        year: Int?,
        season: Int?,
        episode: Int?,
        isPremiumAccount: Bool
    ) -> StreamMirror? {
        let cleanHref = decodeHTMLEntities(href).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHref.isEmpty,
              !cleanHref.contains("/hledej/"),
              !cleanHref.contains("javascript:") else {
            return nil
        }

        guard let pageURL = URL(string: cleanHref, relativeTo: APIConfig.prehrajToBaseURL)?.absoluteURL else {
            return nil
        }

        let extractedTitle = firstCapture(
            for: #"class=["'][^"']*video__title[^"']*["'][^>]*>([\s\S]*?)</"#,
            in: blockHTML
        ) ?? firstCapture(
            for: #"<h[234][^>]*>([\s\S]*?)</h[234]>"#,
            in: blockHTML
        ) ?? fallbackTitle ?? pageURL.lastPathComponent

        let cleanTitle = stripHTMLTags(decodeHTMLEntities(extractedTitle))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }

        let thumbStr = firstCapture(
            for: #"(?:data-src|src)=["'](https?://[^"']+\.(?:jpg|jpeg|png|webp)[^"']*)["']"#,
            in: blockHTML
        )
        let thumbnailURL = thumbStr.flatMap(URL.init(string:))

        let durationText = firstCapture(
            for: #"class=["'][^"']*video__tag--time[^"']*["'][^>]*>([^<]+)<"#,
            in: blockHTML
        )?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? firstCapture(for: #"\b(\d{1,2}:\d{2}(?::\d{2})?)\b"#, in: blockHTML)

        let sizeText = firstCapture(
            for: #"class=["'][^"']*video__tag--size[^"']*["'][^>]*>([^<]+)<"#,
            in: blockHTML
        )?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? firstCapture(for: #"\b(\d+(?:[.,]\d+)?\s*(?:GB|MB|GiB|MiB))\b"#, in: blockHTML, options: [.caseInsensitive])

        let sizeBytes = parseFileSizeBytes(sizeText)
        let resolution = detectResolution(in: cleanTitle + " " + blockHTML)
        let hdrFormats = detectHDR(in: cleanTitle)
        let audioFormat = detectAudio(in: cleanTitle)
        let languages = detectLanguages(in: cleanTitle)
        let ext = detectExtension(in: cleanTitle)

        let score = computeMatchScore(
            candidateTitle: cleanTitle,
            query: query,
            year: year,
            season: season,
            episode: episode,
            resolution: resolution,
            languages: languages,
            sizeBytes: sizeBytes
        )

        return StreamMirror(
            id: pageURL.absoluteString,
            title: cleanTitle,
            pageURL: pageURL,
            thumbnailURL: thumbnailURL,
            durationText: durationText,
            fileSizeText: sizeText,
            fileSizeBytes: sizeBytes,
            resolution: resolution,
            hdrFormats: hdrFormats,
            audioFormat: audioFormat,
            languages: languages,
            fileExtension: ext,
            isVIPFastStream: isPremiumAccount,
            matchScore: score
        )
    }

    // MARK: - Direct Stream & Subtitle Extraction

    struct ExtractedMediaSources: Sendable {
        let streamURL: URL
        let subtitles: [ExternalSubtitleTrack]
    }

    static func parseDirectStreamSources(from html: String, pageURL: URL) -> ExtractedMediaSources? {
        var candidates: [(url: URL, priority: Int)] = []

        // 1. Premium direct download / VIP source links
        let vipDownloadPatterns = [
            #"href=["'](https?://[^"']*(?:download|premium|vip|stahnout)[^"']*)["']"#,
            #"data-download-url=["'](https?://[^"']+)["']"#
        ]
        for pattern in vipDownloadPatterns {
            for urlStr in captures(for: pattern, in: html) {
                let decoded = decodeHTMLEntities(urlStr).replacingOccurrences(of: #"\/"#, with: "/")
                if let url = URL(string: decoded), isLikelyMediaURL(url) {
                    candidates.append((url, 100))
                }
            }
        }

        // 2. JWPlayer / Video.js `sources = [...]` JSON or JS arrays
        let jsSourcePattern = #"file\s*:\s*["'](https?:\\?/\\?/[^"']+)["']"#
        for raw in captures(for: jsSourcePattern, in: html) {
            let cleaned = raw.replacingOccurrences(of: #"\/"#, with: "/")
            if let url = URL(string: cleaned) {
                let priority = scoreStreamURL(url)
                candidates.append((url, priority))
            }
        }

        // 3. HTML5 `<source src="...">` tags
        let sourceTagPattern = #"<source[^>]*src=["'](https?://[^"']+)["'][^>]*>"#
        for raw in captures(for: sourceTagPattern, in: html) {
            let cleaned = decodeHTMLEntities(raw)
            if let url = URL(string: cleaned) {
                candidates.append((url, scoreStreamURL(url)))
            }
        }

        // 4. Generic direct mp4 / m3u8 / mkv URLs in scripts
        let genericMediaPattern = #"https?:\\?/\\?/[^"'\s<>]+\.(?:m3u8|mp4|mkv|avi)(?:\?[^"'\s<>]*)?"#
        for raw in matches(for: genericMediaPattern, in: html) {
            let cleaned = decodeHTMLEntities(raw).replacingOccurrences(of: #"\/"#, with: "/")
            if let url = URL(string: cleaned) {
                candidates.append((url, scoreStreamURL(url)))
            }
        }

        guard let best = candidates.sorted(by: { $0.priority > $1.priority }).first else {
            return nil
        }

        let subtitles = parseExternalSubtitles(from: html, baseURL: pageURL)
        return ExtractedMediaSources(streamURL: best.url, subtitles: subtitles)
    }

    static func parseExternalSubtitles(from html: String, baseURL: URL) -> [ExternalSubtitleTrack] {
        var tracks: [ExternalSubtitleTrack] = []
        var seen = Set<String>()

        // HTML5 <track kind="subtitles" src="..." srclang="..." label="...">
        let trackTagPattern = #"<track[^>]*>"#
        for tag in matches(for: trackTagPattern, in: html) {
            guard let src = firstCapture(for: #"src=["']([^"']+)["']"#, in: tag) else { continue }
            guard let url = URL(string: decodeHTMLEntities(src), relativeTo: baseURL)?.absoluteURL else { continue }
            guard seen.insert(url.absoluteString).inserted else { continue }

            let label = firstCapture(for: #"label=["']([^"']+)["']"#, in: tag) ?? "Titulky"
            let lang = firstCapture(for: #"srclang=["']([^"']+)["']"#, in: tag) ?? "sk"
            tracks.append(ExternalSubtitleTrack(id: url.absoluteString, label: decodeHTMLEntities(label), languageCode: lang, url: url))
        }

        // JS player tracks: { file: "...vtt", label: "CZ" }
        let jsTrackPattern = #"file\s*:\s*["'](https?:\\?/\\?/[^"']+\.(?:vtt|srt)[^"']*)["']"#
        for raw in captures(for: jsTrackPattern, in: html) {
            let cleaned = raw.replacingOccurrences(of: #"\/"#, with: "/")
            guard let url = URL(string: cleaned), seen.insert(url.absoluteString).inserted else { continue }
            let lower = cleaned.lowercased()
            let lang = lower.contains("sk") ? "sk" : (lower.contains("cz") || lower.contains("cs") ? "cs" : "en")
            let label = lang == "sk" ? "Slovenské titulky" : (lang == "cs" ? "České titulky" : "Anglické titulky")
            tracks.append(ExternalSubtitleTrack(id: url.absoluteString, label: label, languageCode: lang, url: url))
        }

        return tracks
    }

    // MARK: - Metadata Extraction & Scoring

    static func detectResolution(in text: String) -> VideoResolution {
        let lower = text.lowercased()
        if lower.contains("2160p") || lower.contains("4k") || lower.contains("uhd") {
            return .uhd4K
        }
        if lower.contains("1080p") || lower.contains("fullhd") || lower.contains("fhd") {
            return .fhd1080
        }
        if lower.contains("720p") || lower.contains("hdrip") {
            return .hd720
        }
        if lower.contains("480p") || lower.contains("dvdrip") {
            return .sd480
        }
        return .unknown
    }

    static func detectHDR(in text: String) -> [HDRFormat] {
        let lower = text.lowercased()
        var formats: [HDRFormat] = []
        if lower.contains("dolby vision") || lower.contains("dovi") || lower.range(of: #"\bdv\b"#, options: .regularExpression) != nil {
            formats.append(.dolbyVision)
        }
        if lower.contains("hdr10+") {
            formats.append(.hdr10Plus)
        } else if lower.contains("hdr10") || lower.contains("hdr") {
            formats.append(.hdr10)
        }
        return formats
    }

    static func detectAudio(in text: String) -> AudioFormat? {
        let lower = text.lowercased()
        if lower.contains("atmos") { return .atmos }
        if lower.contains("truehd") { return .trueHD }
        if lower.contains("dts-hd") || lower.contains("dtshd") { return .dtsHD }
        if lower.contains("dts") { return .dts }
        if lower.contains("ddp") || lower.contains("dd+") || lower.contains("eac3") { return .ddPlus51 }
        if lower.contains("ac3") || lower.contains("dd5.1") { return .ac3 }
        if lower.contains("aac") { return .aac }
        return nil
    }

    static func detectLanguages(in text: String) -> [LanguageTag] {
        let lower = text.lowercased()
        var tags: [LanguageTag] = []

        if lower.contains("sk dab") || lower.contains("skdub") || lower.range(of: #"\bsk\b"#, options: .regularExpression) != nil {
            tags.append(.sk)
        }
        if lower.contains("cz dab") || lower.contains("czdub") || lower.contains("dabing") || lower.range(of: #"\bcz\b"#, options: .regularExpression) != nil {
            tags.append(.cz)
        }
        if lower.contains("sk tit") || lower.contains("sktit") {
            tags.append(.skSub)
        }
        if lower.contains("cz tit") || lower.contains("cztit") || lower.contains("titulky") {
            tags.append(.czSub)
        }
        if lower.range(of: #"\ben\b|\beng\b"#, options: .regularExpression) != nil {
            tags.append(.en)
        }
        if lower.contains("multi") {
            tags.append(.multi)
        }
        return tags
    }

    static func detectExtension(in text: String) -> String? {
        firstCapture(for: #"\.(mp4|mkv|avi|m3u8|mov)\b"#, in: text, options: [.caseInsensitive])?.lowercased()
    }

    static func parseFileSizeBytes(_ text: String?) -> Int64? {
        guard let text else { return nil }
        let normalized = text.replacingOccurrences(of: ",", with: ".").uppercased()
        guard let valueStr = firstCapture(for: #"(\d+(?:\.\d+)?)"#, in: normalized),
              let value = Double(valueStr) else { return nil }

        if normalized.contains("TB") { return Int64(value * 1_099_511_627_776) }
        if normalized.contains("GB") || normalized.contains("GIB") { return Int64(value * 1_073_741_824) }
        if normalized.contains("MB") || normalized.contains("MIB") { return Int64(value * 1_048_576) }
        return Int64(value)
    }

    private static func computeMatchScore(
        candidateTitle: String,
        query: String,
        year: Int?,
        season: Int?,
        episode: Int?,
        resolution: VideoResolution,
        languages: [LanguageTag],
        sizeBytes: Int64?
    ) -> Double {
        let normCandidate = normalizeForMatching(candidateTitle)
        let normQuery = normalizeForMatching(query)
        let queryWords = normQuery.split(separator: " ").map(String.init).filter { $0.count >= 2 }

        var score: Double = 0
        if !queryWords.isEmpty {
            let matchedWords = queryWords.filter { normCandidate.contains($0) }.count
            score += (Double(matchedWords) / Double(queryWords.count)) * 50.0
        }

        if let year, normCandidate.contains(String(year)) {
            score += 18.0
        }

        if let season, let episode {
            let sxe1 = String(format: "s%02de%02d", season, episode)
            let sxe2 = "\(season)x\(String(format: "%02d", episode))"
            if normCandidate.contains(sxe1) || normCandidate.contains(sxe2) {
                score += 35.0
            } else {
                score -= 25.0
            }
        }

        // Resolution bonus
        switch resolution {
        case .uhd4K: score += 16
        case .fhd1080: score += 12
        case .hd720: score += 7
        case .sd480: score += 2
        case .unknown: break
        }

        // Prefer SK / CZ audio
        if languages.contains(.sk) { score += 14 }
        if languages.contains(.cz) { score += 12 }
        if languages.contains(.skSub) || languages.contains(.czSub) { score += 5 }

        // Slight bonus for healthy file size (> 1 GB)
        if let sizeBytes, sizeBytes > 1_000_000_000 {
            score += 4
        }

        return score
    }

    private static func normalizeForMatching(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "sk_SK"))
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isLikelyMediaURL(_ url: URL) -> Bool {
        let lower = url.absoluteString.lowercased()
        return lower.contains(".mp4")
            || lower.contains(".mkv")
            || lower.contains(".m3u8")
            || lower.contains("download")
            || lower.contains("stream")
            || lower.contains("video")
    }

    private static func scoreStreamURL(_ url: URL) -> Int {
        let lower = url.absoluteString.lowercased()
        var score = 10
        if lower.contains("2160") || lower.contains("4k") { score += 40 }
        else if lower.contains("1080") { score += 30 }
        else if lower.contains("720") { score += 20 }

        if lower.contains(".mp4") { score += 15 }
        if lower.contains(".m3u8") { score += 12 }
        if lower.contains("premium") || lower.contains("vip") || lower.contains("download") { score += 25 }
        return score
    }

    // MARK: - Regex & HTML Utilities

    private static func matches(for pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let nsText = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)).map {
            nsText.substring(with: $0.range)
        }
    }

    private static func captures(for pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let nsText = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: nsText.length)).compactMap {
            guard $0.numberOfRanges > 1 else { return nil }
            return nsText.substring(with: $0.range(at: 1))
        }
    }

    private static func firstCapture(for pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive]) -> String? {
        captures(for: pattern, in: text, options: options).first
    }

    private static func stripHTMLTags(_ html: String) -> String {
        html.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private static func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
    }
}
