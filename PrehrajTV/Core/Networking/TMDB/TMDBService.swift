import Foundation

enum TMDBError: LocalizedError, Sendable {
    case invalidURL
    case httpError(Int)
    case decodingError(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Neplatná adresa TMDB požiadavky."
        case .httpError(let code):
            return "TMDB server vrátil chybu (HTTP \(code))."
        case .decodingError(let detail):
            return "Nepodarilo sa spracovať odpoveď TMDB: \(detail)"
        case .networkError(let detail):
            return "Chyba siete pri pripájaní k TMDB: \(detail)"
        }
    }
}

enum DiscoverSortOption: String, CaseIterable, Identifiable, Sendable {
    case popularityDesc = "popularity.desc"
    case voteAverageDesc = "vote_average.desc"
    case newestDesc = "primary_release_date.desc"
    case firstAirDateDesc = "first_air_date.desc"

    var id: String { rawValue }

    var slovakTitle: String {
        switch self {
        case .popularityDesc: return "Najpopulárnejšie"
        case .voteAverageDesc: return "Najlepšie hodnotené"
        case .newestDesc, .firstAirDateDesc: return "Najnovšie"
        }
    }

    static func options(for mediaType: MediaType) -> [DiscoverSortOption] {
        switch mediaType {
        case .movie:
            return [.popularityDesc, .voteAverageDesc, .newestDesc]
        case .tv:
            return [.popularityDesc, .voteAverageDesc, .firstAirDateDesc]
        }
    }
}

