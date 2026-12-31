import Foundation
import SwiftData

@Model
final class SavedLibraryItem {
    @Attribute(.unique) var uniqueKey: String
    var tmdbId: Int
    var mediaTypeRaw: String
    var title: String
    var originalTitle: String
    var posterPath: String?
    var backdropPath: String?
    var releaseYear: Int?
    var voteAverage: Double?
    var addedAt: Date

    init(
        tmdbId: Int,
        mediaType: MediaType,
        title: String,
        originalTitle: String,
        posterPath: String?,
        backdropPath: String?,
        releaseYear: Int?,
        voteAverage: Double?,
        addedAt: Date = Date()
    ) {
        self.uniqueKey = "\(mediaType.rawValue)_\(tmdbId)"
        self.tmdbId = tmdbId
        self.mediaTypeRaw = mediaType.rawValue
        self.title = title
        self.originalTitle = originalTitle
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.releaseYear = releaseYear
        self.voteAverage = voteAverage
        self.addedAt = addedAt
    }

    var mediaType: MediaType {
        MediaType(rawValue: mediaTypeRaw) ?? .movie
    }

    func toMediaItem() -> TMDBMediaItem {
        TMDBMediaItem(
            id: tmdbId,
            mediaTypeRaw: mediaTypeRaw,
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

@Model
final class WatchProgressItem {
    @Attribute(.unique) var uniqueKey: String
    var tmdbId: Int
    var mediaTypeRaw: String
    var title: String
    var originalTitle: String
    var subtitle: String?
    var posterPath: String?
    var backdropPath: String?
    var seasonNumber: Int?
    var episodeNumber: Int?
    var positionSeconds: Double
    var durationSeconds: Double
    var lastMirrorTitle: String?
    var updatedAt: Date

    init(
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
        lastMirrorTitle: String?,
        updatedAt: Date = Date()
    ) {
        let epSuffix = (seasonNumber != nil && episodeNumber != nil) ? "_s\(seasonNumber!)e\(episodeNumber!)" : ""
        self.uniqueKey = "\(mediaType.rawValue)_\(tmdbId)\(epSuffix)"
        self.tmdbId = tmdbId
        self.mediaTypeRaw = mediaType.rawValue
        self.title = title
        self.originalTitle = originalTitle
        self.subtitle = subtitle
        self.posterPath = posterPath
        self.backdropPath = backdropPath
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.lastMirrorTitle = lastMirrorTitle
        self.updatedAt = updatedAt
    }

    var mediaType: MediaType {
        MediaType(rawValue: mediaTypeRaw) ?? .movie
    }

    var progressFraction: Double {
        guard durationSeconds > 10 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    var isCompleted: Bool {
        progressFraction >= 0.92
    }

    func toMediaItem() -> TMDBMediaItem {
        TMDBMediaItem(
            id: tmdbId,
            mediaTypeRaw: mediaTypeRaw,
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

@Model
final class SearchHistoryItem {
    @Attribute(.unique) var query: String
    var searchedAt: Date

    init(query: String, searchedAt: Date = Date()) {
        self.query = query
        self.searchedAt = searchedAt
    }
}
