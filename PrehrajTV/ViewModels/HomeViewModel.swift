import Foundation
import Observation

@MainActor
@Observable
final class HomeViewModel {
    private let tmdb: TMDBServiceProtocol
    private let prehrajTo: PrehrajToServiceProtocol
    private let persistence: PersistenceStore

    private(set) var heroItem: TMDBDetail?
    private(set) var trending: [TMDBMediaItem] = []
    private(set) var nowPlayingMovies: [TMDBMediaItem] = []
    private(set) var topRatedMovies: [TMDBMediaItem] = []
    private(set) var popularSeries: [TMDBMediaItem] = []

    private var trendingPage = 1
    private var nowPlayingPage = 1
    private var topRatedPage = 1
    private var popularSeriesPage = 1

    private var isLoadingMoreTrending = false
    private var isLoadingMoreNowPlaying = false
    private var isLoadingMoreTopRated = false
    private var isLoadingMoreSeries = false

    private(set) var isLoading = false
    private(set) var isResolvingQuickPlay = false
    private(set) var errorMessage: String?

    init(tmdb: TMDBServiceProtocol, prehrajTo: PrehrajToServiceProtocol, persistence: PersistenceStore) {
        self.tmdb = tmdb
        self.prehrajTo = prehrajTo
        self.persistence = persistence
    }

    var continueWatching: [WatchProgressRecord] {
        persistence.continueWatchingItems
    }

    func loadInitialIfNeeded() async {
        guard trending.isEmpty else { return }
        await reloadAll()
    }

    func reloadAll() async {
        isLoading = true
        errorMessage = nil
        trendingPage = 1
        nowPlayingPage = 1
        topRatedPage = 1
        popularSeriesPage = 1

        do {
            async let trendTask = tmdb.fetchTrending(mediaType: .all, timeWindow: .week, page: 1)
            async let nowPlayingTask = tmdb.fetchNowPlayingMovies(page: 1)
            async let topRatedTask = tmdb.fetchTopRatedMovies(page: 1)
            async let seriesTask = tmdb.fetchPopularSeries(page: 1)

            let (trendRes, nowRes, topRes, seriesRes) = try await (trendTask, nowPlayingTask, topRatedTask, seriesTask)

            trending = trendRes.results
            nowPlayingMovies = nowRes.results
            topRatedMovies = topRes.results
            popularSeries = seriesRes.results

            if let first = trending.first(where: { $0.backdropPath != nil }) ?? trending.first {
                heroItem = try? await tmdb.fetchDetails(id: first.id, type: first.resolvedMediaType)
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    func loadMoreTrendingIfNeeded(currentItem: TMDBMediaItem) async {
        guard !isLoadingMoreTrending,
              let idx = trending.firstIndex(of: currentItem),
              idx >= trending.count - 5 else { return }
        isLoadingMoreTrending = true
        defer { isLoadingMoreTrending = false }

        if let next = try? await tmdb.fetchTrending(mediaType: .all, timeWindow: .week, page: trendingPage + 1) {
            trendingPage += 1
            let existingIds = Set(trending.map(\.id))
            trending.append(contentsOf: next.results.filter { !existingIds.contains($0.id) })
        }
    }

    func loadMoreNowPlayingIfNeeded(currentItem: TMDBMediaItem) async {
        guard !isLoadingMoreNowPlaying,
              let idx = nowPlayingMovies.firstIndex(of: currentItem),
              idx >= nowPlayingMovies.count - 5 else { return }
        isLoadingMoreNowPlaying = true
        defer { isLoadingMoreNowPlaying = false }

        if let next = try? await tmdb.fetchNowPlayingMovies(page: nowPlayingPage + 1) {
            nowPlayingPage += 1
            let existingIds = Set(nowPlayingMovies.map(\.id))
            nowPlayingMovies.append(contentsOf: next.results.filter { !existingIds.contains($0.id) })
        }
    }

    func loadMoreTopRatedIfNeeded(currentItem: TMDBMediaItem) async {
        guard !isLoadingMoreTopRated,
              let idx = topRatedMovies.firstIndex(of: currentItem),
              idx >= topRatedMovies.count - 5 else { return }
        isLoadingMoreTopRated = true
        defer { isLoadingMoreTopRated = false }

        if let next = try? await tmdb.fetchTopRatedMovies(page: topRatedPage + 1) {
            topRatedPage += 1
            let existingIds = Set(topRatedMovies.map(\.id))
            topRatedMovies.append(contentsOf: next.results.filter { !existingIds.contains($0.id) })
        }
    }

    func loadMoreSeriesIfNeeded(currentItem: TMDBMediaItem) async {
        guard !isLoadingMoreSeries,
              let idx = popularSeries.firstIndex(of: currentItem),
              idx >= popularSeries.count - 5 else { return }
        isLoadingMoreSeries = true
        defer { isLoadingMoreSeries = false }

        if let next = try? await tmdb.fetchPopularSeries(page: popularSeriesPage + 1) {
            popularSeriesPage += 1
            let existingIds = Set(popularSeries.map(\.id))
            popularSeries.append(contentsOf: next.results.filter { !existingIds.contains($0.id) })
        }
    }

    func quickPlayHero() async -> PlayerLaunchContext? {
        guard let hero = heroItem else { return nil }
        isResolvingQuickPlay = true
        defer { isResolvingQuickPlay = false }

        let season = hero.mediaType == .tv ? 1 : nil
        let episode = hero.mediaType == .tv ? 1 : nil

        do {
            let mirrors = try await prehrajTo.searchMirrorsSmart(
                localizedTitle: hero.displayTitle,
                originalTitle: hero.originalDisplayTitle,
                year: hero.releaseYear,
                season: season,
                episode: episode
            )
            guard let best = mirrors.first else {
                errorMessage = "Pre titul \(hero.displayTitle) sa nenašiel žiadny zdroj na Prehraj.to."
                return nil
            }
            let resolved = try await prehrajTo.resolveStreamURL(for: best)
            let resume = persistence.resumePosition(
                tmdbId: hero.id,
                mediaType: hero.mediaType,
                season: season,
                episode: episode
            )
            return PlayerLaunchContext(
                tmdbId: hero.id,
                mediaType: hero.mediaType,
                title: hero.displayTitle,
                subtitle: season != nil ? "S01E01" : nil,
                originalTitle: hero.originalDisplayTitle,
                releaseYear: hero.releaseYear,
                posterPath: hero.posterPath,
                backdropPath: hero.backdropPath,
                seasonNumber: season,
                episodeNumber: episode,
                seasonEpisodes: [],
                mirrors: mirrors,
                initialMirror: best,
                initialResolvedStream: resolved,
                resumePosition: resume
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
