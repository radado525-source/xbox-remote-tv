package sk.prehrajtv.googletv.core.config

object APIConfig {
    const val TMDB_API_KEY = "5d8be7d3ffe574c1161ae1bc5718e7a2"
    const val TMDB_READ_ACCESS_TOKEN =
        "eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiI1ZDhiZTdkM2ZmZTU3NGMxMTYxYWUxYmM1NzE4ZTdhMiIsIm5iZiI6MTc5NjQzNS44NDIsInN1YiI6IjY1NjExNTIzNzU3NGMxMTYxYWUxYmM1NzE4ZTdhMiIsInNjb3BlcyI6WyJhcGlfcmVhZCJdLCJ2ZXJzaW9uIjoxfQ.IX2HCKWZhVas6YTo_idoJJfrUru0899_-cDthlg5Jjs"
    const val TMDB_BASE_URL = "https://api.themoviedb.org/3"
    const val TMDB_IMAGE_BASE = "https://image.tmdb.org/t/p/"
    const val TMDB_IMAGE_LANGUAGES = "sk,cs,en,null"

    const val PREHRAJ_BASE_URL = "https://prehraj.to"
    const val USER_AGENT =
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    fun posterUrl(path: String?, size: String = "w500"): String? =
        path?.takeIf { it.isNotBlank() }?.let { "$TMDB_IMAGE_BASE$size$it" }

    fun backdropUrl(path: String?, size: String = "w1280"): String? =
        path?.takeIf { it.isNotBlank() }?.let { "$TMDB_IMAGE_BASE$size$it" }
}
