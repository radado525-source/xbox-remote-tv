import Foundation
import Observation

enum SearchMode: String, CaseIterable, Identifiable {
    case tmdb = "TMDB Katalóg"
    case prehrajToDirect = "Prehraj.to súbory"

    var id: String { rawValue }
}

@MainActor
@Observable
final class SearchViewModel {
    private let tmdb: TMDBServiceProtocol
    private let prehrajTo: PrehrajToServiceProtocol
    private let persistence: PersistenceStore

    var query: String = "" {
        didSet { scheduleDebouncedSearch() }
    }
    var searchMode: SearchMode = .tmdb {
        didSet {
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                scheduleDebouncedSearch(immediate: true)
            }
        }
    }

    private(set) var tmdbResults: [TMDBMediaItem] = []
    private(set) var directMirrors: [StreamMirror] = []
    private(set) var quickGenres: [TMDBGenre] = []
    private(set) var isSearching = false
    private(set) var resolvingMirrorId: String?
    private(set) var errorMessage: String?

    private var debounceTask: Task<Void, Never>?

    init(tmdb: TMDBServiceProtocol, prehrajTo: PrehrajToServiceProtocol, persistence: PersistenceStore) {
        self.tmdb = tmdb
        self.prehrajTo = prehrajTo
        self.persistence = persistence
    }

    var recentSearches: [String] {
        persistence.searchHistory
    }

    func loadQuickGenresIfNeeded() async {
        guard quickGenres.isEmpty else { return }
        if let genres = try? await tmdb.fetchGenres(type: .movie) {
            quickGenres = Array(genres.prefix(10))
        }
    }

    func applyQuickQuery(_ text: String) {
        query = text
    }

    func clearHistory() {
        persistence.clearSearchHistory()
    }

    func resolveDirectMirror(_ mirror: StreamMirror) async -> PlayerLaunchContext? {
        resolvingMirrorId = mirror.id
        errorMessage = nil
        defer { resolvingMirrorId = nil }

        do {
            let resolved = try await prehrajTo.resolveStreamURL(for: mirror)
            return PlayerLaunchContext(
                tmdbId: abs(mirror.id.hashValue),
                mediaType: .movie,
                title: mirror.title,
                subtitle: "Priame Prehraj.to vyhľadávanie",
                originalTitle: mirror.title,
                releaseYear: nil,
                posterPath: nil,
                backdropPath: nil,
                seasonNumber: nil,
                episodeNumber: nil,
                seasonEpisodes: [],
                mirrors: directMirrors,
                initialMirror: mirror,
                initialResolvedStream: resolved,
                resumePosition: 0
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func scheduleDebouncedSearch(immediate: Bool = false) {
        debounceTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            tmdbResults = []
            directMirrors = []
            errorMessage = nil
            isSearching = false
            return
        }

        debounceTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(420))
            }
            guard !Task.isCancelled else { return }
            await executeSearch(for: trimmed)
        }
    }

    private func executeSearch(for text: String) async {
        isSearching = true
        errorMessage = nil
        persistence.recordSearch(text)

        do {
            switch searchMode {
            case .tmdb:
                let response = try await tmdb.searchMulti(query: text, page: 1)
                tmdbResults = response.results
            case .prehrajToDirect:
                directMirrors = try await prehrajTo.searchMirrors(query: text, year: nil, season: nil, episode: nil)
            }
        } catch {
            errorMessage = error.localizedDescription
        }

        isSearching = false
    }
}
