package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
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
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.tmdb.TMDBService
import sk.prehrajtv.googletv.models.MediaType
import sk.prehrajtv.googletv.models.TMDBGenre
import sk.prehrajtv.googletv.models.TMDBMediaItem
import sk.prehrajtv.googletv.ui.components.*
import java.util.Calendar

@Composable
fun CatalogScreen(
    mediaType: MediaType,
    tmdb: TMDBService,
    isOverlayOpen: Boolean = false,
    onAmbientChange: (Color) -> Unit,
    onSelectItem: (TMDBMediaItem) -> Unit
) {
    val scope = rememberCoroutineScope()
    var genres by remember(mediaType) { mutableStateOf<List<TMDBGenre>>(emptyList()) }
    var items by remember(mediaType) { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var selectedGenreId by remember(mediaType) { mutableStateOf<Int?>(null) }
    var selectedYear by remember(mediaType) { mutableStateOf<Int?>(null) }
    var selectedSort by remember(mediaType) { mutableStateOf("popularity.desc") }

    var lastSelectedItemId by remember(mediaType) { mutableStateOf<Int?>(null) }
    val restoreFocusRequester = remember { FocusRequester() }

    LaunchedEffect(isOverlayOpen) {
        if (!isOverlayOpen && lastSelectedItemId != null) {
            kotlinx.coroutines.delay(60)
            runCatching { restoreFocusRequester.requestFocus() }
        }
    }

    var currentPage by remember(mediaType) { mutableIntStateOf(1) }
    var totalPages by remember(mediaType) { mutableIntStateOf(1) }
    var totalResults by remember(mediaType) { mutableIntStateOf(0) }
    var isLoading by remember(mediaType) { mutableStateOf(false) }
    var isLoadingMore by remember(mediaType) { mutableStateOf(false) }
    var showYearStrip by remember(mediaType) { mutableStateOf(false) }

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

    fun reload() {
        scope.launch {
            isLoading = true
            currentPage = 1
            runCatching {
                if (genres.isEmpty()) genres = tmdb.fetchGenres(mediaType)
                val res = tmdb.discover(mediaType, selectedGenreId, selectedYear, selectedSort, 1)
                items = res.results
                totalPages = res.totalPages
                totalResults = res.totalResults
            }
            isLoading = false
        }
    }

    fun loadMoreIfNeeded() {
        if (isLoadingMore || currentPage >= totalPages) return
        scope.launch {
            isLoadingMore = true
            runCatching {
                val next = tmdb.discover(mediaType, selectedGenreId, selectedYear, selectedSort, currentPage + 1)
                currentPage += 1
                totalPages = next.totalPages
                val existing = items.map { it.id }.toSet()
                items = items + next.results.filter { it.id !in existing }
            }
            isLoadingMore = false
        }
    }

    LaunchedEffect(mediaType, selectedGenreId, selectedYear, selectedSort) { reload() }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(top = 6.dp)
    ) {
        // Clean structured top bar: Title + count on left, Year + Sort + Reset on right
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 48.dp, vertical = 6.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = if (mediaType == MediaType.MOVIE) "Filmy" else "Seriály",
                    color = Color.White,
                    fontSize = 30.sp,
                    fontWeight = FontWeight.ExtraBold
                )
                if (totalResults > 0) {
                    Text(
                        text = "$totalResults titulov",
                        color = TVTheme.TextMuted,
                        fontSize = 14.sp,
                        modifier = Modifier.padding(bottom = 4.dp)
                    )
                }
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                TVFilterPill(
                    text = if (selectedYear != null) "Rok: $selectedYear ▾" else "Rok: Všetky ▾",
                    selected = selectedYear != null || showYearStrip
                ) {
                    showYearStrip = !showYearStrip
                }

                sortOptions.forEach { (key, label) ->
                    TVFilterPill(text = label, selected = selectedSort == key) {
                        selectedSort = key
                    }
                }

                if (selectedGenreId != null || selectedYear != null) {
                    TVFilterPill(text = "✕ Zrušiť", selected = false) {
                        selectedGenreId = null
                        selectedYear = null
                        showYearStrip = false
                    }
                }
            }
        }

        // Expandable D-Pad Year Strip
        if (showYearStrip) {
            LazyRow(
                contentPadding = PaddingValues(horizontal = 48.dp, vertical = 6.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                item {
                    TVFilterPill("Všetky roky", selectedYear == null) {
                        selectedYear = null
                        showYearStrip = false
                    }
                }
                items(years) { yr ->
                    TVFilterPill(yr.toString(), selectedYear == yr) {
                        selectedYear = yr
                        showYearStrip = false
                    }
                }
            }
        }

        // Clean single-row horizontal Genre Strip
        LazyRow(
            contentPadding = PaddingValues(horizontal = 48.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            item {
                TVFilterPill("Všetky žánre", selectedGenreId == null) { selectedGenreId = null }
            }
            items(genres, key = { it.id }) { genre ->
                TVFilterPill(genre.name, selectedGenreId == genre.id) { selectedGenreId = genre.id }
            }
        }

        // Infinite-scroll TV Grid
        if (isLoading && items.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = TVTheme.AccentCyan)
            }
        } else {
            LazyVerticalGrid(
                columns = GridCells.Adaptive(minSize = 152.dp),
                contentPadding = PaddingValues(horizontal = 48.dp, vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(18.dp),
                verticalArrangement = Arrangement.spacedBy(22.dp),
                modifier = Modifier.fillMaxSize()
            ) {
                itemsIndexed(items, key = { _, item -> item.id }) { index, item ->
                    if (index >= items.size - 10) {
                        LaunchedEffect(items.size) { loadMoreIfNeeded() }
                    }
                    TVPosterCard(
                        item = item,
                        modifier = if (item.id == lastSelectedItemId) Modifier.focusRequester(restoreFocusRequester) else Modifier,
                        onFocused = { onAmbientChange(TVTheme.ambientForId(it.id)) },
                        onClick = {
                            lastSelectedItemId = item.id
                            onSelectItem(item)
                        }
                    )
                }
                if (isLoadingMore) {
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
