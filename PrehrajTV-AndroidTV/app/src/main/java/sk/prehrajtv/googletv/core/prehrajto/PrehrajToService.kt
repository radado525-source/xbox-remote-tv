package sk.prehrajtv.googletv.core.prehrajto

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request
import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.models.AccountProfile
import sk.prehrajtv.googletv.models.ResolvedStream
import sk.prehrajtv.googletv.models.StreamMirror
import java.net.URI
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

class PrehrajToService(private val persistence: PersistenceStore) {
    private val cookies = ConcurrentHashMap<String, String>()
    private val searchCache = ConcurrentHashMap<String, Pair<Long, List<StreamMirror>>>()
    private val resolveCache = ConcurrentHashMap<String, Pair<Long, ResolvedStream>>()
    @Volatile private var lastRequestAtMs: Long = 0L
    @Volatile var cachedProfile: AccountProfile? = null
        private set

    // Follow redirects manually so every Set-Cookie on 302 login hops is captured & forwarded
    private val client = OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .build()

    init {
        cookies.putAll(persistence.loadCookies())
        cachedProfile = persistence.loadProfile()
    }

    private fun cookieHeader(): String =
        cookies.entries.joinToString("; ") { "${it.key}=${it.value}" }

    private fun captureSetCookies(headers: List<String>) {
        for (raw in headers) {
            val first = raw.substringBefore(';')
            val idx = first.indexOf('=')
            if (idx > 0) {
                val k = first.substring(0, idx).trim()
                val v = first.substring(idx + 1).trim()
                if (k.isNotEmpty() && v.isNotEmpty() && !v.equals("deleted", ignoreCase = true)) {
                    cookies[k] = v
                }
            }
        }
    }

    private suspend fun executeWithRedirects(
        url: String,
        method: String = "GET",
        formBody: FormBody? = null,
        extraHeaders: Map<String, String> = emptyMap(),
        depth: Int = 0,
        retryCount: Int = 0
    ): String = withContext(Dispatchers.IO) {
        if (depth > 6) throw IllegalStateException("Príliš veľa presmerovaní")

        // Gentle pacing (min 450ms between Prehraj.to requests) to prevent HTTP 429 rate limits
        val elapsed = System.currentTimeMillis() - lastRequestAtMs
        if (elapsed in 0..449 && depth == 0) {
            delay(450L - elapsed)
        }
        lastRequestAtMs = System.currentTimeMillis()

        val builder = Request.Builder()
            .url(url)
            .header("User-Agent", APIConfig.USER_AGENT)
            .header("Accept", "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8")
            .header("Accept-Language", "sk-SK,sk;q=0.9,cs;q=0.8,en;q=0.7")

        val cookieStr = cookieHeader()
        if (cookieStr.isNotEmpty()) builder.header("Cookie", cookieStr)
        extraHeaders.forEach { (k, v) -> builder.header(k, v) }

        if (method == "POST" && formBody != null) builder.post(formBody) else builder.get()

        client.newCall(builder.build()).execute().use { res ->
            captureSetCookies(res.headers("Set-Cookie"))
            if (res.code == 429) {
                if (retryCount < 2) {
                    val retryAfterSec = res.header("Retry-After")?.toLongOrNull()?.coerceIn(1L, 6L)
                    val waitMs = (retryAfterSec?.times(1000L)) ?: (1600L * (retryCount + 1))
                    delay(waitMs)
                    return@withContext executeWithRedirects(url, method, formBody, extraHeaders, depth, retryCount + 1)
                }
                throw IllegalStateException("Prehraj.to dočasne obmedzil požiadavky (HTTP 429). Počkajte pár sekúnd a skúste znova.")
            }
            if (res.code in listOf(301, 302, 303, 307, 308)) {
                val loc = res.header("Location")
                if (!loc.isNullOrBlank()) {
                    val nextUrl = URI(url).resolve(loc).toString()
                    return@withContext executeWithRedirects(nextUrl, method = "GET", depth = depth + 1, retryCount = retryCount)
                }
            }
            if (res.code == 401 || res.code == 403) throw IllegalStateException("Vypršala platnosť relácie")
            if (res.code == 404 || res.code == 410) throw IllegalStateException("Zdroj nedostupný")
            if (!res.isSuccessful) throw IllegalStateException("Chyba siete (HTTP ${res.code})")
            res.body?.string() ?: ""
        }
    }

