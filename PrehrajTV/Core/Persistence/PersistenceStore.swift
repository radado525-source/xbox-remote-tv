import Foundation
import Observation
import SwiftData

struct UserPreferences: Codable, Equatable, Sendable {
    var preferredResolution: PreferredResolution = .autoHighest
    var preferredAudioLanguage: PreferredLanguage = .sk
    var preferredSubtitleLanguage: PreferredLanguage = .sk
    var subtitleStyle: SubtitleStyle = SubtitleStyle()
    var enginePreference: PlaybackEnginePreference = .auto
}

struct WatchProgressRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { uniqueKey }
    let uniqueKey: String
    let tmdbId: Int
    let mediaType: MediaType
    let title: String
    let originalTitle: String
    let subtitle: String?
    let posterPath: String?
    let backdropPath: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let positionSeconds: Double
    let durationSeconds: Double
    let lastMirrorTitle: String?
    let updatedAt: Date

    var progressFraction: Double {
        guard durationSeconds > 10 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    var isCompleted: Bool { progressFraction >= 0.92 }

    var backdropURL: URL? {
        APIConfig.tmdbImageURL(path: backdropPath ?? posterPath, size: .backdropLarge)
    }

    func toMediaItem() -> TMDBMediaItem {
        TMDBMediaItem(
            id: tmdbId,
            mediaTypeRaw: mediaType.rawValue,
            title: mediaType == .movie ? title : nil,
            name: mediaType == .tv ? title : nil,
            originalTitle: mediaType == .movie ? originalTitle : nil,
            originalName: mediaType == .tv ? originalTitle : nil,
            overview: nil,
            posterPath: posterPath,
            backdropPath: backdropPath,
            releaseDate: nil,
            firstAirDate: nil,
            voteAverage: nil,
            voteCount: nil,
            popularity: nil,
            genreIds: nil
        )
    }
}

struct SavedLibraryRecord: Identifiable, Codable, Hashable, Sendable {
    var id: String { uniqueKey }
    let uniqueKey: String
    let tmdbId: Int
    let mediaType: MediaType
    let title: String
    let originalTitle: String
    let posterPath: String?
    let backdropPath: String?
    let releaseYear: Int?
    let voteAverage: Double?
    let addedAt: Date

    func toMediaItem() -> TMDBMediaItem {
        TMDBMediaItem(
            id: tmdbId,
            mediaTypeRaw: mediaType.rawValue,
            title: mediaType == .movie ? title : nil,
            name: mediaType == .tv ? title : nil,
            originalTitle: mediaType == .movie ? originalTitle : nil,
            originalName: mediaType == .tv ? originalTitle : nil,
            overview: nil,
            posterPath: posterPath,
            backdropPath: backdropPath,
            releaseDate: releaseYear.map { "\($0)-01-01" },
            firstAirDate: releaseYear.map { "\($0)-01-01" },
            voteAverage: voteAverage,
            voteCount: nil,
            popularity: nil,
            genreIds: nil
        )
    }
}

@MainActor
@Observable
final class PersistenceStore {
    let modelContainer: ModelContainer?
    private let defaults = UserDefaults.standard

    private let preferencesKey = "prehrajtv.user.preferences.v1"
    private let fallbackLibraryKey = "prehrajtv.fallback.library.v1"
    private let fallbackProgressKey = "prehrajtv.fallback.progress.v1"
    private let fallbackSearchKey = "prehrajtv.fallback.search.v1"

    var preferences: UserPreferences {
        didSet { savePreferences() }
    }

    private(set) var savedItems: [SavedLibraryRecord] = []
    private(set) var watchProgress: [WatchProgressRecord] = []
    private(set) var searchHistory: [String] = []

