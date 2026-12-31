package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.core.prehrajto.PrehrajToService
import sk.prehrajtv.googletv.core.tmdb.TMDBService
import sk.prehrajtv.googletv.models.*
import sk.prehrajtv.googletv.ui.components.*

@Composable
fun HomeScreen(
    tmdb: TMDBService,
    prehrajTo: PrehrajToService,
    persistence: PersistenceStore,
    onAmbientChange: (Color) -> Unit,
    onSelectItem: (TMDBMediaItem) -> Unit,
    onLaunchPlayer: (PlayerLaunchContext) -> Unit,
    onToast: (String) -> Unit
) {
    val scope = rememberCoroutineScope()
    var isLoading by remember { mutableStateOf(true) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    var hero by remember { mutableStateOf<TMDBDetail?>(null) }
    var trending by remember { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var nowPlaying by remember { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var topRated by remember { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var popularSeries by remember { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var isHeroSaved by remember { mutableStateOf(false) }
    var isQuickPlaying by remember { mutableStateOf(false) }

    val continueWatching = remember(persistence.loadWatchProgress()) {
        persistence.loadWatchProgress().filter { !it.isCompleted && it.positionSeconds >= 15 }
    }

    fun loadAll() {
        scope.launch {
            isLoading = true
            errorMsg = null
            runCatching {
                val t = async { tmdb.fetchTrending(1) }
                val n = async { tmdb.fetchNowPlayingMovies(1) }
                val top = async { tmdb.fetchTopRatedMovies(1) }
                val s = async { tmdb.fetchPopularSeries(1) }
                trending = t.await().results
                nowPlaying = n.await().results
                topRated = top.await().results
                popularSeries = s.await().results

                val first = trending.firstOrNull { !it.backdropPath.isNullOrBlank() } ?: trending.firstOrNull()
                if (first != null) {
                    hero = tmdb.fetchDetails(first.id, first.resolvedType)
                    isHeroSaved = persistence.isSaved(first.id, first.resolvedType)
                    onAmbientChange(TVTheme.ambientForId(first.id))
                }
            }.onFailure {
                errorMsg = it.message ?: "Chyba siete"
            }
            isLoading = false
        }
    }

    LaunchedEffect(Unit) { loadAll() }

    when {
        isLoading && trending.isEmpty() -> {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = TVTheme.AccentCyan)
            }
        }
        errorMsg != null && trending.isEmpty() -> {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text("Nepodarilo sa načítať katalóg", color = Color.White, fontSize = 24.sp, fontWeight = FontWeight.Bold)
                    Text(errorMsg ?: "", color = TVTheme.TextSecondary, fontSize = 15.sp)
                    TVActionButton("Skúsiť znova", isPrimary = true) { loadAll() }
                }
            }
        }
        else -> {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = 48.dp),
                verticalArrangement = Arrangement.spacedBy(26.dp)
            ) {
                hero?.let { h ->
                    item(key = "hero") {
                        HeroBanner(
                            detail = h,
                            isSaved = isHeroSaved,
                            isQuickPlaying = isQuickPlaying,
                            onPlay = {
                                scope.launch {
                                    isQuickPlaying = true
                                    onToast("Hľadám najlepší zdroj na Prehraj.to…")
                                    runCatching {
                                        val season = if (h.mediaType == MediaType.TV) 1 else null
                                        val ep = if (h.mediaType == MediaType.TV) 1 else null
                                        val mirrors = prehrajTo.searchMirrorsSmart(h.displayTitle, h.originalDisplayTitle, h.releaseYear, season, ep)
                                        val best = mirrors.firstOrNull() ?: error("Pre ${h.displayTitle} sa nenašiel žiadny zdroj.")
                                        val resolved = prehrajTo.resolveStreamUrl(best)
                                        onLaunchPlayer(
                                            PlayerLaunchContext(
                                                tmdbId = h.id,
                                                mediaType = h.mediaType,
                                                title = h.displayTitle,
                                                subtitle = if (season != null) "S01E01" else null,
                                                originalTitle = h.originalDisplayTitle,
                                                releaseYear = h.releaseYear,
                                                posterPath = h.posterPath,
                                                backdropPath = h.backdropPath,
                                                seasonNumber = season,
                                                episodeNumber = ep,
                                                seasonEpisodes = emptyList(),
                                                mirrors = mirrors,
                                                initialMirror = best,
                                                initialResolvedStream = resolved,
                                                resumePositionSeconds = persistence.resumePosition(h.id, h.mediaType, season, ep)
                                            )
                                        )
                                    }.onFailure { onToast(it.message ?: "Chyba prehrávania") }
                                    isQuickPlaying = false
                                }
                            },
                            onInfo = { onSelectItem(h.toMediaItem()) },
                            onToggleSave = {
                                persistence.toggleSaved(h.toMediaItem())
                                isHeroSaved = persistence.isSaved(h.id, h.mediaType)
                            }
                        )
                    }
                }

                if (continueWatching.isNotEmpty()) {
                    item(key = "continue") {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            SectionTitle("Pokračovať v pozeraní")
                            LazyRow(
                                contentPadding = PaddingValues(horizontal = 48.dp, vertical = 10.dp),
                                horizontalArrangement = Arrangement.spacedBy(18.dp)
                            ) {
                                items(continueWatching, key = { it.uniqueKey }) { rec ->
                                    TVContinueWatchingCard(
                                        record = rec,
                                        onFocused = { onAmbientChange(TVTheme.ambientForId(rec.tmdbId)) },
                                        onClick = { onSelectItem(rec.toMediaItem()) }
                                    )
                                }
                            }
                        }
                    }
                }

                item(key = "trending") {
                    MediaRowSection("Trending teraz", trending, onAmbientChange, onSelectItem)
                }
                item(key = "now_playing") {
                    MediaRowSection("Novinky v kinách", nowPlaying, onAmbientChange, onSelectItem)
                }
                item(key = "top_rated") {
                    MediaRowSection("Najlepšie hodnotené filmy", topRated, onAmbientChange, onSelectItem)
                }
                item(key = "series") {
                    MediaRowSection("Populárne seriály", popularSeries, onAmbientChange, onSelectItem)
                }
            }
        }
    }
}