    suspend fun login(username: String, password: String): AccountProfile {
        val cleanUser = username.trim()
        if (cleanUser.isEmpty() || password.isEmpty()) throw IllegalStateException("Neplatné prihlásenie")

        val homeHtml = executeWithRedirects(APIConfig.PREHRAJ_BASE_URL)
        if (PrehrajToParser.containsCaptchaOrTwoFactor(homeHtml)) {
            throw IllegalStateException("Vyžaduje sa overenie (CAPTCHA / 2FA). Použite 'Zadať session cookie' v Nastaveniach.")
        }

        val form = PrehrajToParser.parseLoginForm(homeHtml)
        val postUrl = URI(APIConfig.PREHRAJ_BASE_URL).resolve(form.actionPath).toString()
        val bodyBuilder = FormBody.Builder()
        form.hiddenFields.forEach { (k, v) -> bodyBuilder.add(k, v) }
        bodyBuilder.add(form.emailFieldName, cleanUser)
        bodyBuilder.add(form.passwordFieldName, password)
        bodyBuilder.add(form.rememberFieldName, "on")
        bodyBuilder.add(form.submitFieldName, form.submitFieldValue)

        val responseHtml = executeWithRedirects(
            url = postUrl,
            method = "POST",
            formBody = bodyBuilder.build(),
            extraHeaders = mapOf(
                "Origin" to APIConfig.PREHRAJ_BASE_URL,
                "Referer" to "${APIConfig.PREHRAJ_BASE_URL}/"
            )
        )

        if (PrehrajToParser.containsCaptchaOrTwoFactor(responseHtml)) {
            throw IllegalStateException("Vyžaduje sa overenie (CAPTCHA / 2FA). Použite 'Zadať session cookie' v Nastaveniach.")
        }
        if (PrehrajToParser.containsInvalidLoginMessage(responseHtml)) {
            throw IllegalStateException("Neplatné prihlásenie")
        }

        val direct = PrehrajToParser.parseAccountProfile(responseHtml, cleanUser)
        val profile = if (direct != null) {
            runCatching {
                val pHtml = executeWithRedirects("${APIConfig.PREHRAJ_BASE_URL}/profil")
                PrehrajToParser.parseAccountProfile(pHtml, cleanUser)
            }.getOrNull() ?: direct
        } else {
            fetchAccountStatus(cleanUser)
        }

        cachedProfile = profile
        persistence.saveCookies(cookies)
        persistence.saveProfile(profile)
        return profile
    }

    suspend fun importSessionCookies(rawCookieHeader: String): AccountProfile {
        var added = 0
        rawCookieHeader.split(';').forEach { pair ->
            val idx = pair.indexOf('=')
            if (idx > 0) {
                val k = pair.substring(0, idx).trim()
                val v = pair.substring(idx + 1).trim()
                if (k.isNotEmpty() && v.isNotEmpty()) {
                    cookies[k] = v
                    added++
                }
            }
        }
        if (added == 0) throw IllegalStateException("Neplatný formát session cookie.")
        val profile = fetchAccountStatus()
        persistence.saveCookies(cookies)
        persistence.saveProfile(profile)
        return profile
    }

    suspend fun fetchAccountStatus(fallbackUsername: String? = null): AccountProfile {
        for (path in listOf("/profil", "/profil/nastaveni", "/")) {
            val profile = runCatching {
                val html = executeWithRedirects("${APIConfig.PREHRAJ_BASE_URL}$path")
                PrehrajToParser.parseAccountProfile(html, fallbackUsername ?: cachedProfile?.username)
            }.getOrNull()
            if (profile != null) {
                cachedProfile = profile
                persistence.saveCookies(cookies)
                persistence.saveProfile(profile)
                return profile
            }
        }
        cachedProfile = null
        persistence.saveProfile(null)
        throw IllegalStateException("Vypršala platnosť relácie")
    }

    suspend fun logout() {
        runCatching { executeWithRedirects("${APIConfig.PREHRAJ_BASE_URL}/?do=logout") }
        cookies.clear()
        cachedProfile = null
        persistence.saveCookies(emptyMap())
        persistence.saveProfile(null)
    }

