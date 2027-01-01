package sk.prehrajtv.googletv.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Border
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Surface
import coil.compose.AsyncImage
import coil.request.ImageRequest
import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.models.StreamMirror
import sk.prehrajtv.googletv.models.TMDBMediaItem
import sk.prehrajtv.googletv.models.WatchProgressRecord
import kotlin.math.abs

object TVTheme {
    val ObsidianBase = Color(0xFF06070B)
    val CardBg = Color(0xFF131622)
    val GlassSurface = Color(0xE0141724)
    val SpecularBorder = Color(0x28FFFFFF)
    val FocusBorder = Color(0xFFFFFFFF)
    val AccentCyan = Color(0xFF5CC7FF)
    val VipGold = Color(0xFFFFC747)
    val NetflixRed = Color(0xFFE50914)
    val TextPrimary = Color.White
    val TextSecondary = Color(0xC8FFFFFF)
    val TextMuted = Color(0x88FFFFFF)

    private val ambientPalette = listOf(
        Color(0xFF1D3366),
        Color(0xFF3E205C),
        Color(0xFF154759),
        Color(0xFF5A2231),
        Color(0xFF1D4533)
    )

    fun ambientForId(id: Int): Color = ambientPalette[abs(id) % ambientPalette.size]
}

@Composable
fun DynamicAmbientBackdrop(accentColor: Color, modifier: Modifier = Modifier) {
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(
                Brush.verticalGradient(
                    0.0f to accentColor.copy(alpha = 0.28f),
                    0.42f to TVTheme.ObsidianBase,
                    1.0f to TVTheme.ObsidianBase
                )
            )
    )
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TVActionButton(
    text: String,
    isPrimary: Boolean = false,
    enabled: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Surface(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier,
        shape = ClickableSurfaceDefaults.shape(CircleShape),
        colors = ClickableSurfaceDefaults.colors(
            containerColor = if (isPrimary) Color.White.copy(alpha = 0.88f) else Color.White.copy(alpha = 0.14f),
            contentColor = if (isPrimary) Color(0xFF050508) else Color.White,
            focusedContainerColor = if (isPrimary) Color.White else TVTheme.AccentCyan,
            focusedContentColor = Color(0xFF050508),
            pressedContainerColor = Color.White,
            pressedContentColor = Color(0xFF050508)
        ),
        border = ClickableSurfaceDefaults.border(
            border = Border(BorderStroke(1.dp, TVTheme.SpecularBorder), shape = CircleShape),
            focusedBorder = Border(BorderStroke(2.5.dp, Color.White), shape = CircleShape)
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1.06f)
    ) {
        Text(
            text = text,
            fontSize = 15.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 22.dp, vertical = 11.dp)
        )
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TVFilterPill(
    text: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Surface(
        onClick = onClick,
        modifier = modifier,
        shape = ClickableSurfaceDefaults.shape(CircleShape),
        colors = ClickableSurfaceDefaults.colors(
            containerColor = if (selected) Color.White else Color.White.copy(alpha = 0.12f),
            contentColor = if (selected) Color(0xFF050508) else Color.White,
            focusedContainerColor = TVTheme.AccentCyan,
            focusedContentColor = Color(0xFF050508),
            pressedContainerColor = Color.White,
            pressedContentColor = Color(0xFF050508)
        ),
        border = ClickableSurfaceDefaults.border(
            border = Border(BorderStroke(1.dp, TVTheme.SpecularBorder), shape = CircleShape),
            focusedBorder = Border(BorderStroke(2.5.dp, Color.White), shape = CircleShape)
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1.07f)
    ) {
        Text(
            text = text,
            fontSize = 14.sp,
            fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
            maxLines = 1,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp)
        )
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TVPosterCard(
    item: TMDBMediaItem,
    width: Dp = 148.dp,
    height: Dp = 220.dp,
    modifier: Modifier = Modifier,
    onFocused: (TMDBMediaItem) -> Unit = {},
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val shape = RoundedCornerShape(12.dp)

    val imgReq = remember(item.posterPath, item.backdropPath) {
        ImageRequest.Builder(context)
            .data(APIConfig.posterUrl(item.posterPath ?: item.backdropPath, "w342"))
            .size(260, 390)
            .crossfade(false)
            .build()
    }

    Surface(
        onClick = onClick,
        modifier = modifier
            .width(width)
            .height(height)
            .onFocusChanged { if (it.isFocused) onFocused(item) },
        shape = ClickableSurfaceDefaults.shape(shape),
        colors = ClickableSurfaceDefaults.colors(
            containerColor = TVTheme.CardBg,
            focusedContainerColor = TVTheme.CardBg
        ),
        border = ClickableSurfaceDefaults.border(
            border = Border(BorderStroke(1.dp, TVTheme.SpecularBorder), shape = shape),
            focusedBorder = Border(BorderStroke(3.dp, TVTheme.AccentCyan), shape = shape)
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1.07f)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            AsyncImage(
                model = imgReq,
                contentDescription = item.displayTitle,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(82.dp)
                    .align(Alignment.BottomCenter)
                    .background(
                        Brush.verticalGradient(
                            0f to Color.Transparent,
                            1f to Color.Black.copy(alpha = 0.92f)
                        )
                    )
            )

            if ((item.voteAverage ?: 0.0) > 0) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(7.dp)
                        .clip(CircleShape)
                        .background(Color.Black.copy(alpha = 0.78f))
                        .padding(horizontal = 7.dp, vertical = 2.dp)
                ) {
                    Text(
                        text = "★ ${item.formattedRating}",
                        color = TVTheme.VipGold,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }

            Column(
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .padding(9.dp)
            ) {
                Text(
                    text = item.displayTitle,
                    color = Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                val yearText = item.releaseYear?.let { "$it • " } ?: ""
                Text(
                    text = "$yearText${item.resolvedType.slovakLabel}",
                    color = TVTheme.TextSecondary,
                    fontSize = 11.sp,
                    maxLines = 1
                )
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TVContinueWatchingCard(
    record: WatchProgressRecord,
    onFocused: () -> Unit = {},
    onClick: () -> Unit
) {
    val context = LocalContext.current
    val shape = RoundedCornerShape(12.dp)
    val imgReq = remember(record.backdropPath, record.posterPath) {
        ImageRequest.Builder(context)
            .data(APIConfig.backdropUrl(record.backdropPath ?: record.posterPath, "w500"))
            .size(440, 248)
            .crossfade(false)
            .build()
    }

    Surface(
        onClick = onClick,
        modifier = Modifier
            .width(264.dp)
            .height(148.dp)
            .onFocusChanged { if (it.isFocused) onFocused() },
        shape = ClickableSurfaceDefaults.shape(shape),
        colors = ClickableSurfaceDefaults.colors(containerColor = TVTheme.CardBg, focusedContainerColor = TVTheme.CardBg),
        border = ClickableSurfaceDefaults.border(
            border = Border(BorderStroke(1.dp, TVTheme.SpecularBorder), shape = shape),
            focusedBorder = Border(BorderStroke(3.dp, TVTheme.AccentCyan), shape = shape)
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1.05f)
    ) {
        Box(modifier = Modifier.fillMaxSize()) {
            AsyncImage(
                model = imgReq,
                contentDescription = record.title,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Brush.verticalGradient(0.3f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.92f)))
            )
            Column(
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .fillMaxWidth()
                    .padding(11.dp)
            ) {
                Text(record.title, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (!record.subtitle.isNullOrBlank()) {
                    Text(record.subtitle, color = TVTheme.TextSecondary, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.height(6.dp))
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(4.dp)
                        .clip(CircleShape)
                        .background(Color.White.copy(alpha = 0.25f))
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth(record.progressFraction)
                            .fillMaxHeight()
                            .background(TVTheme.NetflixRed)
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TVMirrorRow(
    mirror: StreamMirror,
    isResolving: Boolean = false,
    isPlaying: Boolean = false,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val shape = RoundedCornerShape(12.dp)
    Surface(
        onClick = onClick,
        enabled = !isResolving,
        modifier = modifier.fillMaxWidth(),
        shape = ClickableSurfaceDefaults.shape(shape),
        colors = ClickableSurfaceDefaults.colors(
            containerColor = Color(0xFF141724),
            contentColor = Color.White,
            focusedContainerColor = Color(0xFF233657),
            focusedContentColor = Color.White
        ),
        border = ClickableSurfaceDefaults.border(
            border = Border(BorderStroke(1.dp, TVTheme.SpecularBorder), shape = shape),
            focusedBorder = Border(BorderStroke(2.5.dp, TVTheme.AccentCyan), shape = shape)
        ),
        scale = ClickableSurfaceDefaults.scale(focusedScale = 1.02f)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Box(
                modifier = Modifier
                    .width(62.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(if (mirror.resolutionValue >= 2160) TVTheme.VipGold else Color.White.copy(alpha = 0.14f))
                    .padding(vertical = 7.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = mirror.resolutionBadge,
                    color = if (mirror.resolutionValue >= 2160) Color.Black else Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.ExtraBold
                )
            }

            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    text = mirror.title,
                    color = Color.White,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Row(horizontalArrangement = Arrangement.spacedBy(7.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (mirror.isVIPFastStream) SmallBadge("⚡ VIP", Color.Black, TVTheme.VipGold)
                    mirror.hdrFormats.forEach { SmallBadge(it, Color.White, Color(0x99A855F7)) }
                    mirror.audioFormat?.let { SmallBadge(it, Color.White, Color(0x993B82F6)) }
                    mirror.languages.forEach { SmallBadge(it, Color.White, Color.White.copy(alpha = 0.15f)) }
                    mirror.fileSizeText?.let { Text(it, color = TVTheme.TextSecondary, fontSize = 12.sp) }
                    mirror.durationText?.let { Text("• $it", color = TVTheme.TextMuted, fontSize = 12.sp) }
                }
            }

            Text(
                text = when {
                    isResolving -> "…"
                    isPlaying -> "● Prehráva sa"
                    else -> "▶"
                },
                color = if (isPlaying) TVTheme.AccentCyan else Color.White,
                fontSize = if (isPlaying) 13.sp else 18.sp,
                fontWeight = FontWeight.Bold
            )
        }
    }
}

@Composable
fun SmallBadge(text: String, fg: Color, bg: Color) {
    Box(
        modifier = Modifier
            .clip(CircleShape)
            .background(bg)
            .padding(horizontal = 8.dp, vertical = 2.dp)
    ) {
        Text(text, color = fg, fontSize = 11.sp, fontWeight = FontWeight.Bold)
    }
}