@Composable
private fun HeroBanner(
    detail: TMDBDetail,
    isSaved: Boolean,
    isQuickPlaying: Boolean,
    onPlay: () -> Unit,
    onInfo: () -> Unit,
    onToggleSave: () -> Unit
) {
    val context = LocalContext.current
    val backdropReq = remember(detail.backdropPath) {
        ImageRequest.Builder(context)
            .data(APIConfig.backdropUrl(detail.backdropPath, "w780"))
            .size(960, 540)
            .crossfade(false)
            .build()
    }
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(330.dp)
    ) {
        AsyncImage(
            model = backdropReq,
            contentDescription = detail.displayTitle,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize()
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        0f to Color.Black.copy(alpha = 0.45f),
                        0.55f to Color.Transparent,
                        1f to TVTheme.ObsidianBase
                    )
                )
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.horizontalGradient(
                        0f to TVTheme.ObsidianBase.copy(alpha = 0.92f),
                        0.6f to Color.Transparent
                    )
                )
        )

        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .padding(start = 48.dp, end = 48.dp, bottom = 26.dp)
                .widthIn(max = 560.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            val logoUrl = APIConfig.posterUrl(detail.preferredLogoPath, "w500")
            if (logoUrl != null) {
                AsyncImage(
                    model = logoUrl,
                    contentDescription = detail.displayTitle,
                    contentScale = ContentScale.Fit,
                    alignment = Alignment.CenterStart,
                    modifier = Modifier.height(64.dp).widthIn(max = 320.dp)
                )
            } else {
                Text(detail.displayTitle, color = Color.White, fontSize = 34.sp, fontWeight = FontWeight.ExtraBold, maxLines = 2)
            }

            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("★ ${detail.formattedRating}", color = TVTheme.VipGold, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                detail.releaseYear?.let { Text("• $it", color = TVTheme.TextSecondary, fontSize = 14.sp) }
                detail.formattedRuntime?.let { Text("• $it", color = TVTheme.TextSecondary, fontSize = 14.sp) }
                if (detail.genres.isNotEmpty()) {
                    Text("• ${detail.genres.take(3).joinToString(", ") { it.name }}", color = TVTheme.TextSecondary, fontSize = 14.sp, maxLines = 1)
                }
            }

            if (!detail.overview.isNullOrBlank()) {
                Text(
                    text = detail.overview,
                    color = Color.White.copy(alpha = 0.82f),
                    fontSize = 14.sp,
                    lineHeight = 20.sp,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis
                )
            }

            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.padding(top = 6.dp)) {
                TVActionButton(if (isQuickPlaying) "Načítavam…" else "▶ Prehrať teraz", isPrimary = true, enabled = !isQuickPlaying, onClick = onPlay)
                TVActionButton("Viac info / Zdroje", onClick = onInfo)
                TVActionButton(if (isSaved) "✓ V knižnici" else "+ Do knižnice", onClick = onToggleSave)
            }
        }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text = text,
        color = Color.White,
        fontSize = 20.sp,
        fontWeight = FontWeight.Bold,
        modifier = Modifier.padding(horizontal = 48.dp)
    )
}

@Composable
private fun MediaRowSection(
    title: String,
    items: List<TMDBMediaItem>,
    onAmbientChange: (Color) -> Unit,
    onSelectItem: (TMDBMediaItem) -> Unit
) {
    if (items.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        SectionTitle(title)
        LazyRow(
            contentPadding = PaddingValues(horizontal = 48.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            items(items, key = { "${it.resolvedType}_${it.id}" }) { item ->
                TVPosterCard(
                    item = item,
                    onFocused = { onAmbientChange(TVTheme.ambientForId(it.id)) },
                    onClick = { onSelectItem(item) }
                )
            }
        }
    }
}
