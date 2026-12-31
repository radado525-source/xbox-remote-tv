package sk.prehrajtv.googletv.ui.screens

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import sk.prehrajtv.googletv.core.persistence.PersistenceStore
import sk.prehrajtv.googletv.models.TMDBMediaItem
import sk.prehrajtv.googletv.ui.components.*

@Composable
fun LibraryScreen(
    persistence: PersistenceStore,
    onAmbientChange: (Color) -> Unit,
    onSelectItem: (TMDBMediaItem) -> Unit
) {
    var tab by remember { mutableStateOf("saved") }
    val saved = remember(tab) { persistence.loadSavedItems() }
    val progress = remember(tab) { persistence.loadWatchProgress() }
    val watching = remember(progress) { progress.filter { !it.isCompleted && it.positionSeconds >= 15 } }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(top = 10.dp, start = 48.dp, end = 48.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text("Moja knižnica", color = Color.White, fontSize = 30.sp, fontWeight = FontWeight.ExtraBold)
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TVFilterPill("Uložené", tab == "saved") { tab = "saved" }
                TVFilterPill("Rozpozerané", tab == "watching") { tab = "watching" }
                TVFilterPill("História", tab == "history") { tab = "history" }
            }
        }

        Spacer(Modifier.height(22.dp))

        when (tab) {
            "saved" -> {
                if (saved.isEmpty()) {
                    Text("Zatiaľ nemáte uložené žiadne tituly.", color = TVTheme.TextSecondary, fontSize = 16.sp)
                } else {
                    LazyVerticalGrid(
                        columns = GridCells.Adaptive(minSize = 152.dp),
                        horizontalArrangement = Arrangement.spacedBy(18.dp),
                        verticalArrangement = Arrangement.spacedBy(22.dp),
                        contentPadding = PaddingValues(bottom = 40.dp)
                    ) {
                        items(saved, key = { it.uniqueKey }) { rec ->
                            TVPosterCard(
                                item = rec.toMediaItem(),
                                onFocused = { onAmbientChange(TVTheme.ambientForId(it.id)) },
                                onClick = { onSelectItem(rec.toMediaItem()) }
                            )
                        }
                    }
                }
            }
            else -> {
                val list = if (tab == "watching") watching else progress
                if (list.isEmpty()) {
                    Text("Zoznam je zatiaľ prázdny.", color = TVTheme.TextSecondary, fontSize = 16.sp)
                } else {
                    LazyVerticalGrid(
                        columns = GridCells.Adaptive(minSize = 260.dp),
                        horizontalArrangement = Arrangement.spacedBy(20.dp),
                        verticalArrangement = Arrangement.spacedBy(22.dp),
                        contentPadding = PaddingValues(bottom = 40.dp)
                    ) {
                        items(list, key = { it.uniqueKey }) { rec ->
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
    }
}
