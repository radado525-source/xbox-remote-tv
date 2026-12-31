package sk.prehrajtv.googletv.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import sk.prehrajtv.googletv.core.config.APIConfig
import sk.prehrajtv.googletv.models.StreamMirror
import sk.prehrajtv.googletv.models.TMDBMediaItem
import sk.prehrajtv.googletv.models.WatchProgressRecord
import kotlin.math.abs

object TVTheme {
    val ObsidianBase = Color(0xFF050508)
    val GlassSurface = Color(0xB8141622)
    val GlassSurfaceFocused = Color(0xE6252A3D)
    val SpecularBorder = Color(0x18FFFFFF)
    val FocusBorder = Color(0xE6FFFFFF)
    val AccentCyan = Color(0xFF5CC7FF)
    val VipGold = Color(0xFFFFC747)
    val NetflixRed = Color(0xFFE50914)
    val TextPrimary = Color.White
    val TextSecondary = Color(0xB8FFFFFF)
    val TextMuted = Color(0x80FFFFFF)

    private val ambientPalette = listOf(
        Color(0xFF28468C),
        Color(0xFF5B2F86),
        Color(0xFF1A637B),
        Color(0xFF833348),
        Color(0xFF2B6148)
    )

    fun ambientForId(id: Int): Color = ambientPalette[abs(id) % ambientPalette.size]
}

@Composable
fun DynamicAmbientBackdrop(accentColor: Color, modifier: Modifier = Modifier) {
    val animatedAccent by animateColorAsState(
        targetValue = accentColor,
        animationSpec = tween(750),
        label = "ambientColor"
    )
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(TVTheme.ObsidianBase)
            .background(
                Brush.radialGradient(
                    colors = listOf(animatedAccent.copy(alpha = 0.34f), Color.Transparent),
                    radius = 1200f
                )
            )
    )
}

@Composable
fun TVActionButton(
    text: String,
    isPrimary: Boolean = false,
    enabled: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.07f else 1f, spring(stiffness = 380f), label = "btnScale")

    val bgColor = when {
        isPrimary && focused -> Color.White
        isPrimary -> Color.White.copy(alpha = 0.9f)
        focused -> Color.White.copy(alpha = 0.24f)
        else -> Color.White.copy(alpha = 0.11f)
    }
    val fgColor = if (isPrimary) Color(0xFF050508) else Color.White
    val borderColor = if (focused) Color.White else TVTheme.SpecularBorder

    Box(
        modifier = modifier
            .scale(scale)
            .clip(CircleShape)
            .background(bgColor)
            .border(if (focused) 2.dp else 1.dp, borderColor, CircleShape)
            .onFocusChanged { focused = it.isFocused }
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 12.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = text,
            color = fgColor,
            fontSize = 15.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1
        )
    }
}

@Composable
fun TVFilterPill(
    text: String,
    selected: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.08f else 1f, spring(stiffness = 400f), label = "pillScale")

    val bg = when {
        focused -> Color.White
        selected -> Color.White.copy(alpha = 0.88f)
        else -> Color.White.copy(alpha = 0.09f)
    }
    val fg = if (focused || selected) Color(0xFF050508) else Color.White

    Box(
        modifier = modifier
            .scale(scale)
            .clip(CircleShape)
            .background(bg)
            .border(if (focused) 2.dp else 1.dp, if (focused) TVTheme.AccentCyan else TVTheme.SpecularBorder, CircleShape)
            .onFocusChanged { focused = it.isFocused }
            .clickable(onClick = onClick)
            .padding(horizontal = 18.dp, vertical = 9.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = text,
            color = fg,
            fontSize = 14.sp,
            fontWeight = if (selected || focused) FontWeight.Bold else FontWeight.Medium,
            maxLines = 1
        )
    }
}

