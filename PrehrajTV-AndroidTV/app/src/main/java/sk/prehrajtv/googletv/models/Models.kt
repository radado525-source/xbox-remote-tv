package sk.prehrajtv.googletv.models

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class MediaType(val tmdbPath: String, val slovakLabel: String) {
    MOVIE("movie", "Film"),
    TV("tv", "Seriál");

    companion object {
        fun fromRaw(raw: String?, hasNameOnly: Boolean = false): MediaType = when (raw) {
            "tv" -> TV
            "movie" -> MOVIE
            else -> if (hasNameOnly) TV else MOVIE
        }
    }
}

@Serializable
data class TMDBPagedResponse<T>(
    val page: Int = 1,
    val results: List<T> = emptyList(),
    @SerialName("total_pages") val totalPages: Int = 1,
    @SerialName("total_results") val totalResults: Int = 0
)

@Serializable
data class TMDBGenre(
    val id: Int,
    val name: String
)

@Serializable
data class TMDBGenreListResponse(
    val genres: List<TMDBGenre> = emptyList()
)

@Serializable
data class TMDBMediaItem(
    val id: Int,
    @SerialName("media_type") val mediaTypeRaw: String? = null,
    val title: String? = null,
    val name: String? = null,
    @SerialName("original_title") val originalTitle: String? = null,
    @SerialName("original_name") val originalName: String? = null,
    val overview: String? = null,
    @SerialName("poster_path") val posterPath: String? = null,
    @SerialName("backdrop_path") val backdropPath: String? = null,
    @SerialName("release_date") val releaseDate: String? = null,
    @SerialName("first_air_date") val firstAirDate: String? = null,
    @SerialName("vote_average") val voteAverage: Double? = null
) {
    val resolvedType: MediaType
        get() = MediaType.fromRaw(mediaTypeRaw, hasNameOnly = name != null && title == null)

    val displayTitle: String
        get() = (title ?: name ?: originalTitle ?: originalName ?: "Bez názvu").trim()

    val originalDisplayTitle: String
        get() = (originalTitle ?: originalName ?: displayTitle).trim()

    val releaseYear: Int?
        get() = (releaseDate ?: firstAirDate)?.take(4)?.toIntOrNull()

    val formattedRating: String
        get() = voteAverage?.takeIf { it > 0 }?.let { String.format("%.1f", it) } ?: "—"
}

@Serializable
data class TMDBCastMember(
    val id: Int,
    val name: String,
    val character: String? = null,
    @SerialName("profile_path") val profilePath: String? = null
)

@Serializable
data class TMDBCredits(
    val cast: List<TMDBCastMember> = emptyList()
)

@Serializable
data class TMDBVideo(
    val id: String = "",
    val key: String = "",
    val name: String = "",
    val site: String = "",
    val type: String = ""
)

@Serializable
data class TMDBVideosResponse(
    val results: List<TMDBVideo> = emptyList()
)

@Serializable
data class TMDBImageAsset(
    @SerialName("file_path") val filePath: String,
    @SerialName("iso_639_1") val iso6391: String? = null,
    @SerialName("vote_average") val voteAverage: Double? = null
)

@Serializable
data class TMDBImagesResponse(
    val logos: List<TMDBImageAsset> = emptyList(),
    val backdrops: List<TMDBImageAsset> = emptyList()
)

@Serializable
data class TMDBSeasonSummary(
    val id: Int,
    val name: String = "",
    @SerialName("season_number") val seasonNumber: Int = 1,
    @SerialName("episode_count") val episodeCount: Int? = null
)

@Serializable
data class TMDBEpisode(
    val id: Int,
    val name: String = "",
    val overview: String? = null,
    @SerialName("episode_number") val episodeNumber: Int = 1,
    @SerialName("season_number") val seasonNumber: Int = 1,
    @SerialName("still_path") val stillPath: String? = null
) {
    val code: String
        get() = "S%02dE%02d".format(seasonNumber, episodeNumber)
}

