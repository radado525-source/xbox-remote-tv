package sk.prehrajtv.googletv.core.persistence

import android.content.Context
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import sk.prehrajtv.googletv.models.*

class PersistenceStore(context: Context) {
    private val prefs = context.getSharedPreferences("prehrajtv_store_v1", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    fun loadCookies(): Map<String, String> =
        prefs.getString("cookies", null)?.let { runCatching { json.decodeFromString<Map<String, String>>(it) }.getOrNull() } ?: emptyMap()

    fun saveCookies(cookies: Map<String, String>) {
        prefs.edit().putString("cookies", json.encodeToString(cookies)).apply()
    }

    fun loadProfile(): AccountProfile? =
        prefs.getString("profile", null)?.let { runCatching { json.decodeFromString<AccountProfile>(it) }.getOrNull() }

    fun saveProfile(profile: AccountProfile?) {
        if (profile == null) prefs.edit().remove("profile").apply()
        else prefs.edit().putString("profile", json.encodeToString(profile)).apply()
    }

    fun loadSavedItems(): List<SavedLibraryItem> =
        prefs.getString("saved_items", null)?.let { runCatching { json.decodeFromString<List<SavedLibraryItem>>(it) }.getOrNull() } ?: emptyList()

    fun toggleSaved(item: TMDBMediaItem): List<SavedLibraryItem> {
        val type = item.resolvedType
        val key = "${type.tmdbPath}_${item.id}"
        val list = loadSavedItems().toMutableList()
        val idx = list.indexOfFirst { it.uniqueKey == key }
        if (idx >= 0) {
            list.removeAt(idx)
        } else {
            list.add(
                0,
                SavedLibraryItem(
                    uniqueKey = key,
                    tmdbId = item.id,
                    mediaType = type,
                    title = item.displayTitle,
                    originalTitle = item.originalDisplayTitle,
                    posterPath = item.posterPath,
                    backdropPath = item.backdropPath,
                    releaseYear = item.releaseYear,
                    voteAverage = item.voteAverage
                )
            )
        }
        prefs.edit().putString("saved_items", json.encodeToString(list)).apply()
        return list
    }

    fun isSaved(tmdbId: Int, type: MediaType): Boolean {
        val key = "${type.tmdbPath}_$tmdbId"
        return loadSavedItems().any { it.uniqueKey == key }
    }

    fun loadWatchProgress(): List<WatchProgressRecord> =
        prefs.getString("watch_progress", null)?.let { runCatching { json.decodeFromString<List<WatchProgressRecord>>(it) }.getOrNull() } ?: emptyList()

    fun saveWatchProgress(record: WatchProgressRecord): List<WatchProgressRecord> {
        if (record.durationSeconds < 10) return loadWatchProgress()
        val list = loadWatchProgress().filterNot { it.uniqueKey == record.uniqueKey }.toMutableList()
        list.add(0, record)
        val trimmed = list.take(80)
        prefs.edit().putString("watch_progress", json.encodeToString(trimmed)).apply()
        return trimmed
    }

    fun resumePosition(tmdbId: Int, type: MediaType, season: Int?, episode: Int?): Long {
        val suffix = if (season != null && episode != null) "_s${season}e${episode}" else ""
        val key = "${type.tmdbPath}_${tmdbId}$suffix"
        val rec = loadWatchProgress().firstOrNull { it.uniqueKey == key } ?: return 0L
        return if (rec.isCompleted) 0L else rec.positionSeconds
    }

    fun loadSearchHistory(): List<String> =
        prefs.getString("search_history", null)?.let { runCatching { json.decodeFromString<List<String>>(it) }.getOrNull() } ?: emptyList()

    fun recordSearch(query: String): List<String> {
        val q = query.trim()
        if (q.length < 2) return loadSearchHistory()
        val list = loadSearchHistory().filterNot { it.equals(q, ignoreCase = true) }.toMutableList()
        list.add(0, q)
        val trimmed = list.take(15)
        prefs.edit().putString("search_history", json.encodeToString(trimmed)).apply()
        return trimmed
    }

    fun clearSearchHistory(): List<String> {
        prefs.edit().remove("search_history").apply()
        return emptyList()
    }

    fun loadPreferences(): UserPreferences =
        prefs.getString("user_prefs", null)?.let { runCatching { json.decodeFromString<UserPreferences>(it) }.getOrNull() } ?: UserPreferences()

    fun savePreferences(userPrefs: UserPreferences) {
        prefs.edit().putString("user_prefs", json.encodeToString(userPrefs)).apply()
    }
}