protocol TMDBServiceProtocol: Sendable {
    func fetchTrending(mediaType: TrendingMediaType, timeWindow: TrendingTimeWindow, page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchPopularMovies(page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchTopRatedMovies(page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchNowPlayingMovies(page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchUpcomingMovies(page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchPopularSeries(page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchTopRatedSeries(page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func discover(type: MediaType, genreId: Int?, year: Int?, sortBy: String, page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func searchMulti(query: String, page: Int) async throws -> TMDBPagedResponse<TMDBMediaItem>
    func fetchDetails(id: Int, type: MediaType) async throws -> TMDBDetail
    func fetchSeasonDetails(tvId: Int, seasonNumber: Int) async throws -> TMDBSeasonDetail
    func fetchGenres(type: MediaType) async throws -> [TMDBGenre]
}

final class TMDBService: TMDBServiceProtocol, @unchecked Sendable {
    private let session: URLSession
    private let decoder: JSONDecoder

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.requestCachePolicy = .returnCacheDataElseLoad
            config.timeoutIntervalForRequest = 20
            config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
            self.session = URLSession(configuration: config)
        }
        self.decoder = JSONDecoder()
    }

    // MARK: - Core Request Builder

    private func performRequest<T: Decodable & Sendable>(
        path: String,
        queryItems: [URLQueryItem] = [],
        useAPIKeyFallback: Bool = false
    ) async throws -> T {
        guard var components = URLComponents(url: APIConfig.tmdbBaseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw TMDBError.invalidURL
        }

        var items = queryItems
        if useAPIKeyFallback {
            items.append(URLQueryItem(name: "api_key", value: APIConfig.tmdbAPIKey))
        }
        components.queryItems = items

        guard let url = components.url else {
            throw TMDBError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !useAPIKeyFallback && !APIConfig.tmdbReadAccessToken.isEmpty {
            request.setValue("Bearer \(APIConfig.tmdbReadAccessToken)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw TMDBError.networkError("Neplatná HTTP odpoveď.")
            }

            if http.statusCode == 401 && !useAPIKeyFallback {
                return try await performRequest(path: path, queryItems: queryItems, useAPIKeyFallback: true)
            }

            guard (200...299).contains(http.statusCode) else {
                throw TMDBError.httpError(http.statusCode)
            }

            do {
                return try decoder.decode(T.self, from: data)
            } catch {
                throw TMDBError.decodingError(error.localizedDescription)
            }
        } catch let error as TMDBError {
            throw error
        } catch {
            throw TMDBError.networkError(error.localizedDescription)
        }
    }

    // MARK: - Endpoints

    func fetchTrending(
        mediaType: TrendingMediaType = .all,
        timeWindow: TrendingTimeWindow = .week,
        page: Int = 1
    ) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        let response: TMDBPagedResponse<TMDBMediaItem> = try await performRequest(
            path: "trending/\(mediaType.rawValue)/\(timeWindow.rawValue)",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        return filterSupportedMedia(response)
    }

    func fetchPopularMovies(page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        try await performRequest(
            path: "movie/popular",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
    }

    func fetchTopRatedMovies(page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        try await performRequest(
            path: "movie/top_rated",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
    }

    func fetchNowPlayingMovies(page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        try await performRequest(
            path: "movie/now_playing",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
    }

    func fetchUpcomingMovies(page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        try await performRequest(
            path: "movie/upcoming",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
    }

    func fetchPopularSeries(page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        try await performRequest(
            path: "tv/popular",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
    }

    func fetchTopRatedSeries(page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        try await performRequest(
            path: "tv/top_rated",
            queryItems: [
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
    }

    func discover(
        type: MediaType,
        genreId: Int? = nil,
        year: Int? = nil,
        sortBy: String = DiscoverSortOption.popularityDesc.rawValue,
        page: Int = 1
    ) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        var items = [
            URLQueryItem(name: "language", value: "sk-SK"),
            URLQueryItem(name: "sort_by", value: sortBy),
            URLQueryItem(name: "include_adult", value: "false"),
            URLQueryItem(name: "page", value: String(page))
        ]
        if sortBy == DiscoverSortOption.voteAverageDesc.rawValue {
            items.append(URLQueryItem(name: "vote_count.gte", value: "200"))
        }
        if let genreId {
            items.append(URLQueryItem(name: "with_genres", value: String(genreId)))
        }
        if let year {
            let yearKey = type == .movie ? "primary_release_year" : "first_air_date_year"
            items.append(URLQueryItem(name: yearKey, value: String(year)))
        }

        let response: TMDBPagedResponse<TMDBMediaItem> = try await performRequest(
            path: "discover/\(type.tmdbPath)",
            queryItems: items
        )
        return response
    }

    func searchMulti(query: String, page: Int = 1) async throws -> TMDBPagedResponse<TMDBMediaItem> {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return TMDBPagedResponse(page: 1, results: [], totalPages: 1, totalResults: 0)
        }
        let response: TMDBPagedResponse<TMDBMediaItem> = try await performRequest(
            path: "search/multi",
            queryItems: [
                URLQueryItem(name: "query", value: trimmed),
                URLQueryItem(name: "language", value: "sk-SK"),
                URLQueryItem(name: "include_adult", value: "false"),
                URLQueryItem(name: "page", value: String(page))
            ]
        )
        return filterSupportedMedia(response)
    }

    func fetchDetails(id: Int, type: MediaType) async throws -> TMDBDetail {
        let primary: TMDBDetail = try await fetchDetailRaw(id: id, type: type, language: "sk-SK")

        let needsOverviewFallback = (primary.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let needsArtworkFallback = primary.backdropPath == nil || primary.preferredLogoURL == nil

        guard needsOverviewFallback || needsArtworkFallback else {
            return primary
        }

        var mergedOverview = primary.overview
        var mergedBackdrop = primary.backdropPath
        var mergedImages = primary.images
        var mergedVideos = primary.videos

        for fallbackLanguage in ["cs-CZ", "en-US"] {
            let stillNeedsOverview = (mergedOverview ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let stillNeedsBackdrop = mergedBackdrop == nil
            let stillNeedsLogo = (mergedImages?.logos?.isEmpty ?? true)
            let stillNeedsTrailer = (mergedVideos?.results.isEmpty ?? true)

            if !stillNeedsOverview && !stillNeedsBackdrop && !stillNeedsLogo && !stillNeedsTrailer {
                break
            }

            if let fallback = try? await fetchDetailRaw(id: id, type: type, language: fallbackLanguage) {
                if stillNeedsOverview, let ov = fallback.overview, !ov.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    mergedOverview = ov
                }
                if stillNeedsBackdrop, let bp = fallback.backdropPath {
                    mergedBackdrop = bp
                }
                if stillNeedsLogo, let imgs = fallback.images, !(imgs.logos?.isEmpty ?? true) {
                    mergedImages = imgs
                }
                if stillNeedsTrailer, let vids = fallback.videos, !vids.results.isEmpty {
                    mergedVideos = vids
                }
            }
        }

        return TMDBDetail(
            id: primary.id,
            title: primary.title,
            name: primary.name,
            originalTitle: primary.originalTitle,
            originalName: primary.originalName,
            tagline: primary.tagline,
            overview: mergedOverview,
            posterPath: primary.posterPath,
            backdropPath: mergedBackdrop,
            releaseDate: primary.releaseDate,
            firstAirDate: primary.firstAirDate,
            runtime: primary.runtime,
            episodeRunTime: primary.episodeRunTime,
            voteAverage: primary.voteAverage,
            voteCount: primary.voteCount,
            genres: primary.genres,
            numberOfSeasons: primary.numberOfSeasons,
            numberOfEpisodes: primary.numberOfEpisodes,
            seasons: primary.seasons,
            credits: primary.credits,
            videos: mergedVideos,
            images: mergedImages,
            similar: primary.similar
        )
    }

    func fetchSeasonDetails(tvId: Int, seasonNumber: Int) async throws -> TMDBSeasonDetail {
        let primary: TMDBSeasonDetail = try await performRequest(
            path: "tv/\(tvId)/season/\(seasonNumber)",
            queryItems: [URLQueryItem(name: "language", value: "sk-SK")]
        )

        let missingOverviews = primary.episodes.contains { ($0.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard missingOverviews else { return primary }

        var fallbackEpisodesByNum: [Int: TMDBEpisode] = [:]
        for lang in ["cs-CZ", "en-US"] {
            if let fallback: TMDBSeasonDetail = try? await performRequest(
                path: "tv/\(tvId)/season/\(seasonNumber)",
                queryItems: [URLQueryItem(name: "language", value: lang)]
            ) {
                for ep in fallback.episodes {
                    if fallbackEpisodesByNum[ep.episodeNumber] == nil,
                       let ov = ep.overview,
                       !ov.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        fallbackEpisodesByNum[ep.episodeNumber] = ep
                    }
                }
            }
        }

        let mergedEpisodes = primary.episodes.map { ep -> TMDBEpisode in
            if !(ep.overview ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return ep
            }
            if let fb = fallbackEpisodesByNum[ep.episodeNumber] {
                return TMDBEpisode(
                    id: ep.id,
                    name: ep.name.isEmpty ? fb.name : ep.name,
                    overview: fb.overview,
                    episodeNumber: ep.episodeNumber,
                    seasonNumber: ep.seasonNumber,
                    stillPath: ep.stillPath ?? fb.stillPath,
                    airDate: ep.airDate ?? fb.airDate,
                    runtime: ep.runtime ?? fb.runtime,
                    voteAverage: ep.voteAverage ?? fb.voteAverage
                )
            }
            return ep
        }

        return TMDBSeasonDetail(
            id: primary.id,
            name: primary.name,
            overview: primary.overview,
            seasonNumber: primary.seasonNumber,
            episodes: mergedEpisodes
        )
    }

    func fetchGenres(type: MediaType) async throws -> [TMDBGenre] {
        let response: TMDBGenreListResponse = try await performRequest(
            path: "genre/\(type.tmdbPath)/list",
            queryItems: [URLQueryItem(name: "language", value: "sk-SK")]
        )
        return response.genres
    }

    // MARK: - Helpers

    private func fetchDetailRaw(id: Int, type: MediaType, language: String) async throws -> TMDBDetail {
        try await performRequest(
            path: "\(type.tmdbPath)/\(id)",
            queryItems: [
                URLQueryItem(name: "language", value: language),
                URLQueryItem(name: "append_to_response", value: "credits,videos,images,similar"),
                URLQueryItem(name: "include_image_language", value: APIConfig.tmdbImageIncludeLanguages)
            ]
        )
    }

    private func filterSupportedMedia(_ response: TMDBPagedResponse<TMDBMediaItem>) -> TMDBPagedResponse<TMDBMediaItem> {
        let filtered = response.results.filter { item in
            guard let raw = item.mediaTypeRaw else { return true }
            return raw == "movie" || raw == "tv"
        }
        return TMDBPagedResponse(
            page: response.page,
            results: filtered,
            totalPages: response.totalPages,
            totalResults: response.totalResults
        )
    }
}
