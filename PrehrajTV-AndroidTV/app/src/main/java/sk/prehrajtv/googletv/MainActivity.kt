package sk.prehrajtv.googletv

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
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
import sk.prehrajtv.googletv.ui.player.VideoPlayerScreen
import sk.prehrajtv.googletv.ui.screens.*

enum class MainTab(val title: String) {
    HOME("Domov"),
    MOVIES("Filmy"),
    SERIES("Seriály"),
    LIBRARY("Knižnica"),
    SEARCH("Hľadať"),
    SETTINGS("Nastavenia")
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val persistence = PersistenceStore(applicationContext)
        val tmdb = TMDBService()
        val prehrajTo = PrehrajToService(persistence)

        setContent {
            PrehrajTVRoot(tmdb = tmdb, prehrajTo = prehrajTo, persistence = persistence)
        }
    }
}

@Composable
private fun PrehrajTVRoot(
    tmdb: TMDBService,
    prehrajTo: PrehrajToService,
    persistence: PersistenceStore
) {
    val scope = rememberCoroutineScope()
    var selectedTab by remember { mutableStateOf(MainTab.HOME) }
    var ambientColor by remember { mutableStateOf(Color(0xFF28468C)) }
    var profile by remember { mutableStateOf(prehrajTo.cachedProfile) }
    var detailStack by remember { mutableStateOf<List<TMDBMediaItem>>(emptyList()) }
    var activePlayer by remember { mutableStateOf<PlayerLaunchContext?>(null) }
    var toastMessage by remember { mutableStateOf<String?>(null) }

    fun showToast(msg: String) {
        toastMessage = msg
        scope.launch {
            delay(3400)
            if (toastMessage == msg) toastMessage = null
        }
    }

    // Silent account status verification on startup if saved cookies exist
    LaunchedEffect(Unit) {
        if (profile != null) {
            runCatching { prehrajTo.fetchAccountStatus() }
                .onSuccess { profile = it }
        }
    }

    // Smart Google TV Back button handling
    BackHandler(enabled = activePlayer != null || detailStack.isNotEmpty() || selectedTab != MainTab.HOME) {
        when {
            activePlayer != null -> activePlayer = null
            detailStack.isNotEmpty() -> detailStack = detailStack.dropLast(1)
            selectedTab != MainTab.HOME -> selectedTab = MainTab.HOME
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        val playerCtx = activePlayer
        val topDetail = detailStack.lastOrNull()
        val hasOverlay = playerCtx != null || topDetail != null
        val homeTabFocus = remember { FocusRequester() }

        LaunchedEffect(Unit) {
            runCatching { homeTabFocus.requestFocus() }
        }

        DynamicAmbientBackdrop(accentColor = ambientColor)

        // Main browse layer stays ALIVE underneath DetailScreen & Player so scroll position,
        // loaded infinite-scroll pages, and filters are 100% preserved when pressing BACK!
        Column(
            modifier = Modifier
                .fillMaxSize()
                .focusProperties { canFocus = !hasOverlay }
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 36.dp, vertical = 14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = "▶ PrehrajTV",
                        color = TVTheme.AccentCyan,
                        fontSize = 18.sp,
                        fontWeight = FontWeight.ExtraBold,
                        modifier = Modifier.padding(end = 10.dp)
                    )
                    MainTab.entries.forEach { tab ->
                        TVFilterPill(
                            text = tab.title,
                            selected = selectedTab == tab,
                            modifier = if (tab == MainTab.HOME) Modifier.focusRequester(homeTabFocus) else Modifier
                        ) {
                            selectedTab = tab
                        }
                    }
                }

                if (profile?.isPremium == true) {
                    SmallBadge("★ VIP", Color.Black, TVTheme.VipGold)
                }
            }

            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                when (selectedTab) {
                    MainTab.HOME -> HomeScreen(
                        tmdb = tmdb,
                        prehrajTo = prehrajTo,
                        persistence = persistence,
                        onAmbientChange = { ambientColor = it },
                        onSelectItem = { detailStack = listOf(it) },
                        onLaunchPlayer = { activePlayer = it },
                        onToast = ::showToast
                    )
                    MainTab.MOVIES -> CatalogScreen(
                        mediaType = MediaType.MOVIE,
                        tmdb = tmdb,
                        isOverlayOpen = hasOverlay,
                        onAmbientChange = { ambientColor = it },
                        onSelectItem = { detailStack = listOf(it) }
                    )
                    MainTab.SERIES -> CatalogScreen(
                        mediaType = MediaType.TV,
                        tmdb = tmdb,
                        isOverlayOpen = hasOverlay,
                        onAmbientChange = { ambientColor = it },
                        onSelectItem = { detailStack = listOf(it) }
                    )
                    MainTab.LIBRARY -> LibraryScreen(
                        persistence = persistence,
                        onAmbientChange = { ambientColor = it },
                        onSelectItem = { detailStack = listOf(it) }
                    )
                    MainTab.SEARCH -> SearchScreen(
                        tmdb = tmdb,
                        prehrajTo = prehrajTo,
                        persistence = persistence,
                        onAmbientChange = { ambientColor = it },
                        onSelectItem = { detailStack = listOf(it) },
                        onLaunchPlayer = { activePlayer = it },
                        onToast = ::showToast
                    )
                    MainTab.SETTINGS -> SettingsScreen(
                        prehrajTo = prehrajTo,
                        persistence = persistence,
                        profile = profile,
                        onProfileChanged = { profile = it },
                        onToast = ::showToast
                    )
                }
            }
        }

        // DetailScreen overlaid on top (preserves exact scroll position underneath!)
        if (topDetail != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .focusProperties { canFocus = playerCtx == null }
            ) {
                DetailScreen(
                    item = topDetail,
                    tmdb = tmdb,
                    prehrajTo = prehrajTo,
                    persistence = persistence,
                    onSelectSimilar = { detailStack = detailStack + it },
                    onLaunchPlayer = { activePlayer = it },
                    onBack = { detailStack = detailStack.dropLast(1) },
                    onToast = ::showToast
                )
            }
        }

        // Fullscreen VideoPlayer overlaid on top of everything
        if (playerCtx != null) {
            VideoPlayerScreen(
                initialContext = playerCtx,
                prehrajTo = prehrajTo,
                persistence = persistence,
                onClose = { activePlayer = null },
                onToast = ::showToast
            )
        }

        // Toast Banner
        toastMessage?.let { msg ->
            Surface(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .padding(bottom = 26.dp),
                shape = CircleShape,
                color = Color(0xEE141824),
                border = BorderStroke(1.dp, TVTheme.AccentCyan)
            ) {
                Text(
                    text = msg,
                    color = Color.White,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.padding(horizontal = 22.dp, vertical = 10.dp)
                )
            }
        }
    }
}
