package sk.prehrajtv.googletv.core.prehrajto

import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.models.AccountProfile
import sk.prehrajtv.googletv.models.ExternalSubtitle
import sk.prehrajtv.googletv.models.StreamMirror
import java.net.URI
import java.text.Normalizer

object PrehrajToParser {

    data class LoginFormDetails(
        val actionPath: String,
        val hiddenFields: Map<String, String>,
        val emailFieldName: String,
        val passwordFieldName: String,
        val rememberFieldName: String,
        val submitFieldName: String,
        val submitFieldValue: String
    )

    data class ExtractedMediaSources(
        val streamUrl: String,
        val subtitles: List<ExternalSubtitle>
    )

    fun parseLoginForm(html: String): LoginFormDetails {
        // Isolate strictly the login form so other forms (registration, forgotten password) never overwrite _do
        val formMatch = Regex("""<form[^>]*id=["'][^"']*loginForm[^"']*["'][^>]*>[\s\S]*?</form>""", RegexOption.IGNORE_CASE)
            .find(html)
            ?: Regex("""<form[^>]*action=["'][^"']*login[^"']*["'][^>]*>[\s\S]*?</form>""", RegexOption.IGNORE_CASE).find(html)

        val scope = formMatch?.value ?: html
        val hidden = mutableMapOf<String, String>()
        Regex("""<input[^>]*type=["']hidden["'][^>]*>""", RegexOption.IGNORE_CASE).findAll(scope).forEach { tag ->
            val name = Regex("""name=["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(tag.value)?.groupValues?.get(1)
            val value = Regex("""value=["']([^"']*)["']""", RegexOption.IGNORE_CASE).find(tag.value)?.groupValues?.get(1)
            if (name != null && value != null) hidden[name] = decodeHtml(value)
        }

        val action = Regex("""<form[^>]*action=["']([^"']+)["']""", RegexOption.IGNORE_CASE)
            .find(scope)?.groupValues?.get(1) ?: "/?frm=loginDialog-login-loginForm"
        val email = Regex("""<input[^>]*type=["']email["'][^>]*name=["']([^"']+)["']""", RegexOption.IGNORE_CASE)
            .find(scope)?.groupValues?.get(1) ?: "email"
        val password = Regex("""<input[^>]*type=["']password["'][^>]*name=["']([^"']+)["']""", RegexOption.IGNORE_CASE)
            .find(scope)?.groupValues?.get(1) ?: "password"
        val remember = Regex("""<input[^>]*type=["']checkbox["'][^>]*name=["']([^"']*remember[^"']*)["']""", RegexOption.IGNORE_CASE)
            .find(scope)?.groupValues?.get(1) ?: "remember_login"
        val submitM = Regex("""<button[^>]*type=["']submit["'][^>]*name=["']([^"']+)["'][^>]*value=["']([^"']*)["']""", RegexOption.IGNORE_CASE)
            .find(scope)

        return LoginFormDetails(
            actionPath = decodeHtml(action),
            hiddenFields = hidden,
            emailFieldName = email,
            passwordFieldName = password,
            rememberFieldName = remember,
            submitFieldName = submitM?.groupValues?.get(1) ?: "login",
            submitFieldValue = decodeHtml(submitM?.groupValues?.get(2) ?: "Přihlásit se")
        )
    }

    fun containsCaptchaOrTwoFactor(html: String): Boolean {
        val l = html.lowercase()
        return l.contains("g-recaptcha") || l.contains("cf-turnstile") || l.contains("h-captcha")
            || l.contains("captcha") || l.contains("two-factor") || l.contains("dvoufázové")
    }

    fun containsInvalidLoginMessage(html: String): Boolean {
        val l = html.lowercase()
        return l.contains("nesprávné heslo") || l.contains("nesprávný e-mail")
            || l.contains("neplatné přihlašovací") || l.contains("špatné heslo")
            || l.contains("invalid credentials") || l.contains("uživatel neexistuje")
    }

    fun isAuthenticatedHtml(html: String): Boolean {
        val l = html.lowercase()
        val hasLoginForm = l.contains("frm-logindialog-login-loginform")
        val hasLogout = l.contains("do=logout") || l.contains("/odhlasit") || l.contains("odhlásit") || l.contains("logout")
        if (hasLogout) return true
        return !hasLoginForm && (l.contains("/profil/nastaveni") || l.contains("premium aktivní") || l.contains("vip účet"))
    }

    fun parseAccountProfile(html: String, fallbackUsername: String?): AccountProfile? {
        if (!isAuthenticatedHtml(html)) return null

        val email = Regex("""[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}""").find(html)?.value
        val name = Regex("""class=["'][^"']*(?:user-name|profile-name|account-email)[^"']*["'][^>]*>([^<]+)<""", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)?.trim()
            ?: email ?: fallbackUsername ?: "Prehraj.to účet"

        val l = html.lowercase()
        val isPremium = l.contains("premium aktiv") || l.contains("vip aktiv") || l.contains("premium účet")
            || l.contains("neomezené stahování") || l.contains("bez omezení")
            || l.contains("premium do") || l.contains("platnost do")

        val expires = Regex("""(?:platnost\s+do|premium\s+do|vyprší|aktivní\s+do)[^0-9]{0,20}(\d{1,2}\.\s*\d{1,2}\.\s*\d{4}(?:\s+\d{1,2}:\d{2})?)""", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)
        val credit = Regex("""(?:kredit|zbývá|data|kvóta)[^0-9]{0,20}(\d+(?:[.,]\d+)?\s*(?:GB|MB|TB|Kč|€|dní|dnů))""", RegexOption.IGNORE_CASE)
            .find(html)?.groupValues?.get(1)

        return AccountProfile(
            username = decodeHtml(name),
            email = email,
            isPremium = isPremium,
            expiresAtText = expires,
            remainingCreditText = credit
        )
    }

    fun parseSearchResults(
        html: String,
        query: String,
        year: Int?,
        season: Int?,
        episode: Int?,
        isPremiumAccount: Boolean
    ): List<StreamMirror> {
        val mirrors = mutableListOf<StreamMirror>()
        val seen = mutableSetOf<String>()

        fun addCandidate(href: String, blockHtml: String, fallbackTitle: String?) {
            val cleanHref = decodeHtml(href).trim()
            if (cleanHref.isBlank() || cleanHref.contains("/hledej/") || cleanHref.startsWith("javascript:")) return
            val pageUrl = runCatching { URI(APIConfig.PREHRAJ_BASE_URL).resolve(cleanHref).toString() }.getOrNull() ?: return
            if (!seen.add(pageUrl)) return

            val rawTitle = Regex("""class=["'][^"']*video__title[^"']*["'][^>]*>([\s\S]*?)</""", RegexOption.IGNORE_CASE)
                .find(blockHtml)?.groupValues?.get(1)
                ?: Regex("""<h[234][^>]*>([\s\S]*?)</h[234]>""", RegexOption.IGNORE_CASE)
                    .find(blockHtml)?.groupValues?.get(1)
                ?: fallbackTitle ?: ""
            val title = stripTags(rawTitle)
            if (title.isBlank()) return

            val thumb = Regex("""(?:data-src|src)=["'](https?://[^"']+\.(?:jpg|jpeg|png|webp)[^"']*)["']""", RegexOption.IGNORE_CASE)
                .find(blockHtml)?.groupValues?.get(1)
            val time = Regex("""class=["'][^"']*video__tag--time[^"']*["'][^>]*>([^<]+)<""", RegexOption.IGNORE_CASE)
                .find(blockHtml)?.groupValues?.get(1)?.trim()
                ?: Regex("""\b(\d{1,2}:\d{2}(?::\d{2})?)\b""").find(blockHtml)?.groupValues?.get(1)
            val sizeText = Regex("""class=["'][^"']*video__tag--size[^"']*["'][^>]*>([^<]+)<""", RegexOption.IGNORE_CASE)
                .find(blockHtml)?.groupValues?.get(1)?.trim()
                ?: Regex("""\b(\d+(?:[.,]\d+)?\s*(?:GB|MB|GiB|MiB))\b""", RegexOption.IGNORE_CASE).find(blockHtml)?.groupValues?.get(1)

            val sizeBytes = parseSizeBytes(sizeText)
            val (resVal, resBadge) = detectResolution("$title $blockHtml")
            val hdr = detectHdr(title)
            val audio = detectAudio(title)
            val langs = detectLanguages(title)
            val score = scoreMirror(title, query, year, season, episode, resVal, langs, sizeBytes)

            mirrors += StreamMirror(
                id = pageUrl,
                title = title,
                pageUrl = pageUrl,
                thumbnailUrl = thumb,
                durationText = time,
                fileSizeText = sizeText,
                fileSizeBytes = sizeBytes,
                resolutionValue = resVal,
                resolutionBadge = resBadge,
                hdrFormats = hdr,
                audioFormat = audio,
                languages = langs,
                isVIPFastStream = isPremiumAccount,
                matchScore = score
            )
        }

        Regex("""<a[^>]*class=["'][^"']*video--link[^"']*["'][^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>""", RegexOption.IGNORE_CASE)
            .findAll(html).forEach { addCandidate(it.groupValues[1], it.groupValues[2], null) }

        if (mirrors.isEmpty()) {
            Regex("""<a[^>]*href=["'](/file/[^"']+|/[^"']+/[a-f0-9]{10,})["'][^>]*title=["']([^"']+)["'][^>]*>""", RegexOption.IGNORE_CASE)
                .findAll(html).forEach { addCandidate(it.groupValues[1], it.groupValues[2], it.groupValues[2]) }
        }

        return mirrors.sortedWith(
            compareByDescending<StreamMirror> { it.matchScore }
                .thenByDescending { it.resolutionValue }
                .thenByDescending { it.fileSizeBytes }
        )
    }

    fun parseDirectStreamSources(html: String, pageUrl: String): ExtractedMediaSources? {
        val candidates = mutableListOf<Pair<String, Int>>()
        fun push(raw: String, bonus: Int) {
            val cleaned = decodeHtml(raw).replace("\\/", "/").trim()
            if (!cleaned.startsWith("http")) return
            candidates += cleaned to (scoreStreamUrl(cleaned) + bonus)
        }

        Regex("""(?:href|data-download-url)=["'](https?://[^"']*(?:download|premium|vip|stahnout)[^"']*)["']""", RegexOption.IGNORE_CASE)
            .findAll(html).forEach { m ->
                if (Regex("""\.(mp4|mkv|m3u8)|download|stream|video""", RegexOption.IGNORE_CASE).containsMatchIn(m.groupValues[1])) {
                    push(m.groupValues[1], 60)
                }
            }
        Regex("""file\s*:\s*["'](https?:\\?/\\?/[^"']+)["']""", RegexOption.IGNORE_CASE)
            .findAll(html).forEach { m ->
                if (!Regex("""\.(vtt|srt|jpg|jpeg|png|webp)(\?|$)""", RegexOption.IGNORE_CASE).containsMatchIn(m.groupValues[1])) {
                    push(m.groupValues[1], 20)
                }
            }
        Regex("""<source[^>]*src=["'](https?://[^"']+)["'][^>]*>""", RegexOption.IGNORE_CASE)
            .findAll(html).forEach { push(it.groupValues[1], 15) }
        Regex("""https?:\\?/\\?/[^"'\s<>]+\.(?:m3u8|mp4|mkv|avi)(?:\?[^"'\s<>]*)?""", RegexOption.IGNORE_CASE)
            .findAll(html).forEach { push(it.value, 0) }

        val best = candidates.maxByOrNull { it.second }?.first ?: return null

        val subs = mutableListOf<ExternalSubtitle>()
        val seenSub = mutableSetOf<String>()
        Regex("""<track[^>]*>""", RegexOption.IGNORE_CASE).findAll(html).forEach { tag ->
            val src = Regex("""src=["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(tag.value)?.groupValues?.get(1) ?: return@forEach
            val url = runCatching { URI(pageUrl).resolve(decodeHtml(src)).toString() }.getOrNull() ?: return@forEach
            if (!seenSub.add(url)) return@forEach
            val label = Regex("""label=["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(tag.value)?.groupValues?.get(1) ?: "Titulky"
            val lang = Regex("""srclang=["']([^"']+)["']""", RegexOption.IGNORE_CASE).find(tag.value)?.groupValues?.get(1) ?: "sk"
            subs += ExternalSubtitle(url, decodeHtml(label), lang, url)
        }
        Regex("""file\s*:\s*["'](https?:\\?/\\?/[^"']+\.(?:vtt|srt)[^"']*)["']""", RegexOption.IGNORE_CASE)
            .findAll(html).forEach { m ->
                val url = m.groupValues[1].replace("\\/", "/")
                if (!seenSub.add(url)) return@forEach
                val l = url.lowercase()
                val lang = when { l.contains("sk") -> "sk"; l.contains("cz") || l.contains("cs") -> "cs"; else -> "en" }
                val label = when (lang) { "sk" -> "Slovenské titulky"; "cs" -> "České titulky"; else -> "Anglické titulky" }
                subs += ExternalSubtitle(url, label, lang, url)
            }

        return ExtractedMediaSources(best, subs)
    }

    private fun detectResolution(text: String): Pair<Int, String> {
        val l = text.lowercase()
        return when {
            l.contains("2160p") || l.contains("4k") || l.contains("uhd") -> 2160 to "4K"
            l.contains("1080p") || l.contains("fullhd") || l.contains("fhd") -> 1080 to "1080p"
            l.contains("720p") || l.contains("hdrip") -> 720 to "720p"
            l.contains("480p") || l.contains("dvdrip") -> 480 to "480p"
            else -> 0 to "SD"
        }
    }

    private fun detectHdr(text: String): List<String> {
        val l = text.lowercase()
        val out = mutableListOf<String>()
        if (l.contains("dolby vision") || l.contains("dovi") || Regex("""\bdv\b""").containsMatchIn(l)) out += "DV"
        if (l.contains("hdr10+")) out += "HDR10+" else if (l.contains("hdr10") || l.contains("hdr")) out += "HDR10"
        return out
    }

    private fun detectAudio(text: String): String? {
        val l = text.lowercase()
        return when {
            l.contains("atmos") -> "Atmos"
            l.contains("truehd") -> "TrueHD"
            l.contains("dts-hd") || l.contains("dtshd") -> "DTS-HD"
            l.contains("dts") -> "DTS"
            l.contains("ddp") || l.contains("dd+") || l.contains("eac3") -> "DD+ 5.1"
            l.contains("ac3") || l.contains("dd5.1") -> "AC3 5.1"
            l.contains("aac") -> "AAC"
            else -> null
        }
    }

    private fun detectLanguages(text: String): List<String> {
        val l = text.lowercase()
        val out = mutableListOf<String>()
        if (l.contains("sk dab") || l.contains("skdub") || Regex("""\bsk\b""").containsMatchIn(l)) out += "SK"
        if (l.contains("cz dab") || l.contains("czdub") || l.contains("dabing") || Regex("""\bcz\b""").containsMatchIn(l)) out += "CZ"
        if (l.contains("sk tit") || l.contains("sktit")) out += "SK tit"
        if (l.contains("cz tit") || l.contains("cztit") || l.contains("titulky")) out += "CZ tit"
        if (Regex("""\ben\b|\beng\b""").containsMatchIn(l)) out += "EN"
        if (l.contains("multi")) out += "MULTI"
        return out
    }

    private fun parseSizeBytes(text: String?): Long {
        if (text == null) return 0L
        val norm = text.replace(',', '.').uppercase()
        val value = Regex("""(\d+(?:\.\d+)?)""").find(norm)?.groupValues?.get(1)?.toDoubleOrNull() ?: return 0L
        return when {
            norm.contains("TB") -> (value * 1_099_511_627_776.0).toLong()
            norm.contains("GB") || norm.contains("GIB") -> (value * 1_073_741_824.0).toLong()
            norm.contains("MB") || norm.contains("MIB") -> (value * 1_048_576.0).toLong()
            else -> value.toLong()
        }
    }

    private fun scoreMirror(
        title: String, query: String, year: Int?, season: Int?, episode: Int?,
        resVal: Int, languages: List<String>, sizeBytes: Long
    ): Double {
        val cand = normalize(title)
        val words = normalize(query).split(" ").filter { it.length >= 2 }
        var score = 0.0
        if (words.isNotEmpty()) {
            score += (words.count { cand.contains(it) }.toDouble() / words.size) * 50.0
        }
        if (year != null && cand.contains(year.toString())) score += 18.0
        if (season != null && episode != null) {
            val s = "%02d".format(season); val e = "%02d".format(episode)
            score += if (cand.contains("s${s}e${e}") || cand.contains("${season}x${e}")) 35.0 else -25.0
        }
        score += when { resVal >= 2160 -> 16.0; resVal >= 1080 -> 12.0; resVal >= 720 -> 7.0; else -> 0.0 }
        if ("SK" in languages) score += 14.0
        if ("CZ" in languages) score += 12.0
        if ("SK tit" in languages || "CZ tit" in languages) score += 5.0
        if (sizeBytes > 1_000_000_000L) score += 4.0
        return score
    }

    private fun scoreStreamUrl(url: String): Int {
        val l = url.lowercase()
        var s = 10
        s += when { l.contains("2160") || l.contains("4k") -> 40; l.contains("1080") -> 30; l.contains("720") -> 20; else -> 0 }
        if (l.contains(".mp4")) s += 15
        if (l.contains(".m3u8")) s += 12
        if (l.contains("premium") || l.contains("vip") || l.contains("download")) s += 25
        return s
    }

    private fun normalize(text: String): String =
        Normalizer.normalize(text, Normalizer.Form.NFD)
            .replace(Regex("""\p{InCombiningDiacriticalMarks}+"""), "")
            .lowercase()
            .replace(Regex("""[^a-z0-9]+"""), " ")
            .trim()

    private fun stripTags(html: String): String =
        decodeHtml(html.replace(Regex("""<[^>]+>"""), " ").replace(Regex("""\s+"""), " ").trim())

    private fun decodeHtml(s: String): String = s
        .replace("&amp;", "&").replace("&quot;", "\"").replace("&#39;", "'")
        .replace("&lt;", "<").replace("&gt;", ">").replace("&nbsp;", " ")
}