@Serializable
data class TMDBSeasonDetail(
    val id: Int = 0,
    val name: String = "",
    @SerialName("season_number") val seasonNumber: Int = 1,
    val episodes: List<TMDBEpisode> = emptyList()
)

@Serializable
data class TMDBDetail(
    val id: Int,
    val title: String? = null,
    val name: String? = null,
    @SerialName("original_title") val originalTitle: String? = null,
    @SerialName("original_name") val originalName: String? = null,
    val overview: String? = null,
    @SerialName("poster_path") val posterPath: String? = null,
    @SerialName("backdrop_path") val backdropPath: String? = null,
    @SerialName("release_date") val releaseDate: String? = null,
    @SerialName("first_air_date") val firstAirDate: String? = null,
    val runtime: Int? = null,
    @SerialName("episode_run_time") val episodeRunTime: List<Int> = emptyList(),
    @SerialName("vote_average") val voteAverage: Double? = null,
    val genres: List<TMDBGenre> = emptyList(),
    val seasons: List<TMDBSeasonSummary> = emptyList(),
    val credits: TMDBCredits? = null,
    val videos: TMDBVideosResponse? = null,
    val images: TMDBImagesResponse? = null,
    val similar: TMDBPagedResponse<TMDBMediaItem>? = null
) {
    val mediaType: MediaType
        get() = if ((seasons.isNotEmpty() || name != null) && title == null) MediaType.TV else MediaType.MOVIE

    val displayTitle: String
        get() = (title ?: name ?: originalTitle ?: originalName ?: "Bez názvu").trim()

    val originalDisplayTitle: String
        get() = (originalTitle ?: originalName ?: displayTitle).trim()

    val releaseYear: Int?
        get() = (releaseDate ?: firstAirDate)?.take(4)?.toIntOrNull()

    val formattedRuntime: String?
        get() {
            val mins = runtime?.takeIf { it > 0 } ?: episodeRunTime.firstOrNull() ?: return null
            val h = mins / 60
            val m = mins % 60
            return if (h > 0) "${h} h ${m} min" else "$m min"
        }

    val formattedRating: String
        get() = voteAverage?.takeIf { it > 0 }?.let { String.format("%.1f", it) } ?: "—"

    val regularSeasons: List<TMDBSeasonSummary>
        get() = seasons.filter { it.seasonNumber > 0 }.sortedBy { it.seasonNumber }

    val preferredLogoPath: String?
        get() = images?.logos
            ?.sortedWith(compareBy<TMDBImageAsset> {
                when (it.iso6391) {
                    "sk" -> 0; "cs" -> 1; "en" -> 2; null -> 3; else -> 4
                }
            }.thenByDescending { it.voteAverage ?: 0.0 })
            ?.firstOrNull()?.filePath

    fun toMediaItem(explicitType: MediaType = mediaType): TMDBMediaItem = TMDBMediaItem(
        id = id,
        mediaTypeRaw = explicitType.tmdbPath,
        title = if (explicitType == MediaType.MOVIE) displayTitle else null,
        name = if (explicitType == MediaType.TV) displayTitle else null,
        originalTitle = if (explicitType == MediaType.MOVIE) originalDisplayTitle else null,
        originalName = if (explicitType == MediaType.TV) originalDisplayTitle else null,
        overview = overview,
        posterPath = posterPath,
        backdropPath = backdropPath,
        releaseDate = releaseDate,
        firstAirDate = firstAirDate,
        voteAverage = voteAverage
    )
}

// ==================== Prehraj.to Models ====================

@Serializable
data class AccountProfile(
    val username: String,
    val email: String? = null,
    val isPremium: Boolean = false,
    val expiresAtText: String? = null,
    val remainingCreditText: String? = null
) {
    val tierLabel: String
        get() = if (isPremium) "PREMIUM / VIP" else "Štandardný účet"
}

