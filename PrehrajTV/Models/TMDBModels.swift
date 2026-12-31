import Foundation

enum MediaType: String, Codable, Hashable, CaseIterable, Sendable {
    case movie
    case tv

    var tmdbPath: String { rawValue }

    var slovakTitle: String {
        switch self {
        case .movie: return "Film"
        case .tv: return "Seriál"
        }
    }
}

enum TrendingMediaType: String, Sendable {
    case all
    case movie
    case tv
}

enum TrendingTimeWindow: String, Sendable {
    case day
    case week
}

struct TMDBPagedResponse<T: Decodable & Sendable>: Decodable, Sendable {
    let page: Int
    let results: [T]
    let totalPages: Int
    let totalResults: Int

    enum CodingKeys: String, CodingKey {
        case page, results
        case totalPages = "total_pages"
        case totalResults = "total_results"
    }
}

struct TMDBGenre: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
}

struct TMDBGenreListResponse: Decodable, Sendable {
    let genres: [TMDBGenre]
}

struct TMDBMediaItem: Codable, Identifiable, Hashable, Sendable {
    let id: Int
    let mediaTypeRaw: String?
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let voteAverage: Double?
    let voteCount: Int?
    let popularity: Double?
    let genreIds: [Int]?

    enum CodingKeys: String, CodingKey {
        case id, title, name, overview, popularity
        case mediaTypeRaw = "media_type"
        case originalTitle = "original_title"
        case originalName = "original_name"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case genreIds = "genre_ids"
    }

    var resolvedMediaType: MediaType {
        if let raw = mediaTypeRaw, let type = MediaType(rawValue: raw) {
            return type
        }
        if name != nil && title == nil {
            return .tv
        }
        return .movie
    }

    var displayTitle: String {
        let candidate = (title ?? name ?? originalTitle ?? originalName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? "Bez názvu" : candidate
    }

    var originalDisplayTitle: String {
        let candidate = (originalTitle ?? originalName ?? displayTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? displayTitle : candidate
    }

    var releaseYear: Int? {
        let dateStr = releaseDate ?? firstAirDate ?? ""
        guard dateStr.count >= 4 else { return nil }
        return Int(dateStr.prefix(4))
    }

    var formattedRating: String {
        guard let voteAverage, voteAverage > 0 else { return "—" }
        return String(format: "%.1f", voteAverage)
    }

    var posterURL: URL? {
        APIConfig.tmdbImageURL(path: posterPath, size: .posterMedium)
    }

    var posterLargeURL: URL? {
        APIConfig.tmdbImageURL(path: posterPath, size: .posterLarge)
    }

    var backdropURL: URL? {
        APIConfig.tmdbImageURL(path: backdropPath, size: .backdropLarge)
    }

    var originalBackdropURL: URL? {
        APIConfig.tmdbImageURL(path: backdropPath, size: .original)
    }
}

struct TMDBDetail: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let title: String?
    let name: String?
    let originalTitle: String?
    let originalName: String?
    let tagline: String?
    let overview: String?
    let posterPath: String?
    let backdropPath: String?
    let releaseDate: String?
    let firstAirDate: String?
    let runtime: Int?
    let episodeRunTime: [Int]?
    let voteAverage: Double?
    let voteCount: Int?
    let genres: [TMDBGenre]?
    let numberOfSeasons: Int?
    let numberOfEpisodes: Int?
    let seasons: [TMDBSeasonSummary]?
    let credits: TMDBCredits?
    let videos: TMDBVideoResponse?
    let images: TMDBImagesResponse?
    let similar: TMDBPagedResponse<TMDBMediaItem>?

    enum CodingKeys: String, CodingKey {
        case id, title, name, tagline, overview, runtime, genres, seasons, credits, videos, images, similar
        case originalTitle = "original_title"
        case originalName = "original_name"
        case posterPath = "poster_path"
        case backdropPath = "backdrop_path"
        case releaseDate = "release_date"
        case firstAirDate = "first_air_date"
        case episodeRunTime = "episode_run_time"
        case voteAverage = "vote_average"
        case voteCount = "vote_count"
        case numberOfSeasons = "number_of_seasons"
        case numberOfEpisodes = "number_of_episodes"
    }

    static func == (lhs: TMDBDetail, rhs: TMDBDetail) -> Bool {
        lhs.id == rhs.id && lhs.displayTitle == rhs.displayTitle
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(displayTitle)
    }

    var mediaType: MediaType {
        (seasons != nil || name != nil) && title == nil ? .tv : .movie
    }

    var displayTitle: String {
        let candidate = (title ?? name ?? originalTitle ?? originalName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? "Bez názvu" : candidate
    }

    var originalDisplayTitle: String {
        let candidate = (originalTitle ?? originalName ?? displayTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        return candidate.isEmpty ? displayTitle : candidate
    }

    var releaseYear: Int? {
        let dateStr = releaseDate ?? firstAirDate ?? ""
        guard dateStr.count >= 4 else { return nil }
        return Int(dateStr.prefix(4))
    }

    var runtimeMinutes: Int? {
        if let runtime, runtime > 0 { return runtime }
        return episodeRunTime?.first
    }

    var formattedRuntime: String? {
        guard let minutes = runtimeMinutes, minutes > 0 else { return nil }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return "\(hours) h \(mins) min"
        }
        return "\(mins) min"
    }

    var formattedRating: String {
        guard let voteAverage, voteAverage > 0 else { return "—" }
        return String(format: "%.1f", voteAverage)
    }

    var posterURL: URL? {
        APIConfig.tmdbImageURL(path: posterPath, size: .posterLarge)
    }

    var backdropURL: URL? {
        APIConfig.tmdbImageURL(path: backdropPath, size: .original)
    }

    var preferredLogoURL: URL? {
        guard let logos = images?.logos, !logos.isEmpty else { return nil }
        let ranked = logos.sorted { lhs, rhs in
            let lRank = languagePriority(lhs.iso6391)
            let rRank = languagePriority(rhs.iso6391)
            if lRank != rRank { return lRank < rRank }
            return (lhs.voteAverage ?? 0) > (rhs.voteAverage ?? 0)
        }
        return APIConfig.tmdbImageURL(path: ranked.first?.filePath, size: .posterMedium)
    }

    var primaryTrailer: TMDBVideo? {
        let all = videos?.results ?? []
        return all.first(where: { $0.site == "YouTube" && $0.type == "Trailer" && $0.official == true })
            ?? all.first(where: { $0.site == "YouTube" && $0.type == "Trailer" })
            ?? all.first(where: { $0.site == "YouTube" })
    }

    var regularSeasons: [TMDBSeasonSummary] {
        (seasons ?? []).filter { $0.seasonNumber > 0 }.sorted { $0.seasonNumber < $1.seasonNumber }
    }

    func toMediaItem(explicitType: MediaType? = nil) -> TMDBMediaItem {
        let resolvedType = explicitType ?? mediaType
        return TMDBMediaItem(
            id: id,
            mediaTypeRaw: resolvedType.rawValue,
            title: title,
            name: name,
            originalTitle: originalTitle,
            originalName: originalName,
            overview: overview,
            posterPath: posterPath,
            backdropPath: backdropPath,
            releaseDate: releaseDate,
            firstAirDate: firstAirDate,
            voteAverage: voteAverage,
            voteCount: voteCount,
            popularity: nil,
            genreIds: genres?.map(\.id)
        )
    }

    private func languagePriority(_ code: String?) -> Int {
        switch code {
        case "sk": return 0
        case "cs": return 1
        case "en": return 2
        case nil: return 3
        default: return 4
        }
    }
}

struct TMDBCredits: Decodable, Sendable {
    let cast: [TMDBCastMember]
}

struct TMDBCastMember: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?
    let order: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, character, order
        case profilePath = "profile_path"
    }

