import Foundation
import Observation

@MainActor
@Observable
final class CatalogViewModel {
    let mediaType: MediaType
    private let tmdb: TMDBServiceProtocol

    private(set) var genres: [TMDBGenre] = []
    private(set) var items: [TMDBMediaItem] = []
    var selectedGenreId: Int? = nil
    var selectedSort: DiscoverSortOption = .popularityDesc

    private var currentPage = 1
    private var totalPages = 1
    private(set) var isLoading = false
    private(set) var isLoadingNextPage = false
    private(set) var errorMessage: String?

    init(mediaType: MediaType, tmdb: TMDBServiceProtocol) {
        self.mediaType = mediaType
        self.tmdb = tmdb
    }

    var availableSortOptions: [DiscoverSortOption] {
        DiscoverSortOption.options(for: mediaType)
    }

    func loadInitialIfNeeded() async {
        guard items.isEmpty else { return }
        if genres.isEmpty {
            genres = (try? await tmdb.fetchGenres(type: mediaType)) ?? []
        }
        await reloadGrid()
    }

    func selectGenre(_ genreId: Int?) async {
        guard selectedGenreId != genreId else { return }
        selectedGenreId = genreId
        await reloadGrid()
    }

    func selectSort(_ option: DiscoverSortOption) async {
        guard selectedSort != option else { return }
        selectedSort = option
        await reloadGrid()
    }

    func reloadGrid() async {
        isLoading = true
        errorMessage = nil
        currentPage = 1
        totalPages = 1

        do {
            let response = try await tmdb.discover(
                type: mediaType,
                genreId: selectedGenreId,
                year: nil,
                sortBy: selectedSort.rawValue,
                page: 1
            )
            items = response.results
            totalPages = response.totalPages
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    func loadNextPageIfNeeded(currentItem: TMDBMediaItem) async {
        guard !isLoadingNextPage,
              currentPage < totalPages,
              let index = items.firstIndex(of: currentItem),
              index >= items.count - 12 else { return }

        isLoadingNextPage = true
        defer { isLoadingNextPage = false }

        do {
            let nextPage = currentPage + 1
            let response = try await tmdb.discover(
                type: mediaType,
                genreId: selectedGenreId,
                year: nil,
                sortBy: selectedSort.rawValue,
                page: nextPage
            )
            currentPage = nextPage
            totalPages = response.totalPages
            let existing = Set(items.map(\.id))
            items.append(contentsOf: response.results.filter { !existing.contains($0.id) })
        } catch {
            // Keep existing items intact on pagination error
        }
    }
}