@Serializable
data class StreamMirror(
    val id: String,
    val title: String,
    val pageUrl: String,
    val thumbnailUrl: String? = null,
    val durationText: String? = null,
    val fileSizeText: String? = null,
    val fileSizeBytes: Long = 0L,
    val resolutionValue: Int = 0,
    val resolutionBadge: String = "SD",
    val hdrFormats: List<String> = emptyList(),
    val audioFormat: String? = null,
    val languages: List<String> = emptyList(),
    val isVIPFastStream: Boolean = false,
    val matchScore: Double = 0.0
)

@Serializable
data class ExternalSubtitle(
    val id: String,
    val label: String,
    val languageCode: String,
    val url: String
)

data class ResolvedStream(
    val mirror: StreamMirror,
    val streamUrl: String,
    val httpHeaders: Map<String, String>,
    val externalSubtitles: List<ExternalSubtitle>,
    val isVIPResolved: Boolean
)

// ==================== Persistence & Player Models ====================

@Serializable
data class SavedLibraryItem(
    val uniqueKey: String,
    val tmdbId: Int,
    val mediaType: MediaType,
    val title: String,
    val originalTitle: String,
    val posterPath: String? = null,
    val backdropPath: String? = null,
    val releaseYear: Int? = null,
    val voteAverage: Double? = null
) {
    fun toMediaItem() = TMDBMediaItem(
        id = tmdbId,
        mediaTypeRaw = mediaType.tmdbPath,
        title = if (mediaType == MediaType.MOVIE) title else null,
        name = if (mediaType == MediaType.TV) title else null,
        originalTitle = if (mediaType == MediaType.MOVIE) originalTitle else null,
        originalName = if (mediaType == MediaType.TV) originalTitle else null,
        posterPath = posterPath,
        backdropPath = backdropPath,
        releaseDate = releaseYear?.let { "$it-01-01" },
        firstAirDate = releaseYear?.let { "$it-01-01" },
        voteAverage = voteAverage
    )
}

@Serializable
data class WatchProgressRecord(
    val uniqueKey: String,
    val tmdbId: Int,
    val mediaType: MediaType,
    val title: String,
    val originalTitle: String,
    val subtitle: String? = null,
    val posterPath: String? = null,
    val backdropPath: String? = null,
    val seasonNumber: Int? = null,
    val episodeNumber: Int? = null,
    val positionSeconds: Long = 0L,
    val durationSeconds: Long = 0L
) {
    val progressFraction: Float
        get() = if (durationSeconds > 10) (positionSeconds.toFloat() / durationSeconds.toFloat()).coerceIn(0f, 1f) else 0f

    val isCompleted: Boolean
        get() = progressFraction >= 0.92f

    fun toMediaItem() = TMDBMediaItem(
        id = tmdbId,
        mediaTypeRaw = mediaType.tmdbPath,
        title = if (mediaType == MediaType.MOVIE) title else null,
        name = if (mediaType == MediaType.TV) title else null,
        originalTitle = if (mediaType == MediaType.MOVIE) originalTitle else null,
        originalName = if (mediaType == MediaType.TV) originalTitle else null,
        posterPath = posterPath,
        backdropPath = backdropPath
    )
}

@Serializable
data class UserPreferences(
    val preferredResolution: String = "auto",
    val preferredAudioLanguage: String = "sk",
    val preferredSubtitleLanguage: String = "sk",
    val subtitleFontSizeSp: Int = 26,
    val subtitleColor: String = "white"
)

data class PlayerLaunchContext(
    val tmdbId: Int,
    val mediaType: MediaType,
    val title: String,
    val subtitle: String?,
    val originalTitle: String,
    val releaseYear: Int?,
    val posterPath: String?,
    val backdropPath: String?,
    val seasonNumber: Int?,
    val episodeNumber: Int?,
    val seasonEpisodes: List<TMDBEpisode>,
    val mirrors: List<StreamMirror>,
    val initialMirror: StreamMirror,
    val initialResolvedStream: ResolvedStream,
    val resumePositionSeconds: Long
)