    var profileURL: URL? {
        APIConfig.tmdbImageURL(path: profilePath, size: .profileMedium)
    }
}

struct TMDBVideoResponse: Decodable, Sendable {
    let results: [TMDBVideo]
}

struct TMDBVideo: Decodable, Identifiable, Hashable, Sendable {
    let id: String
    let key: String
    let name: String
    let site: String
    let type: String
    let official: Bool?

    var youtubeURL: URL? {
        guard site == "YouTube" else { return nil }
        return URL(string: "https://www.youtube.com/watch?v=\(key)")
    }
}

struct TMDBImagesResponse: Decodable, Sendable {
    let backdrops: [TMDBImageAsset]?
    let logos: [TMDBImageAsset]?
    let posters: [TMDBImageAsset]?
}

struct TMDBImageAsset: Decodable, Hashable, Sendable {
    let filePath: String
    let iso6391: String?
    let voteAverage: Double?
    let width: Int?
    let height: Int?

    enum CodingKeys: String, CodingKey {
        case width, height
        case filePath = "file_path"
        case iso6391 = "iso_639_1"
        case voteAverage = "vote_average"
    }
}

struct TMDBSeasonSummary: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let seasonNumber: Int
    let episodeCount: Int?
    let airDate: String?
    let posterPath: String?

    enum CodingKeys: String, CodingKey {
        case id, name, overview
        case seasonNumber = "season_number"
        case episodeCount = "episode_count"
        case airDate = "air_date"
        case posterPath = "poster_path"
    }
}

struct TMDBSeasonDetail: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let seasonNumber: Int
    let episodes: [TMDBEpisode]

    enum CodingKeys: String, CodingKey {
        case id, name, overview, episodes
        case seasonNumber = "season_number"
    }
}

struct TMDBEpisode: Decodable, Identifiable, Hashable, Sendable {
    let id: Int
    let name: String
    let overview: String?
    let episodeNumber: Int
    let seasonNumber: Int
    let stillPath: String?
    let airDate: String?
    let runtime: Int?
    let voteAverage: Double?

    enum CodingKeys: String, CodingKey {
        case id, name, overview, runtime
        case episodeNumber = "episode_number"
        case seasonNumber = "season_number"
        case stillPath = "still_path"
        case airDate = "air_date"
        case voteAverage = "vote_average"
    }

    var stillURL: URL? {
        APIConfig.tmdbImageURL(path: stillPath, size: .stillMedium)
    }

    var codeString: String {
        String(format: "S%02dE%02d", seasonNumber, episodeNumber)
    }
}
