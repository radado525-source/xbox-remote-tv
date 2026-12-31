import Foundation
import Observation

enum LibraryTab: String, CaseIterable, Identifiable {
    case saved = "Uložené"
    case watching = "Rozpozerané"
    case history = "História"

    var id: String { rawValue }
}

@MainActor
@Observable
final class LibraryViewModel {
    private let persistence: PersistenceStore
    var selectedTab: LibraryTab = .saved

    init(persistence: PersistenceStore) {
        self.persistence = persistence
    }

    var savedItems: [SavedLibraryRecord] {
        persistence.savedItems
    }

    var watchingItems: [WatchProgressRecord] {
        persistence.continueWatchingItems
    }

    var historyItems: [WatchProgressRecord] {
        persistence.historyItems
    }

    func removeSaved(_ record: SavedLibraryRecord) {
        persistence.removeSaved(uniqueKey: record.uniqueKey)
    }

    func refresh() {
        persistence.reloadAll()
    }
}