@Composable
fun TVPosterCard(
    item: TMDBMediaItem,
    width: Dp = 154.dp,
    height: Dp = 230.dp,
    onFocused: (TMDBMediaItem) -> Unit = {},
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.08f else 1f, spring(stiffness = 340f), label = "cardScale")

    Box(
        modifier = Modifier
            .width(width)
            .height(height)
            .scale(scale)
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFF141622))
            .border(
                width = if (focused) 2.5.dp else 1.dp,
                color = if (focused) Color.White else TVTheme.SpecularBorder,
                shape = RoundedCornerShape(14.dp)
            )
            .onFocusChanged {
                focused = it.isFocused
                if (it.isFocused) onFocused(item)
            }
            .clickable(onClick = onClick)
    ) {
        AsyncImage(
            model = APIConfig.posterUrl(item.posterPath ?: item.backdropPath),
            contentDescription = item.displayTitle,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize()
        )

        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        0.45f to Color.Transparent,
                        1.0f to Color.Black.copy(alpha = 0.90f)
                    )
                )
        )

        if ((item.voteAverage ?: 0.0) > 0) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(8.dp)
                    .clip(CircleShape)
                    .background(Color.Black.copy(alpha = 0.72f))
                    .padding(horizontal = 8.dp, vertical = 3.dp)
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
                .padding(10.dp)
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

@Composable
fun TVContinueWatchingCard(
    record: WatchProgressRecord,
    onFocused: () -> Unit = {},
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.06f else 1f, spring(stiffness = 340f), label = "cwScale")

    Box(
        modifier = Modifier
            .width(276.dp)
            .height(156.dp)
            .scale(scale)
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFF141622))
            .border(
                width = if (focused) 2.5.dp else 1.dp,
                color = if (focused) Color.White else TVTheme.SpecularBorder,
                shape = RoundedCornerShape(14.dp)
            )
            .onFocusChanged {
                focused = it.isFocused
                if (it.isFocused) onFocused()
            }
            .clickable(onClick = onClick)
    ) {
        AsyncImage(
            model = APIConfig.backdropUrl(record.backdropPath ?: record.posterPath, "w780"),
            contentDescription = record.title,
            contentScale = ContentScale.Crop,
            modifier = Modifier.fillMaxSize()
        )
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Brush.verticalGradient(0.25f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.9f)))
        )
        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .padding(12.dp)
        ) {
            Text(record.title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
                        .background(TVTheme.AccentCyan)
                )
            }
        }
    }
}

@Composable
fun TVMirrorRow(
    mirror: StreamMirror,
    isResolving: Boolean = false,
    isPlaying: Boolean = false,
    onClick: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) 1.02f else 1f, spring(stiffness = 380f), label = "mScale")

    Surface(
        modifier = Modifier
            .fillMaxWidth()
            .scale(scale)
            .onFocusChanged { focused = it.isFocused }
            .clickable(enabled = !isResolving, onClick = onClick),
        shape = RoundedCornerShape(14.dp),
        color = if (focused) Color.White.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.06f),
        border = BorderStroke(if (focused) 2.dp else 1.dp, if (focused) Color.White else TVTheme.SpecularBorder)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 18.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            Box(
                modifier = Modifier
                    .width(64.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(if (mirror.resolutionValue >= 2160) TVTheme.VipGold else Color.White.copy(alpha = 0.14f))
                    .padding(vertical = 8.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = mirror.resolutionBadge,
                    color = if (mirror.resolutionValue >= 2160) Color.Black else Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.ExtraBold
                )
            }

            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text(
                    text = mirror.title,
                    color = Color.White,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (mirror.isVIPFastStream) {
                        SmallBadge("⚡ VIP", Color.Black, TVTheme.VipGold)
                    }
                    mirror.hdrFormats.forEach { SmallBadge(it, Color.White, Color(0x88A855F7)) }
                    mirror.audioFormat?.let { SmallBadge(it, Color.White, Color(0x883B82F6)) }
                    mirror.languages.forEach { SmallBadge(it, Color.White, Color.White.copy(alpha = 0.14f)) }
                    mirror.fileSizeText?.let {
                        Text(it, color = TVTheme.TextSecondary, fontSize = 12.sp)
                    }
                    mirror.durationText?.let {
                        Text("• $it", color = TVTheme.TextMuted, fontSize = 12.sp)
                    }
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
            .padding(horizontal = 9.dp, vertical = 3.dp)
    ) {
        Text(text, color = fg, fontSize = 11.sp, fontWeight = FontWeight.Bold)
    }
}
