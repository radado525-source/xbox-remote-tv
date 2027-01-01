package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.tmdb.TMDBService
import sk.prehrajtv.googletv.models.MediaType
import sk.prehrajtv.googletv.models.TMDBGenre
import sk.prehrajtv.googletv.models.TMDBMediaItem
import sk.prehrajtv.googletv.ui.components.*
import java.util.Calendar

@Stable
class CatalogStateHolder(val mediaType: MediaType) {
    var genres by mutableStateOf<List<TMDBGenre>>(emptyList())
    var items by mutableStateOf<List<TMDBMediaItem>>(emptyList())
    var selectedGenreId by mutableStateOf<Int?>(null)
    var selectedYear by mutableStateOf<Int?>(null)
    var selectedSort by mutableStateOf("popularity.desc")
    var currentPage by mutableIntStateOf(1)
    var totalPages by mutableIntStateOf(1)
    var totalResults by mutableIntStateOf(0)
    var isLoading by mutableStateOf(false)
    var isLoadingMore by mutableStateOf(false)
    var lastSelectedItemId by mutableStateOf<Int?>(null)
    val gridState = LazyGridState()

    var lastLoadedKey by mutableStateOf<String?>(null)
    fun filterKey(): String = "$selectedGenreId|$selectedYear|$selectedSort"
}

@Composable
fun CatalogScreen(
    state: CatalogStateHolder,
    tmdb: TMDBService,
    onAmbientChange: (Color) -> Unit,
    onSelectItem: (TMDBMediaItem) -> Unit
) {
    val scope = rememberCoroutineScope()
    val mediaType = state.mediaType
    var showYearStrip by remember(mediaType) { mutableStateOf(false) }

    val restoreFocusRequester = remember { FocusRequester() }
    val currentYear = remember { Calendar.getInstance().get(Calendar.YEAR) }
    val years = remember { (currentYear downTo 1970).toList() }

    val sortOptions = remember(mediaType) {
        if (mediaType == MediaType.MOVIE) listOf(
            "popularity.desc" to "Najpopulárnejšie",
            "vote_average.desc" to "Najlepšie hodnotené",
            "primary_release_date.desc" to "Najnovšie"
        ) else listOf(
            "popularity.desc" to "Najpopulárnejšie",
            "vote_average.desc" to "Najlepšie hodnotené",
            "first_air_date.desc" to "Najnovšie"
        )
    }

    fun reload(force: Boolean = false) {
        val key = state.filterKey()
        if (!force && state.items.isNotEmpty() && state.lastLoadedKey == key) return
        scope.launch {
            state.isLoading = true
            state.currentPage = 1
            state.lastSelectedItemId = null
            runCatching {
                if (state.genres.isEmpty()) state.genres = tmdb.fetchGenres(mediaType)
                val res = tmdb.discover(mediaType, state.selectedGenreId, state.selectedYear, state.selectedSort, 1)
                state.items = res.results
                state.totalPages = res.totalPages
                state.totalResults = res.totalResults
                state.lastLoadedKey = key
                state.gridState.scrollToItem(0)
            }
            state.isLoading = false
        }
    }

    fun loadMoreIfNeeded() {
        if (state.isLoadingMore || state.currentPage >= state.totalPages) return
        scope.launch {
            state.isLoadingMore = true
            runCatching {
                val next = tmdb.discover(mediaType, state.selectedGenreId, state.selectedYear, state.selectedSort, state.currentPage + 1)
                state.currentPage += 1
                state.totalPages = next.totalPages
                val existing = state.items.map { it.id }.toSet()
                state.items = state.items + next.results.filter { it.id !in existing }
            }
            state.isLoadingMore = false
        }
    }

    LaunchedEffect(mediaType, state.selectedGenreId, state.selectedYear, state.selectedSort) {
        reload(force = false)
    }

    // Restore focus right onto the exact movie card when returning from DetailScreen!
    LaunchedEffect(Unit) {
        if (state.lastSelectedItemId != null) {
            delay(80)
            runCatching { restoreFocusRequester.requestFocus() }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(top = 6.dp)
    ) {
        // Clean structured top bar: Title + count on left, Year + Sort + Reset on right
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 42.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = if (mediaType == MediaType.MOVIE) "Filmy" else "Seriály",
                    color = Color.White,
                    fontSize = 28.sp,
                    fontWeight = FontWeight.ExtraBold
                )
                if (state.totalResults > 0) {
                    Text(
                        text = "${state.totalResults} titulov",
                        color = TVTheme.TextMuted,
                        fontSize = 14.sp,
                        modifier = Modifier.padding(bottom = 4.dp)
                    )
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                TVFilterPill(
                    text = if (state.selectedYear != null) "Rok: ${state.selectedYear} ▾" else "Rok: Všetky ▾",
                    selected = state.selectedYear != null || showYearStrip
                ) {
                    showYearStrip = !showYearStrip
                }

                sortOptions.forEach { (key, label) ->
                    TVFilterPill(text = label, selected = state.selectedSort == key) {
                        state.selectedSort = key
                    }
                }

                if (state.selectedGenreId != null || state.selectedYear != null) {
                    TVFilterPill(text = "✕ Zrušiť", selected = false) {
                        state.selectedGenreId = null
                        state.selectedYear = null
                        showYearStrip = false
                    }
                }
            }
        }

        // Expandable D-Pad Year Strip
        if (showYearStrip) {
            LazyRow(
                contentPadding = PaddingValues(horizontal = 42.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                item {
                    TVFilterPill("Všetky roky", state.selectedYear == null) {
                        state.selectedYear = null
                        showYearStrip = false
                    }
                }
                items(years) { yr ->
                    TVFilterPill(yr.toString(), state.selectedYear == yr) {
                        state.selectedYear = yr
                        showYearStrip = false
                    }
                }
            }
        }

        // Clean single-row horizontal Genre Strip
        LazyRow(
            contentPadding = PaddingValues(horizontal = 42.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            item {
                TVFilterPill("Všetky žánre", state.selectedGenreId == null) { state.selectedGenreId = null }
            }
            items(state.genres, key = { it.id }) { genre ->
                TVFilterPill(genre.name, state.selectedGenreId == genre.id) { state.selectedGenreId = genre.id }
            }
        }

        // Infinite-scroll TV Grid with preserved LazyGridState
        if (state.isLoading && state.items.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = TVTheme.AccentCyan)
            }
        } else {
            LazyVerticalGrid(
                state = state.gridState,
                columns = GridCells.Adaptive(minSize = 152.dp),
                contentPadding = PaddingValues(horizontal = 42.dp, vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(18.dp),
                verticalArrangement = Arrangement.spacedBy(22.dp),
                modifier = Modifier.fillMaxSize()
            ) {
                itemsIndexed(state.items, key = { _, item -> item.id }) { index, item ->
                    if (index >= state.items.size - 10) {
                        LaunchedEffect(state.items.size) { loadMoreIfNeeded() }
                    }
                    TVPosterCard(
                        item = item,
                        modifier = if (item.id == state.lastSelectedItemId) Modifier.focusRequester(restoreFocusRequester) else Modifier,
                        onFocused = { onAmbientChange(TVTheme.ambientForId(it.id)) },
                        onClick = {
                            state.lastSelectedItemId = item.id
                            onSelectItem(item)
                        }
                    )
                }
                if (state.isLoadingMore) {
                    item {
                        Box(Modifier.fillMaxWidth().padding(20.dp), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(color = TVTheme.AccentCyan, modifier = Modifier.size(28.dp))
                        }
                    }
                }
            }
        }
    }
}