    init() {
        let schema = Schema([SavedLibraryItem.self, WatchProgressItem.self, SearchHistoryItem.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        self.modelContainer = try? ModelContainer(for: schema, configurations: [config])

        if let data = defaults.data(forKey: preferencesKey),
           let decoded = try? JSONDecoder().decode(UserPreferences.self, from: data) {
            self.preferences = decoded
        } else {
            self.preferences = UserPreferences()
        }

        reloadAll()
    }

    var continueWatchingItems: [WatchProgressRecord] {
        watchProgress.filter { !$0.isCompleted && $0.positionSeconds >= 15 }
    }

    var historyItems: [WatchProgressRecord] {
        watchProgress
    }

    // MARK: - Reload

    func reloadAll() {
        if let context = modelContainer?.mainContext {
            loadFromSwiftData(context: context)
        } else {
            loadFromUserDefaultsFallback()
        }
    }

    private func loadFromSwiftData(context: ModelContext) {
        let savedDescriptor = FetchDescriptor<SavedLibraryItem>(sortBy: [SortDescriptor(\.addedAt, order: .reverse)])
        if let items = try? context.fetch(savedDescriptor) {
            savedItems = items.map {
                SavedLibraryRecord(
                    uniqueKey: $0.uniqueKey,
                    tmdbId: $0.tmdbId,
                    mediaType: $0.mediaType,
                    title: $0.title,
                    originalTitle: $0.originalTitle,
                    posterPath: $0.posterPath,
                    backdropPath: $0.backdropPath,
                    releaseYear: $0.releaseYear,
                    voteAverage: $0.voteAverage,
                    addedAt: $0.addedAt
                )
            }
        }

        let progressDescriptor = FetchDescriptor<WatchProgressItem>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        if let items = try? context.fetch(progressDescriptor) {
            watchProgress = items.map {
                WatchProgressRecord(
                    uniqueKey: $0.uniqueKey,
                    tmdbId: $0.tmdbId,
                    mediaType: $0.mediaType,
                    title: $0.title,
                    originalTitle: $0.originalTitle,
                    subtitle: $0.subtitle,
                    posterPath: $0.posterPath,
                    backdropPath: $0.backdropPath,
                    seasonNumber: $0.seasonNumber,
                    episodeNumber: $0.episodeNumber,
                    positionSeconds: $0.positionSeconds,
                    durationSeconds: $0.durationSeconds,
                    lastMirrorTitle: $0.lastMirrorTitle,
                    updatedAt: $0.updatedAt
                )
            }
        }

        let searchDescriptor = FetchDescriptor<SearchHistoryItem>(sortBy: [SortDescriptor(\.searchedAt, order: .reverse)])
        if let items = try? context.fetch(searchDescriptor) {
            searchHistory = Array(items.prefix(15)).map(\.query)
        }
    }

    private func loadFromUserDefaultsFallback() {
        if let data = defaults.data(forKey: fallbackLibraryKey),
           let decoded = try? JSONDecoder().decode([SavedLibraryRecord].self, from: data) {
            savedItems = decoded
        }
        if let data = defaults.data(forKey: fallbackProgressKey),
           let decoded = try? JSONDecoder().decode([WatchProgressRecord].self, from: data) {
            watchProgress = decoded
        }
        if let queries = defaults.stringArray(forKey: fallbackSearchKey) {
            searchHistory = queries
        }
    }

    // MARK: - Saved Library

    func isSaved(tmdbId: Int, mediaType: MediaType) -> Bool {
        let key = "\(mediaType.rawValue)_\(tmdbId)"
        return savedItems.contains(where: { $0.uniqueKey == key })
    }

    func toggleSaved(item: TMDBMediaItem) {
        let type = item.resolvedMediaType
        let key = "\(type.rawValue)_\(item.id)"

        if isSaved(tmdbId: item.id, mediaType: type) {
            removeSaved(uniqueKey: key)
        } else {
            let record = SavedLibraryRecord(
                uniqueKey: key,
                tmdbId: item.id,
                mediaType: type,
                title: item.displayTitle,
                originalTitle: item.originalDisplayTitle,
                posterPath: item.posterPath,
                backdropPath: item.backdropPath,
                releaseYear: item.releaseYear,
                voteAverage: item.voteAverage,
                addedAt: Date()
            )

            if let context = modelContainer?.mainContext {
                let model = SavedLibraryItem(
                    tmdbId: record.tmdbId,
                    mediaType: record.mediaType,
                    title: record.title,
                    originalTitle: record.originalTitle,
                    posterPath: record.posterPath,
                    backdropPath: record.backdropPath,
                    releaseYear: record.releaseYear,
                    voteAverage: record.voteAverage
                )
                context.insert(model)
                try? context.save()
                reloadAll()
            } else {
                savedItems.insert(record, at: 0)
                persistFallback()
            }
        }
    }

    func removeSaved(uniqueKey: String) {
        if let context = modelContainer?.mainContext {
            let descriptor = FetchDescriptor<SavedLibraryItem>(predicate: #Predicate { $0.uniqueKey == uniqueKey })
            if let matches = try? context.fetch(descriptor) {
                matches.forEach { context.delete($0) }
                try? context.save()
            }
            reloadAll()
        } else {
            savedItems.removeAll(where: { $0.uniqueKey == uniqueKey })
            persistFallback()
        }
    }

    // MARK: - Watch Progress

    func resumePosition(tmdbId: Int, mediaType: MediaType, season: Int?, episode: Int?) -> TimeInterval {
        let epSuffix = (season != nil && episode != nil) ? "_s\(season!)e\(episode!)" : ""
        let key = "\(mediaType.rawValue)_\(tmdbId)\(epSuffix)"
        guard let existing = watchProgress.first(where: { $0.uniqueKey == key }), !existing.isCompleted else {
            return 0
        }
        return existing.positionSeconds
    }

    func saveWatchProgress(
        tmdbId: Int,
        mediaType: MediaType,
        title: String,
        originalTitle: String,
        subtitle: String?,
        posterPath: String?,
        backdropPath: String?,
        seasonNumber: Int?,
        episodeNumber: Int?,
        positionSeconds: Double,
        durationSeconds: Double,
        lastMirrorTitle: String?
    ) {
        guard durationSeconds > 10 else { return }
        let epSuffix = (seasonNumber != nil && episodeNumber != nil) ? "_s\(seasonNumber!)e\(episodeNumber!)" : ""
        let key = "\(mediaType.rawValue)_\(tmdbId)\(epSuffix)"

        if let context = modelContainer?.mainContext {
            let descriptor = FetchDescriptor<WatchProgressItem>(predicate: #Predicate { $0.uniqueKey == key })
            if let existing = try? context.fetch(descriptor).first {
                existing.positionSeconds = positionSeconds
                existing.durationSeconds = durationSeconds
                existing.lastMirrorTitle = lastMirrorTitle
                existing.updatedAt = Date()
            } else {
                let item = WatchProgressItem(
                    tmdbId: tmdbId,
                    mediaType: mediaType,
                    title: title,
                    originalTitle: originalTitle,
                    subtitle: subtitle,
                    posterPath: posterPath,
                    backdropPath: backdropPath,
                    seasonNumber: seasonNumber,
                    episodeNumber: episodeNumber,
                    positionSeconds: positionSeconds,
                    durationSeconds: durationSeconds,
                    lastMirrorTitle: lastMirrorTitle
                )
                context.insert(item)
            }
            try? context.save()
            reloadAll()
        } else {
            let record = WatchProgressRecord(
                uniqueKey: key,
                tmdbId: tmdbId,
                mediaType: mediaType,
                title: title,
                originalTitle: originalTitle,
                subtitle: subtitle,
                posterPath: posterPath,
                backdropPath: backdropPath,
                seasonNumber: seasonNumber,
                episodeNumber: episodeNumber,
                positionSeconds: positionSeconds,
                durationSeconds: durationSeconds,
                lastMirrorTitle: lastMirrorTitle,
                updatedAt: Date()
            )
            watchProgress.removeAll(where: { $0.uniqueKey == key })
            watchProgress.insert(record, at: 0)
            persistFallback()
        }
    }

    // MARK: - Search History

    func recordSearch(_ rawQuery: String) {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }

        if let context = modelContainer?.mainContext {
            let descriptor = FetchDescriptor<SearchHistoryItem>(predicate: #Predicate { $0.query == trimmed })
            if let existing = try? context.fetch(descriptor).first {
                existing.searchedAt = Date()
            } else {
                context.insert(SearchHistoryItem(query: trimmed))
            }
            try? context.save()
            reloadAll()
        } else {
            searchHistory.removeAll(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame })
            searchHistory.insert(trimmed, at: 0)
            searchHistory = Array(searchHistory.prefix(15))
            persistFallback()
        }
    }

    func clearSearchHistory() {
        if let context = modelContainer?.mainContext {
            let descriptor = FetchDescriptor<SearchHistoryItem>()
            if let items = try? context.fetch(descriptor) {
                items.forEach { context.delete($0) }
                try? context.save()
            }
            reloadAll()
        } else {
            searchHistory = []
            persistFallback()
        }
    }

    // MARK: - Preferences & Cache

    private func savePreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            defaults.set(data, forKey: preferencesKey)
        }
    }

    private func persistFallback() {
        if let lib = try? JSONEncoder().encode(savedItems) {
            defaults.set(lib, forKey: fallbackLibraryKey)
        }
        if let prog = try? JSONEncoder().encode(watchProgress) {
            defaults.set(prog, forKey: fallbackProgressKey)
        }
        defaults.set(searchHistory, forKey: fallbackSearchKey)
    }

    func clearCaches() {
        URLCache.shared.removeAllCachedResponses()
        ImageCacheManager.shared.clearAll()
    }
}
