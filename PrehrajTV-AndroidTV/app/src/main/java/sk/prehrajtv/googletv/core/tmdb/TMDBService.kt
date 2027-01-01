package sk.prehrajtv.googletv.core.tmdb

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.models.*
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

class TMDBService {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true; coerceInputValues = true }
    private val responseCache = ConcurrentHashMap<String, Pair<Long, String>>()
    private val client = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .build()

    private suspend fun fetchJson(
        path: String,
        params: Map<String, String> = emptyMap(),
        useApiKeyFallback: Boolean = false,
        retryCount: Int = 0
    ): String = withContext(Dispatchers.IO) {
        val cacheKey = "$path|${params.entries.sortedBy { it.key }.joinToString("&") { "${it.key}=${it.value}" }}"
        responseCache[cacheKey]?.let { (ts, cached) ->
            if (System.currentTimeMillis() - ts < 10 * 60 * 1000L) return@withContext cached
        }

        val urlBuilder = "${APIConfig.TMDB_BASE_URL}/$path".toHttpUrl().newBuilder()
        params.forEach { (k, v) -> urlBuilder.addQueryParameter(k, v) }
        if (useApiKeyFallback) {
            urlBuilder.addQueryParameter("api_key", APIConfig.TMDB_API_KEY)
        }

        val reqBuilder = Request.Builder()
            .url(urlBuilder.build())
            .header("Accept", "application/json")
        if (!useApiKeyFallback) {
            reqBuilder.header("Authorization", "Bearer ${APIConfig.TMDB_READ_ACCESS_TOKEN}")
        }

        client.newCall(reqBuilder.build()).execute().use { res ->
            if (res.code == 401 && !useApiKeyFallback) {
                return@withContext fetchJson(path, params, useApiKeyFallback = true, retryCount = retryCount)
            }
            if (res.code == 429 && retryCount < 2) {
                val waitSec = res.header("Retry-After")?.toLongOrNull()?.coerceIn(1L, 5L) ?: (retryCount + 1L)
                delay(waitSec * 1000L)
                return@withContext fetchJson(path, params, useApiKeyFallback = useApiKeyFallback, retryCount = retryCount + 1)
            }
            if (!res.isSuccessful) {
                throw IllegalStateException("TMDB server vrátil chybu (HTTP ${res.code}).")
            }
            val body = res.body?.string() ?: throw IllegalStateException("Prázdna odpoveď TMDB.")
            responseCache[cacheKey] = System.currentTimeMillis() to body
            body
        }
    }

    private suspend inline fun <reified T> get(
        path: String,
        params: Map<String, String> = emptyMap()
    ): T {
        val body = fetchJson(path, params)
        return json.decodeFromString(body)
    }

    suspend fun fetchTrending(page: Int = 1): TMDBPagedResponse<TMDBMediaItem> {
        val res = get<TMDBPagedResponse<TMDBMediaItem>>(
            "trending/all/week",
            mapOf("language" to "sk-SK", "page" to page.toString())
        )
        return res.copy(results = res.results.filter { it.mediaTypeRaw == null || it.mediaTypeRaw == "movie" || it.mediaTypeRaw == "tv" })
    }

    suspend fun fetchNowPlayingMovies(page: Int = 1): TMDBPagedResponse<TMDBMediaItem> =
        get("movie/now_playing", mapOf("language" to "sk-SK", "page" to page.toString()))

    suspend fun fetchTopRatedMovies(page: Int = 1): TMDBPagedResponse<TMDBMediaItem> =
        get("movie/top_rated", mapOf("language" to "sk-SK", "page" to page.toString()))

    suspend fun fetchPopularSeries(page: Int = 1): TMDBPagedResponse<TMDBMediaItem> =
        get("tv/popular", mapOf("language" to "sk-SK", "page" to page.toString()))

    suspend fun fetchGenres(type: MediaType): List<TMDBGenre> =
        get<TMDBGenreListResponse>("genre/${type.tmdbPath}/list", mapOf("language" to "sk-SK")).genres

    suspend fun discover(
        type: MediaType,
        genreId: Int? = null,
        year: Int? = null,
        sortBy: String = "popularity.desc",
        page: Int = 1
    ): TMDBPagedResponse<TMDBMediaItem> {
        val params = mutableMapOf(
            "language" to "sk-SK",
            "sort_by" to sortBy,
            "include_adult" to "false",
            "page" to page.toString()
        )
        if (sortBy == "vote_average.desc") params["vote_count.gte"] = "200"
        if (genreId != null) params["with_genres"] = genreId.toString()
        if (year != null) {
            params[if (type == MediaType.MOVIE) "primary_release_year" else "first_air_date_year"] = year.toString()
        }
        val res = get<TMDBPagedResponse<TMDBMediaItem>>("discover/${type.tmdbPath}", params)
        return res.copy(results = res.results.map { it.copy(mediaTypeRaw = type.tmdbPath) })
    }

    suspend fun searchMulti(query: String, page: Int = 1): TMDBPagedResponse<TMDBMediaItem> {
        val q = query.trim()
        if (q.isEmpty()) return TMDBPagedResponse()
        val res = get<TMDBPagedResponse<TMDBMediaItem>>(
            "search/multi",
            mapOf("query" to q, "language" to "sk-SK", "include_adult" to "false", "page" to page.toString())
        )
        return res.copy(results = res.results.filter { it.mediaTypeRaw == null || it.mediaTypeRaw == "movie" || it.mediaTypeRaw == "tv" })
    }

    suspend fun fetchDetails(id: Int, type: MediaType): TMDBDetail {
        suspend fun raw(lang: String) = get<TMDBDetail>(
            "${type.tmdbPath}/$id",
            mapOf(
                "language" to lang,
                "append_to_response" to "credits,videos,images,similar",
                "include_image_language" to APIConfig.TMDB_IMAGE_LANGUAGES
            )
        )

        var detail = raw("sk-SK")
        for (lang in listOf("cs-CZ", "en-US")) {
            val needOv = detail.overview.isNullOrBlank()
            val needBp = detail.backdropPath.isNullOrBlank()
            val needLogo = detail.images?.logos.isNullOrEmpty()
            val needVid = detail.videos?.results.isNullOrEmpty()
            if (!needOv && !needBp && !needLogo && !needVid) break

            runCatching { raw(lang) }.getOrNull()?.let { fb ->
                detail = detail.copy(
                    overview = if (needOv && !fb.overview.isNullOrBlank()) fb.overview else detail.overview,
                    backdropPath = if (needBp && !fb.backdropPath.isNullOrBlank()) fb.backdropPath else detail.backdropPath,
                    images = if (needLogo && !fb.images?.logos.isNullOrEmpty()) fb.images else detail.images,
                    videos = if (needVid && !fb.videos?.results.isNullOrEmpty()) fb.videos else detail.videos
                )
            }
        }
        return detail
    }

    suspend fun fetchSeasonDetails(tvId: Int, seasonNumber: Int): TMDBSeasonDetail {
        val primary = get<TMDBSeasonDetail>("tv/$tvId/season/$seasonNumber", mapOf("language" to "sk-SK"))
        if (primary.episodes.none { it.overview.isNullOrBlank() }) return primary

        val fbMap = mutableMapOf<Int, TMDBEpisode>()
        for (lang in listOf("cs-CZ", "en-US")) {
            runCatching {
                get<TMDBSeasonDetail>("tv/$tvId/season/$seasonNumber", mapOf("language" to lang))
            }.getOrNull()?.episodes?.forEach { ep ->
                if (!fbMap.containsKey(ep.episodeNumber) && !ep.overview.isNullOrBlank()) {
                    fbMap[ep.episodeNumber] = ep
                }
            }
        }
        return primary.copy(
            episodes = primary.episodes.map { ep ->
                if (!ep.overview.isNullOrBlank()) ep
                else fbMap[ep.episodeNumber]?.let { fb ->
                    ep.copy(
                        name = ep.name.ifBlank { fb.name },
                        overview = fb.overview,
                        stillPath = ep.stillPath ?: fb.stillPath
                    )
                } ?: ep
            }
        )
    }
}
