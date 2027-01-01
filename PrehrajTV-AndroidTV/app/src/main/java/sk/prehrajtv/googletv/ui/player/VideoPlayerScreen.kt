package sk.prehrajtv.googletv.ui.player

import android.app.Activity
import android.view.KeyEvent
import android.view.WindowManager
import androidx.annotation.OptIn
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import sk.prehrajtv.googletv.core.config.ModernTlsHelper
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.core.prehrajto.PrehrajToService
import sk.prehrajtv.googletv.models.*
import sk.prehrajtv.googletv.ui.components.*
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.TimeUnit

@OptIn(UnstableApi::class)
@Composable
fun VideoPlayerScreen(
    initialContext: PlayerLaunchContext,
    prehrajTo: PrehrajToService,
    persistence: PersistenceStore,
    onClose: () -> Unit,
    onToast: (String) -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var launchCtx by remember { mutableStateOf(initialContext) }
    var currentMirror by remember { mutableStateOf(initialContext.initialMirror) }
    var currentStream by remember { mutableStateOf(initialContext.initialResolvedStream) }

    var isPlaying by remember { mutableStateOf(true) }
    var isBuffering by remember { mutableStateOf(true) }
    var currentPosMs by remember { mutableLongStateOf(initialContext.resumePositionSeconds * 1000L) }
    var durationMs by remember { mutableLongStateOf(0L) }
    var bufferedPosMs by remember { mutableLongStateOf(0L) }
    var playbackSpeed by remember { mutableFloatStateOf(1.0f) }
    var aspectMode by remember { mutableIntStateOf(AspectRatioFrameLayout.RESIZE_MODE_FIT) }

    var isOsdVisible by remember { mutableStateOf(true) }
    var isDrawerOpen by remember { mutableStateOf(false) }
    var drawerTab by remember { mutableStateOf("mirrors") }
    var showStatsHud by remember { mutableStateOf(false) }
    var subtitleOffsetMs by remember { mutableIntStateOf(0) }
    var centerFeedback by remember { mutableStateOf<String?>(null) }
    var isSwitchingMirror by remember { mutableStateOf(false) }

    var upNextCancelled by remember { mutableStateOf(false) }
    var upNextCountdown by remember { mutableIntStateOf(15) }
    var showUpNext by remember { mutableStateOf(false) }

    val rootFocusRequester = remember { FocusRequester() }
    val playPauseFocusRequester = remember { FocusRequester() }
    val drawerFocusRequester = remember { FocusRequester() }
    val osdInteractionCounter = remember { mutableIntStateOf(0) }

    val okHttpClient = remember {
        ModernTlsHelper.buildOkHttpClient(context)
    }

    val exoPlayer = remember {
        ExoPlayer.Builder(context).build().apply {
            playWhenReady = true
        }
    }

    fun saveProgress() {
        val durSec = durationMs / 1000L
        val posSec = currentPosMs / 1000L
        if (durSec < 10) return
        val suffix = if (launchCtx.seasonNumber != null && launchCtx.episodeNumber != null) {
            "_s${launchCtx.seasonNumber}e${launchCtx.episodeNumber}"
        } else ""
        persistence.saveWatchProgress(
            WatchProgressRecord(
                uniqueKey = "${launchCtx.mediaType.tmdbPath}_${launchCtx.tmdbId}$suffix",
                tmdbId = launchCtx.tmdbId,
                mediaType = launchCtx.mediaType,
                title = launchCtx.title,
                originalTitle = launchCtx.originalTitle,
                subtitle = launchCtx.subtitle,
                posterPath = launchCtx.posterPath,
                backdropPath = launchCtx.backdropPath,
                seasonNumber = launchCtx.seasonNumber,
                episodeNumber = launchCtx.episodeNumber,
                positionSeconds = posSec,
                durationSeconds = durSec
            )
        )
    }

    fun loadIntoExoPlayer(stream: ResolvedStream, startMs: Long) {
        val dsFactory = OkHttpDataSource.Factory(okHttpClient)
            .setDefaultRequestProperties(stream.httpHeaders)
        val mediaSourceFactory = DefaultMediaSourceFactory(dsFactory)
        val mediaSource = mediaSourceFactory.createMediaSource(MediaItem.fromUri(stream.streamUrl))
        exoPlayer.setMediaSource(mediaSource)
        exoPlayer.prepare()
        if (startMs > 5000L) exoPlayer.seekTo(startMs)
        exoPlayer.playWhenReady = true
    }

    fun triggerFeedback(text: String) {
        centerFeedback = text
        scope.launch {
            delay(650)
            if (centerFeedback == text) centerFeedback = null
        }
    }

    fun revealOsd() {
        isOsdVisible = true
        osdInteractionCounter.intValue++
    }

    val nextEpisode = remember(launchCtx) {
        val curEp = launchCtx.episodeNumber ?: return@remember null
        launchCtx.seasonEpisodes.firstOrNull { it.episodeNumber == curEp + 1 }
    }

    fun playNextEpisode() {
        val next = nextEpisode ?: return
        showUpNext = false
        scope.launch {
            isSwitchingMirror = true
            saveProgress()
            runCatching {
                val mirrors = prehrajTo.searchMirrorsSmart(
                    launchCtx.title, launchCtx.originalTitle, launchCtx.releaseYear,
                    next.seasonNumber, next.episodeNumber
                )
                val best = mirrors.firstOrNull() ?: error("Pre ${next.code} sa nenašiel zdroj.")
                val resolved = prehrajTo.resolveStreamUrl(best)
                launchCtx = launchCtx.copy(
                    subtitle = "${next.code} • ${next.name}",
                    seasonNumber = next.seasonNumber,
                    episodeNumber = next.episodeNumber,
                    mirrors = mirrors,
                    initialMirror = best,
                    initialResolvedStream = resolved,
                    resumePositionSeconds = 0L
                )
                currentMirror = best
                currentStream = resolved
                upNextCancelled = false
                loadIntoExoPlayer(resolved, 0L)
            }.onFailure { onToast(it.message ?: "Chyba načítania epizódy") }
            isSwitchingMirror = false
        }
    }

    fun switchMirror(mirror: StreamMirror) {
        if (mirror.id == currentMirror.id) return
        val savedPos = exoPlayer.currentPosition
        scope.launch {
            isSwitchingMirror = true
            runCatching {
                val resolved = prehrajTo.resolveStreamUrl(mirror)
                currentMirror = mirror
                currentStream = resolved
                loadIntoExoPlayer(resolved, savedPos)
                isDrawerOpen = false
                revealOsd()
            }.onFailure { onToast(it.message ?: "Zdroj nedostupný") }
            isSwitchingMirror = false
        }
    }

    // Prevent Android TV / Xiaomi Mi Box screensaver (Daydream / Ambient mode) while video is playing
    DisposableEffect(isPlaying) {
        val window = (context as? Activity)?.window
        if (isPlaying) {
            window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
        onDispose {
            window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    // Lifecycle & ExoPlayer listener
    DisposableEffect(Unit) {
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                isBuffering = state == Player.STATE_BUFFERING
                if (state == Player.STATE_ENDED) {
                    saveProgress()
                    if (nextEpisode != null && !upNextCancelled) playNextEpisode()
                }
            }
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
                if (!playing) revealOsd()
            }
            override fun onPlayerError(error: PlaybackException) {
                isBuffering = false
                onToast("Chyba prehrávania – skúste prepnúť zdroj.")
                isDrawerOpen = true
                drawerTab = "mirrors"
            }
        }
        exoPlayer.addListener(listener)
        loadIntoExoPlayer(currentStream, launchCtx.resumePositionSeconds * 1000L)

        onDispose {
            saveProgress()
            exoPlayer.removeListener(listener)
            exoPlayer.release()
        }
    }

    // Periodic time & Up Next ticker
    LaunchedEffect(Unit) {
        rootFocusRequester.requestFocus()
        var lastSaveSec = 0L
        while (true) {
            currentPosMs = exoPlayer.currentPosition.coerceAtLeast(0L)
            durationMs = exoPlayer.duration.coerceAtLeast(0L)
            bufferedPosMs = exoPlayer.bufferedPosition.coerceAtLeast(0L)

            val curSec = currentPosMs / 1000L
            val durSec = durationMs / 1000L
            if (durSec > 10 && kotlin.math.abs(curSec - lastSaveSec) >= 10) {
                lastSaveSec = curSec
                saveProgress()
            }
            if (nextEpisode != null && !upNextCancelled && !showUpNext && durSec > 120 && (durSec - curSec) in 2..45) {
                showUpNext = true
                upNextCountdown = 15
            }
            if (showUpNext) {
                if (upNextCountdown > 0) upNextCountdown-- else playNextEpisode()
            }
            delay(1000)
        }
    }

    // Deterministic D-Pad focus handoff between Hidden Mode <-> OSD <-> Quick Settings Drawer
    LaunchedEffect(isOsdVisible, isDrawerOpen) {
        delay(60)
        when {
            isDrawerOpen -> runCatching { drawerFocusRequester.requestFocus() }
            isOsdVisible -> runCatching { playPauseFocusRequester.requestFocus() }
            else -> runCatching { rootFocusRequester.requestFocus() }
        }
    }

    // Auto-hide OSD after 3.5s of inactivity for 100% pure picture
    LaunchedEffect(osdInteractionCounter.intValue, isPlaying, isDrawerOpen) {
        if (isOsdVisible && isPlaying && !isDrawerOpen) {
            delay(3500)
            isOsdVisible = false
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(rootFocusRequester)
            .focusable()
            .onPreviewKeyEvent { ev ->
                if (ev.nativeKeyEvent.action != KeyEvent.ACTION_DOWN) return@onPreviewKeyEvent false
                when (ev.nativeKeyEvent.keyCode) {
                    KeyEvent.KEYCODE_BACK -> {
                        when {
                            isDrawerOpen -> { isDrawerOpen = false; revealOsd(); true }
                            showUpNext -> { upNextCancelled = true; showUpNext = false; true }
                            isOsdVisible -> { isOsdVisible = false; true }
                            else -> { saveProgress(); onClose(); true }
                        }
                    }
                    KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> {
                        if (exoPlayer.isPlaying) { exoPlayer.pause(); triggerFeedback("❚❚") }
                        else { exoPlayer.play(); triggerFeedback("▶") }
                        revealOsd()
                        true
                    }
                    KeyEvent.KEYCODE_MEDIA_REWIND -> {
                        exoPlayer.seekTo((exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L))
                        triggerFeedback("-10 s")
                        revealOsd()
                        true
                    }
                    KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                        exoPlayer.seekTo((exoPlayer.currentPosition + 10_000L).coerceAtMost(durationMs.coerceAtLeast(0L)))
                        triggerFeedback("+10 s")
                        revealOsd()
                        true
                    }
                    KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                        if (!isOsdVisible && !isDrawerOpen) {
                            if (exoPlayer.isPlaying) { exoPlayer.pause(); triggerFeedback("❚❚") }
                            else { exoPlayer.play(); triggerFeedback("▶") }
                            revealOsd()
                            true
                        } else {
                            revealOsd()
                            false
                        }
                    }
                    KeyEvent.KEYCODE_DPAD_LEFT -> {
                        if (!isOsdVisible && !isDrawerOpen) {
                            exoPlayer.seekTo((exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L))
                            triggerFeedback("-10 s")
                            revealOsd()
                            true
                        } else {
                            revealOsd()
                            false
                        }
                    }
                    KeyEvent.KEYCODE_DPAD_RIGHT -> {
                        if (!isOsdVisible && !isDrawerOpen) {
                            exoPlayer.seekTo((exoPlayer.currentPosition + 10_000L).coerceAtMost(durationMs.coerceAtLeast(0L)))
                            triggerFeedback("+10 s")
                            revealOsd()
                            true
                        } else {
                            revealOsd()
                            false
                        }
                    }
                    KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_MENU, KeyEvent.KEYCODE_INFO -> {
                        if (!isOsdVisible && !isDrawerOpen) {
                            isDrawerOpen = true
                            drawerTab = "mirrors"
                            true
                        } else {
                            revealOsd()
                            false
                        }
                    }
                    KeyEvent.KEYCODE_DPAD_UP -> {
                        if (!isOsdVisible) { revealOsd(); true } else { revealOsd(); false }
                    }
                    else -> false
                }
            }
    ) {
        // Pure Fullscreen Hardware Video Surface (MUST be non-focusable so remote D-Pad stays in Compose!)
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = false
                    keepScreenOn = true
                    isFocusable = false
                    isFocusableInTouchMode = false
                    descendantFocusability = android.view.ViewGroup.FOCUS_BLOCK_DESCENDANTS
                    resizeMode = aspectMode
                }
            },
            update = { view -> view.resizeMode = aspectMode },
            modifier = Modifier.fillMaxSize()
        )

        // Buffering / Switching Spinner
        if (isBuffering || isSwitchingMirror) {
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .clip(RoundedCornerShape(16.dp))
                    .background(Color.Black.copy(alpha = 0.7f))
                    .padding(24.dp),
                contentAlignment = Alignment.Center
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    CircularProgressIndicator(color = TVTheme.NetflixRed)
                    if (isSwitchingMirror) Text("Prepínam zdroj…", color = Color.White, fontSize = 14.sp)
                }
            }
        }

        // Animated Center Feedback (Play/Pause/Seek)
        centerFeedback?.let { fb ->
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .size(84.dp)
                    .clip(CircleShape)
                    .background(Color.Black.copy(alpha = 0.65f)),
                contentAlignment = Alignment.Center
            ) {
                Text(fb, color = Color.White, fontSize = 24.sp, fontWeight = FontWeight.Bold)
            }
        }

        // Stats for Nerds HUD
        if (showStatsHud) {
            val vFmt = exoPlayer.videoFormat
            val bufSec = ((bufferedPosMs - currentPosMs).coerceAtLeast(0L)) / 1000.0
            Column(
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(top = 86.dp, start = 36.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color.Black.copy(alpha = 0.75f))
                    .padding(14.dp)
            ) {
                Text("STATS FOR NERDS", color = TVTheme.AccentCyan, fontFamily = FontFamily.Monospace, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                Text("Engine: Media3 ExoPlayer HW", color = Color.White, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                Text("Rozlíšenie: ${vFmt?.width ?: 0}×${vFmt?.height ?: 0}", color = Color.White, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                Text("Kodek: ${vFmt?.sampleMimeType ?: "—"}", color = Color.White, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                Text("Buffer: ${"%.1f".format(bufSec)} s", color = Color.White, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                Text("Rýchlosť: ${playbackSpeed}x", color = Color.White, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
            }
        }

        // Floating Skip Intro
        val curSec = currentPosMs / 1000L
        if (launchCtx.mediaType == MediaType.TV && curSec in 20..110 && !isDrawerOpen && !showUpNext) {
            Box(modifier = Modifier.align(Alignment.BottomEnd).padding(end = 44.dp, bottom = 120.dp)) {
                TVActionButton("Preskočiť intro ⏭", isPrimary = true) {
                    exoPlayer.seekTo(110_000L)
                    revealOsd()
                }
            }
        }

        // Up Next Countdown Card
        if (showUpNext && nextEpisode != null) {
            Surface(
                modifier = Modifier.align(Alignment.BottomEnd).padding(end = 44.dp, bottom = 120.dp).width(340.dp),
                shape = RoundedCornerShape(16.dp),
                color = Color(0xE612141E),
                border = BorderStroke(1.dp, TVTheme.SpecularBorder)
            ) {
                Column(modifier = Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("Ďalšia epizóda za $upNextCountdown s", color = TVTheme.AccentCyan, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Text("${nextEpisode.code} • ${nextEpisode.name}", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        TVActionButton("▶ Prehrať teraz", isPrimary = true) { playNextEpisode() }
                        TVActionButton("Zrušiť") { upNextCancelled = true; showUpNext = false }
                    }
                }
            }
        }

        // Netflix / YouTube Auto-hiding Cinema OSD
        AnimatedVisibility(
            visible = isOsdVisible && !isDrawerOpen,
            enter = fadeIn(),
            exit = fadeOut(),
            modifier = Modifier.fillMaxSize()
        ) {
            Column(modifier = Modifier.fillMaxSize(), verticalArrangement = Arrangement.SpaceBetween) {
                // Top Gradient Bar
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.85f), 1f to Color.Transparent))
                        .padding(horizontal = 36.dp, vertical = 26.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        TVActionButton("←", onClick = { saveProgress(); onClose() })
                        Column {
                            Text(launchCtx.title, color = Color.White, fontSize = 21.sp, fontWeight = FontWeight.Bold)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                launchCtx.subtitle?.let { Text(it, color = TVTheme.TextSecondary, fontSize = 13.sp) }
                                if (currentStream.isVIPResolved) SmallBadge("VIP", Color.Black, TVTheme.VipGold)
                                SmallBadge(currentMirror.resolutionBadge, Color.White, Color.White.copy(alpha = 0.16f))
                            }
                        }
                    }

                    val fmt = remember { SimpleDateFormat("HH:mm", Locale.getDefault()) }
                    val now = Date()
                    val remMs = (durationMs - currentPosMs).coerceAtLeast(0L)
                    val endDate = Date(now.time + (remMs / playbackSpeed.coerceAtLeast(0.5f)).toLong())
                    Column(horizontalAlignment = Alignment.End) {
                        Text(fmt.format(now), color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                        Text("Končí o ${fmt.format(endDate)}", color = TVTheme.TextSecondary, fontSize = 12.sp)
                    }
                }

                // Bottom Netflix/YouTube Gradient Bar
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Brush.verticalGradient(0f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.92f)))
                        .padding(horizontal = 36.dp, vertical = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    // Red Seek Bar
                    val prog = if (durationMs > 0) (currentPosMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f
                    val bufProg = if (durationMs > 0) (bufferedPosMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f) else 0f
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(6.dp)
                            .clip(CircleShape)
                            .background(Color.White.copy(alpha = 0.25f))
                    ) {
                        Box(Modifier.fillMaxWidth(bufProg).fillMaxHeight().background(Color.White.copy(alpha = 0.35f)))
                        Box(Modifier.fillMaxWidth(prog).fillMaxHeight().background(TVTheme.NetflixRed))
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                            TVActionButton(
                                text = if (isPlaying) "❚❚" else "▶",
                                isPrimary = true,
                                modifier = Modifier.focusRequester(playPauseFocusRequester)
                            ) {
                                if (exoPlayer.isPlaying) { exoPlayer.pause(); triggerFeedback("❚❚") }
                                else { exoPlayer.play(); triggerFeedback("▶") }
                                revealOsd()
                            }
                            TVActionButton("-10 s") {
                                exoPlayer.seekTo((exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L))
                                revealOsd()
                            }
                            TVActionButton("+10 s") {
                                exoPlayer.seekTo((exoPlayer.currentPosition + 10_000L).coerceAtMost(durationMs.coerceAtLeast(0L)))
                                revealOsd()
                            }
                            Text(
                                text = "${formatTime(currentPosMs)} / ${formatTime(durationMs)}",
                                color = Color.White,
                                fontSize = 14.sp,
                                fontFamily = FontFamily.Monospace,
                                modifier = Modifier.padding(start = 8.dp)
                            )
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            TVFilterPill("Zdroj", false) { isDrawerOpen = true; drawerTab = "mirrors" }
                            TVFilterPill("Titulky", false) { isDrawerOpen = true; drawerTab = "subs" }
                            TVFilterPill("Obraz", false) { isDrawerOpen = true; drawerTab = "video" }
                            TVFilterPill("Stats", showStatsHud) { showStatsHud = !showStatsHud; revealOsd() }
                        }
                    }
                }
            }
        }

        // Quick Settings Drawer
        if (isDrawerOpen) {
            Surface(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(horizontal = 36.dp, vertical = 24.dp)
                    .heightIn(max = 310.dp),
                shape = RoundedCornerShape(20.dp),
                color = Color(0xEC10121C),
                border = BorderStroke(1.dp, TVTheme.SpecularBorder)
            ) {
                Column(modifier = Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            TVFilterPill("Zdroj", drawerTab == "mirrors", modifier = Modifier.focusRequester(drawerFocusRequester)) { drawerTab = "mirrors" }
                            TVFilterPill("Zvuk a titulky", drawerTab == "subs") { drawerTab = "subs" }
                            TVFilterPill("Obraz", drawerTab == "video") { drawerTab = "video" }
                            TVFilterPill("Stats", drawerTab == "stats") { drawerTab = "stats" }
                        }
                        TVFilterPill("✕ Zavrieť", false) { isDrawerOpen = false; revealOsd() }
                    }

                    when (drawerTab) {
                        "mirrors" -> {
                            LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                items(launchCtx.mirrors, key = { it.id }) { m ->
                                    TVMirrorRow(
                                        mirror = m,
                                        isPlaying = m.id == currentMirror.id,
                                        isResolving = isSwitchingMirror
                                    ) { switchMirror(m) }
                                }
                            }
                        }
                        "subs" -> {
                            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                Text("Synchronizácia titulkov: ${if (subtitleOffsetMs >= 0) "+$subtitleOffsetMs" else "$subtitleOffsetMs"} ms", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    TVFilterPill("-50 ms", false) { subtitleOffsetMs = (subtitleOffsetMs - 50).coerceIn(-500, 500) }
                                    TVFilterPill("0 ms (Reset)", subtitleOffsetMs == 0) { subtitleOffsetMs = 0 }
                                    TVFilterPill("+50 ms", false) { subtitleOffsetMs = (subtitleOffsetMs + 50).coerceIn(-500, 500) }
                                }
                            }
                        }
                        "video" -> {
                            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                Text("Pomer strán", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    TVFilterPill("Prispôsobiť", aspectMode == AspectRatioFrameLayout.RESIZE_MODE_FIT) { aspectMode = AspectRatioFrameLayout.RESIZE_MODE_FIT }
                                    TVFilterPill("Vyplniť (Zoom)", aspectMode == AspectRatioFrameLayout.RESIZE_MODE_ZOOM) { aspectMode = AspectRatioFrameLayout.RESIZE_MODE_ZOOM }
                                    TVFilterPill("16:9", aspectMode == AspectRatioFrameLayout.RESIZE_MODE_FILL) { aspectMode = AspectRatioFrameLayout.RESIZE_MODE_FILL }
                                }
                                Text("Rýchlosť prehrávania", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                    listOf(0.75f, 1.0f, 1.25f, 1.5f, 2.0f).forEach { r ->
                                        TVFilterPill("${r}x", playbackSpeed == r) {
                                            playbackSpeed = r
                                            exoPlayer.setPlaybackSpeed(r)
                                        }
                                    }
                                }
                            }
                        }
                        "stats" -> {
                            TVActionButton(if (showStatsHud) "Skryť Stats for Nerds" else "Zobraziť Stats for Nerds", isPrimary = true) {
                                showStatsHud = !showStatsHud
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun formatTime(ms: Long): String {
    val total = (ms / 1000L).coerceAtLeast(0L)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%02d:%02d".format(m, s)
}
