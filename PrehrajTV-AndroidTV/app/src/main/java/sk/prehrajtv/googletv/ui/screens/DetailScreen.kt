package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.core.prehrajto.PrehrajToService
import sk.prehrajtv.googletv.core.tmdb.TMDBService
import sk.prehrajtv.googletv.models.*
import sk.prehrajtv.googletv.ui.components.*

@OptIn(androidx.tv.material3.ExperimentalTvMaterial3Api::class)
@Composable
fun DetailScreen(
    item: TMDBMediaItem,
    tmdb: TMDBService,
    prehrajTo: PrehrajToService,
    persistence: PersistenceStore,
    onSelectSimilar: (TMDBMediaItem) -> Unit,
    onLaunchPlayer: (PlayerLaunchContext) -> Unit,
    onBack: () -> Unit,
    onToast: (String) -> Unit
) {
    val scope = rememberCoroutineScope()
    val mediaType = item.resolvedType
    var detail by remember(item.id) { mutableStateOf<TMDBDetail?>(null) }
    var isLoadingDetail by remember(item.id) { mutableStateOf(true) }
    var isSaved by remember(item.id) { mutableStateOf(persistence.isSaved(item.id, mediaType)) }

    var selectedSeason by remember(item.id) { mutableIntStateOf(1) }
    var episodes by remember(item.id) { mutableStateOf<List<TMDBEpisode>>(emptyList()) }
    var selectedEpisode by remember(item.id) { mutableStateOf<TMDBEpisode?>(null) }

    var mirrors by remember(item.id) { mutableStateOf<List<StreamMirror>>(emptyList()) }
    var isLoadingMirrors by remember(item.id) { mutableStateOf(false) }
    var resolvingMirrorId by remember(item.id) { mutableStateOf<String?>(null) }
    var mirrorError by remember(item.id) { mutableStateOf<String?>(null) }

    fun fetchMirrorsFor(d: TMDBDetail, ep: TMDBEpisode?) {
        scope.launch {
            isLoadingMirrors = true
            mirrorError = null
            runCatching {
                val sNum = if (mediaType == MediaType.TV) ep?.seasonNumber ?: selectedSeason else null
                val eNum = if (mediaType == MediaType.TV) ep?.episodeNumber else null
                mirrors = prehrajTo.searchMirrorsSmart(d.displayTitle, d.originalDisplayTitle, d.releaseYear, sNum, eNum)
                if (mirrors.isEmpty()) mirrorError = "Na Prehraj.to sa nenašli žiadne zhodné súbory."
            }.onFailure {
                mirrors = emptyList()
                mirrorError = it.message ?: "Chyba pri hľadaní zdrojov"
            }
            isLoadingMirrors = false
        }
    }

    fun loadSeason(d: TMDBDetail, seasonNum: Int) {
        selectedSeason = seasonNum
        scope.launch {
            runCatching {
                val s = tmdb.fetchSeasonDetails(d.id, seasonNum)
                episodes = s.episodes
                selectedEpisode = episodes.firstOrNull()
                fetchMirrorsFor(d, selectedEpisode)
            }
        }
    }

    fun launchMirror(d: TMDBDetail, mirror: StreamMirror) {
        scope.launch {
            resolvingMirrorId = mirror.id
            runCatching {
                val resolved = prehrajTo.resolveStreamUrl(mirror)
                val sNum = if (mediaType == MediaType.TV) selectedEpisode?.seasonNumber ?: selectedSeason else null
                val eNum = if (mediaType == MediaType.TV) selectedEpisode?.episodeNumber else null
                onLaunchPlayer(
                    PlayerLaunchContext(
                        tmdbId = d.id,
                        mediaType = mediaType,
                        title = d.displayTitle,
                        subtitle = selectedEpisode?.let { "${it.code} • ${it.name}" },
                        originalTitle = d.originalDisplayTitle,
                        releaseYear = d.releaseYear,
                        posterPath = d.posterPath,
                        backdropPath = d.backdropPath,
                        seasonNumber = sNum,
                        episodeNumber = eNum,
                        seasonEpisodes = episodes,
                        mirrors = mirrors,
                        initialMirror = mirror,
                        initialResolvedStream = resolved,
                        resumePositionSeconds = persistence.resumePosition(d.id, mediaType, sNum, eNum)
                    )
                )
            }.onFailure { onToast(it.message ?: "Zdroj nedostupný") }
            resolvingMirrorId = null
        }
    }

    LaunchedEffect(item.id) {
        isLoadingDetail = true
        runCatching {
            val d = tmdb.fetchDetails(item.id, mediaType)
            detail = d
            if (mediaType == MediaType.TV && d.regularSeasons.isNotEmpty()) {
                loadSeason(d, d.regularSeasons.first().seasonNumber)
            } else {
                fetchMirrorsFor(d, null)
            }
        }.onFailure { onToast(it.message ?: "Chyba načítania detailu") }
        isLoadingDetail = false
    }

    Box(Modifier.fillMaxSize().background(TVTheme.ObsidianBase)) {
        AsyncImage(
            model = APIConfig.backdropUrl(detail?.backdropPath ?: item.backdropPath, "w1280"),
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize(),
            alpha = 0.25f
        )
        Box(
            Modifier.fillMaxSize().background(
                Brush.verticalGradient(0f to TVTheme.ObsidianBase.copy(alpha = 0.55f), 1f to TVTheme.ObsidianBase)
            )
        )

        val d = detail
        val playFocus = remember(item.id) { FocusRequester() }
        LaunchedEffect(d?.id) {
            if (d != null) {
                kotlinx.coroutines.delay(80)
                runCatching { playFocus.requestFocus() }
            }
        }
        if (isLoadingDetail && d == null) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = TVTheme.AccentCyan)
            }
        } else if (d != null) {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(horizontal = 48.dp, vertical = 32.dp),
                verticalArrangement = Arrangement.spacedBy(24.dp)
            ) {
                item {
                    TVActionButton("← Späť", onClick = onBack)
                }

                item {
                    Row(horizontalArrangement = Arrangement.spacedBy(32.dp), verticalAlignment = Alignment.Top) {
                        AsyncImage(
                            model = APIConfig.posterUrl(d.posterPath, "w780"),
                            contentDescription = d.displayTitle,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier
                                .width(200.dp)
                                .height(300.dp)
                                .clip(RoundedCornerShape(16.dp))
                                .border(1.dp, TVTheme.SpecularBorder, RoundedCornerShape(16.dp))
                        )

                        Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.weight(1f)) {
                            Text(d.displayTitle, color = Color.White, fontSize = 32.sp, fontWeight = FontWeight.ExtraBold)
                            if (!d.originalDisplayTitle.equals(d.displayTitle, ignoreCase = true)) {
                                Text(d.originalDisplayTitle, color = TVTheme.TextMuted, fontSize = 15.sp)
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                Text("★ ${d.formattedRating}", color = TVTheme.VipGold, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                d.releaseYear?.let { Text("• $it", color = TVTheme.TextSecondary, fontSize = 15.sp) }
                                d.formattedRuntime?.let { Text("• $it", color = TVTheme.TextSecondary, fontSize = 15.sp) }
                                if (d.genres.isNotEmpty()) {
                                    Text("• ${d.genres.joinToString(", ") { it.name }}", color = TVTheme.TextSecondary, fontSize = 15.sp, maxLines = 1)
                                }
                            }
                            Text(
                                text = d.overview?.takeIf { it.isNotBlank() } ?: "Popis nie je k dispozícii.",
                                color = Color.White.copy(alpha = 0.85f),
                                fontSize = 14.sp,
                                lineHeight = 21.sp
                            )
                            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), modifier = Modifier.padding(top = 8.dp)) {
                                TVActionButton(
                                    text = "▶ Prehrať teraz",
                                    isPrimary = true,
                                    enabled = mirrors.isNotEmpty(),
                                    modifier = Modifier.focusRequester(playFocus)
                                ) {
                                    mirrors.firstOrNull()?.let { launchMirror(d, it) }
                                }
                                TVActionButton(if (isSaved) "✓ V knižnici" else "+ Do knižnice") {
                                    persistence.toggleSaved(d.toMediaItem(mediaType))
                                    isSaved = persistence.isSaved(d.id, mediaType)
                                }
                                TVActionButton("↻ Obnoviť zdroje") { fetchMirrorsFor(d, selectedEpisode) }
                            }
                        }
                    }
                }

                // Seasons & Episodes for Series
                if (mediaType == MediaType.TV && d.regularSeasons.isNotEmpty()) {
                    item {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text("Série a epizódy", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                items(d.regularSeasons, key = { it.seasonNumber }) { s ->
                                    TVFilterPill("Séria ${s.seasonNumber}", selectedSeason == s.seasonNumber) {
                                        loadSeason(d, s.seasonNumber)
                                    }
                                }
                            }
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                items(episodes, key = { it.id }) { ep ->
                                    val isSel = selectedEpisode?.id == ep.id
                                    val epShape = RoundedCornerShape(12.dp)
                                    androidx.tv.material3.Surface(
                                        onClick = {
                                            selectedEpisode = ep
                                            fetchMirrorsFor(d, ep)
                                        },
                                        modifier = Modifier.width(230.dp),
                                        shape = androidx.tv.material3.ClickableSurfaceDefaults.shape(epShape),
                                        colors = androidx.tv.material3.ClickableSurfaceDefaults.colors(
                                            containerColor = if (isSel) Color.White.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.07f),
                                            focusedContainerColor = Color(0xFF233657)
                                        ),
                                        border = androidx.tv.material3.ClickableSurfaceDefaults.border(
                                            border = androidx.tv.material3.Border(androidx.compose.foundation.BorderStroke(1.dp, TVTheme.SpecularBorder), shape = epShape),
                                            focusedBorder = androidx.tv.material3.Border(androidx.compose.foundation.BorderStroke(2.5.dp, TVTheme.AccentCyan), shape = epShape)
                                        ),
                                        scale = androidx.tv.material3.ClickableSurfaceDefaults.scale(focusedScale = 1.04f)
                                    ) {
                                        Column(modifier = Modifier.padding(10.dp)) {
                                            AsyncImage(
                                                model = APIConfig.posterUrl(ep.stillPath, "w500"),
                                                contentDescription = ep.name,
                                                contentScale = ContentScale.Crop,
                                                modifier = Modifier.fillMaxWidth().height(118.dp).clip(RoundedCornerShape(8.dp))
                                            )
                                            Spacer(Modifier.height(6.dp))
                                            Text(ep.code, color = TVTheme.AccentCyan, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                            Text(ep.name, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Prehraj.to Mirrors
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text("Zdrojové súbory (Prehraj.to)", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                        if (isLoadingMirrors) {
                            CircularProgressIndicator(color = TVTheme.AccentCyan, modifier = Modifier.size(28.dp))
                        } else if (mirrorError != null && mirrors.isEmpty()) {
                            Text(mirrorError!!, color = TVTheme.VipGold, fontSize = 15.sp)
                        }
                    }
                }

                items(mirrors, key = { it.id }) { mirror ->
                    TVMirrorRow(
                        mirror = mirror,
                        isResolving = resolvingMirrorId == mirror.id,
                        onClick = { launchMirror(d, mirror) }
                    )
                }

                // Cast
                val cast = d.credits?.cast?.take(12).orEmpty()
                if (cast.isNotEmpty()) {
                    item {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text("Obsadenie", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                                items(cast, key = { it.id }) { person ->
                                    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.width(96.dp)) {
                                        AsyncImage(
                                            model = APIConfig.posterUrl(person.profilePath, "w185"),
                                            contentDescription = person.name,
                                            contentScale = ContentScale.Crop,
                                            modifier = Modifier.size(78.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.08f))
                                        )
                                        Spacer(Modifier.height(6.dp))
                                        Text(person.name, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        person.character?.let {
                                            Text(it, color = TVTheme.TextMuted, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Similar Titles
                val similar = d.similar?.results.orEmpty()
                if (similar.isNotEmpty()) {
                    item {
                        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            Text("Podobné tituly", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                                items(similar, key = { it.id }) { sim ->
                                    TVPosterCard(item = sim.copy(mediaTypeRaw = mediaType.tmdbPath), width = 140.dp, height = 210.dp) {
                                        onSelectSimilar(sim.copy(mediaTypeRaw = mediaType.tmdbPath))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
