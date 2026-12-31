import Foundation

enum APIConfig {
    // MARK: - TMDB Configuration
    // Rotate these credentials here if needed.
    static let tmdbAPIKey = "5d8be7d3ffe574c1161ae1bc5718e7a2"
    static let tmdbReadAccessToken = "eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI1ZDhiZTdkM2ZmZTU3NGMxMTYxYWUxYmM1NzE4ZTdhMiIsIm5iZiI6MTc5NjQzNS44NDIsInN1YiI6IjY1NjExNTIzNzU3NGMxMTYxYWUxYmM1NzE4ZTdhMiIsInNjb3BlcyI6WyJhcGlfcmVhZCJdLCJ2ZXJzaW9uIjoxfQ.IX2HCKWZhVas6YTo_idoJJfrUru0899_-cDthlg5Jjs"
    static let tmdbBaseURL = URL(string: "https://api.themoviedb.org/3")!
    static let tmdbImageBaseURL = "https://image.tmdb.org/t/p/"

    static let tmdbPreferredLanguages = ["sk-SK", "cs-CZ", "en-US"]
    static let tmdbImageIncludeLanguages = "sk,cs,en,null"

    // MARK: - Prehraj.to Configuration
    static let prehrajToBaseURL = URL(string: "https://prehraj.to")!
    static let prehrajToUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    // MARK: - Keychain Identifiers
    static let keychainService = "sk.prehrajtv.app.keychain"
    static let keychainCookiesAccount = "prehrajto.session.cookies"
    static let keychainCredentialsAccount = "prehrajto.session.credentials"
    static let keychainProfileAccount = "prehrajto.session.profile"

    // MARK: - Image URL Helpers
    enum ImageSize {
        case posterMedium
        case posterLarge
        case backdropLarge
        case original
        case profileMedium
        case stillMedium

        var pathSegment: String {
            switch self {
            case .posterMedium: return "w500"
            case .posterLarge: return "w780"
            case .backdropLarge: return "w1280"
            case .original: return "original"
            case .profileMedium: return "w185"
            case .stillMedium: return "w500"
            }
        }
    }

    static func tmdbImageURL(path: String?, size: ImageSize) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        let normalized = path.hasPrefix("/") ? path : "/\(path)"
        return URL(string: "\(tmdbImageBaseURL)\(size.pathSegment)\(normalized)")
    }
}
