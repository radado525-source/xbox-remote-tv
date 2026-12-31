package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.core.prehrajto.PrehrajToService
import sk.prehrajtv.googletv.core.tmdb.TMDBService
import sk.prehrajtv.googletv.models.*
import sk.prehrajtv.googletv.ui.components.*

@Composable
fun SearchScreen(
    tmdb: TMDBService,
    prehrajTo: PrehrajToService,
    persistence: PersistenceStore,
    onAmbientChange: (Color) -> Unit,
    onSelectItem: (TMDBMediaItem) -> Unit,
    onLaunchPlayer: (PlayerLaunchContext) -> Unit,
    onToast: (String) -> Unit
) {
    val scope = rememberCoroutineScope()
    var query by remember { mutableStateOf("") }
    var directPrehrajMode by remember { mutableStateOf(false) }
    var isSearching by remember { mutableStateOf(false) }
    var tmdbResults by remember { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var directMirrors by remember { mutableStateOf<List<StreamMirror>>(emptyList()) }
    var history by remember { mutableStateOf(persistence.loadSearchHistory()) }
    var resolvingId by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(query, directPrehrajMode) {
        val q = query.trim()
        if (q.length < 2) {
            tmdbResults = emptyList()
            directMirrors = emptyList()
            isSearching = false
            return@LaunchedEffect
        }
        delay(420)
        isSearching = true
        history = persistence.recordSearch(q)
        runCatching {
            if (!directPrehrajMode) {
                tmdbResults = tmdb.searchMulti(q, 1).results
            } else {
                directMirrors = prehrajTo.searchMirrors(q)
            }
        }.onFailure { onToast(it.message ?: "Chyba vyhľadávania") }
        isSearching = false
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(top = 84.dp, start = 48.dp, end = 48.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                singleLine = true,
                placeholder = {
                    Text(
                        if (!directPrehrajMode) "Hľadať filmy a seriály (TMDB)…" else "Priame vyhľadávanie na Prehraj.to…",
                        color = TVTheme.TextMuted
                    )
                },
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = Color.White,
                    unfocusedTextColor = Color.White,
                    focusedBorderColor = TVTheme.AccentCyan,
                    unfocusedBorderColor = TVTheme.SpecularBorder,
                    focusedContainerColor = Color.White.copy(alpha = 0.08f),
                    unfocusedContainerColor = Color.White.copy(alpha = 0.06f)
                ),
                modifier = Modifier.weight(1f)
            )
            TVFilterPill("TMDB Katalóg", !directPrehrajMode) { directPrehrajMode = false }
            TVFilterPill("Prehraj.to súbory", directPrehrajMode) { directPrehrajMode = true }
        }

        Spacer(Modifier.height(20.dp))

        when {
            query.trim().length < 2 -> {
                if (history.isNotEmpty()) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text("Nedávne vyhľadávania", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        TVFilterPill("Vymazať históriu", false) { history = persistence.clearSearchHistory() }
                    }
                    Spacer(Modifier.height(12.dp))
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        items(history) { item ->
                            TVFilterPill("🕒 $item", false) { query = item }
                        }
                    }
                } else {
                    Text("Zadajte aspoň 2 znaky pomocou diaľkového ovládača alebo hlasového vyhľadávania.", color = TVTheme.TextSecondary, fontSize = 15.sp)
                }
            }
            isSearching -> {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = TVTheme.AccentCyan)
                }
            }
            !directPrehrajMode -> {
                if (tmdbResults.isEmpty()) {
                    Text("Žiadne výsledky v TMDB.", color = TVTheme.TextSecondary, fontSize = 16.sp)
                } else {
                    LazyVerticalGrid(
                        columns = GridCells.Adaptive(minSize = 152.dp),
                        horizontalArrangement = Arrangement.spacedBy(18.dp),
                        verticalArrangement = Arrangement.spacedBy(22.dp),
                        contentPadding = PaddingValues(bottom = 40.dp)
                    ) {
                        items(tmdbResults, key = { "${it.resolvedType}_${it.id}" }) { item ->
                            TVPosterCard(
                                item = item,
                                onFocused = { onAmbientChange(TVTheme.ambientForId(it.id)) },
                                onClick = { onSelectItem(item) }
                            )
                        }
                    }
                }
            }
            else -> {
                if (directMirrors.isEmpty()) {
                    Text("Na Prehraj.to sa nenašli žiadne súbory.", color = TVTheme.TextSecondary, fontSize = 16.sp)
                } else {
                    LazyColumn(verticalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(bottom = 40.dp)) {
                        items(directMirrors, key = { it.id }) { mirror ->
                            TVMirrorRow(mirror = mirror, isResolving = resolvingId == mirror.id) {
                                scope.launch {
                                    resolvingId = mirror.id
                                    runCatching {
                                        val resolved = prehrajTo.resolveStreamUrl(mirror)
                                        onLaunchPlayer(
                                            PlayerLaunchContext(
                                                tmdbId = kotlin.math.abs(mirror.id.hashCode()),
                                                mediaType = MediaType.MOVIE,
                                                title = mirror.title,
                                                subtitle = "Priame Prehraj.to vyhľadávanie",
                                                originalTitle = mirror.title,
                                                releaseYear = null,
                                                posterPath = null,
                                                backdropPath = null,
                                                seasonNumber = null,
                                                episodeNumber = null,
                                                seasonEpisodes = emptyList(),
                                                mirrors = directMirrors,
                                                initialMirror = mirror,
                                                initialResolvedStream = resolved,
                                                resumePositionSeconds = 0L
                                            )
                                        )
                                    }.onFailure { onToast(it.message ?: "Zdroj nedostupný") }
                                    resolvingId = null
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