    suspend fun searchMirrors(
        query: String,
        year: Int? = null,
        season: Int? = null,
        episode: Int? = null
    ): List<StreamMirror> {
        var fullQuery = query.trim()
        if (fullQuery.isEmpty()) return emptyList()
        if (season != null && episode != null) {
            fullQuery += " S%02dE%02d".format(season, episode)
        } else if (year != null) {
            fullQuery += " $year"
        }
        val encoded = URLEncoder.encode(fullQuery, "UTF-8").replace("+", "%20")
        val html = executeWithRedirects("${APIConfig.PREHRAJ_BASE_URL}/hledej/$encoded")
        return PrehrajToParser.parseSearchResults(
            html = html,
            query = query,
            year = year,
            season = season,
            episode = episode,
            isPremiumAccount = cachedProfile?.isPremium == true
        )
    }

    suspend fun searchMirrorsSmart(
        localizedTitle: String,
        originalTitle: String,
        year: Int?,
        season: Int?,
        episode: Int?
    ): List<StreamMirror> {
        val cacheKey = "${localizedTitle.lowercase()}|${originalTitle.lowercase()}|$year|$season|$episode"
        searchCache[cacheKey]?.let { (ts, cached) ->
            if (System.currentTimeMillis() - ts < 10 * 60 * 1000L && cached.isNotEmpty()) {
                return cached
            }
        }

        val queries = mutableListOf<Pair<String, Int?>>()
        val orig = originalTitle.trim()
        val loc = localizedTitle.trim()
        if (orig.isNotEmpty()) queries += orig to (if (season == null) year else null)
        if (loc.isNotEmpty() && !loc.equals(orig, ignoreCase = true)) queries += loc to (if (season == null) year else null)
        if (season == null && orig.isNotEmpty()) queries += orig to null

        val merged = linkedMapOf<String, StreamMirror>()
        for ((index, pair) in queries.withIndex()) {
            val (q, yr) = pair
            // Stop early if the primary query already returned enough mirrors (prevents 429)
            if (index > 0 && merged.size >= 3) break
            if (index > 0) delay(650L)

            val batch = try {
                searchMirrors(q, yr, season, episode)
            } catch (e: Exception) {
                if (merged.isNotEmpty()) break else throw e
            }
            for (m in batch) {
                val existing = merged[m.id]
                if (existing == null || m.matchScore > existing.matchScore) merged[m.id] = m
            }
            if (merged.size >= 8) break
        }
        val sorted = merged.values.sortedWith(
            compareByDescending<StreamMirror> { it.matchScore }
                .thenByDescending { it.resolutionValue }
                .thenByDescending { it.fileSizeBytes }
        )
        if (sorted.isNotEmpty()) {
            searchCache[cacheKey] = System.currentTimeMillis() to sorted
        }
        return sorted
    }

    suspend fun resolveStreamUrl(mirror: StreamMirror): ResolvedStream {
        resolveCache[mirror.id]?.let { (ts, cached) ->
            if (System.currentTimeMillis() - ts < 4 * 60 * 1000L) {
                return cached
            }
        }

        val html = executeWithRedirects(mirror.pageUrl)
        val lower = html.lowercase()
        if (lower.contains("premium účet vypršel") || lower.contains("vypršelo premium")) {
            throw IllegalStateException("Premium účet vypršal")
        }
        val extracted = PrehrajToParser.parseDirectStreamSources(html, mirror.pageUrl)
            ?: throw IllegalStateException("Zdroj nedostupný")

        val headers = mutableMapOf(
            "User-Agent" to APIConfig.USER_AGENT,
            "Referer" to mirror.pageUrl,
            "Origin" to APIConfig.PREHRAJ_BASE_URL
        )
        val cookieStr = cookieHeader()
        if (cookieStr.isNotEmpty()) headers["Cookie"] = cookieStr

        val resolved = ResolvedStream(
            mirror = mirror,
            streamUrl = extracted.streamUrl,
            httpHeaders = headers,
            externalSubtitles = extracted.subtitles,
            isVIPResolved = cachedProfile?.isPremium == true || mirror.isVIPFastStream
        )
        resolveCache[mirror.id] = System.currentTimeMillis() to resolved
        return resolved
    }
}
