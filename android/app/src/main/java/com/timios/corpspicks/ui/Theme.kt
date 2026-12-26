package com.timios.corpspicks.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.*
import com.timios.corpspicks.AppConfig
import com.timios.corpspicks.R
import com.timios.corpspicks.core.Circuit
import com.timios.corpspicks.core.Medal
import kotlinx.coroutines.launch

/** The palette comes from Mike Krejci's original shield: blue, white and red on field green. */
object Palette {
    val night = Color(0xFF0B2239)
    val panel = Color(0xFF15334F)
    val turf = Color(0xFF3F9C4C)
    val turfDark = Color(0xFF37904A)
    val floor = Color(0xFF5B3FA6)
    val floorDark = Color(0xFF4C3391)
    val chalk = Color(0xFFF1F1F2)
    val haze = Color(0xFFA9BDCC)
    val brass = Color(0xFFFFC531)
    val flare = Color(0xFFFF7A66)
    val blue = Color(0xFF1B75BB)
    val red = Color(0xFFDD3A2A)
    val leaf = Color(0xFF6FD67A)
}

/** A card color with the text color that reads on it. Cards take turns: blue, white, red. */
enum class Flag(val fill: Color, val ink: Color) {
    BLUE(Palette.blue, Color.White), WHITE(Palette.chalk, Palette.night), RED(Palette.red, Color.White);

    companion object {
        fun turn(index: Int) = entries[index.mod(entries.size)]
    }
}

/** DCI performs on a football field, WGI on a gym floor. */
val Circuit.surface get() = if (this == Circuit.WGI) Palette.floor else Palette.turf
val Circuit.surfaceDark get() = if (this == Circuit.WGI) Palette.floorDark else Palette.turfDark

/** Sets the surface that picks and results are drawn on. */
val LocalCircuit = staticCompositionLocalOf { Circuit.DCI }

private val anton = FontFamily(Font(R.font.anton))

/** The poster lettering used for names, dates and scores. */
fun poster(size: Int) = TextStyle(fontFamily = anton, fontSize = size.sp, lineHeight = (size * 1.25).sp, letterSpacing = 0.2.sp)

object Type {
    val hero = poster(80)
    val large = poster(30)
    val title = poster(25)
    val title2 = poster(21)
    val title3 = poster(18)
    val small = poster(14)
    val body = TextStyle(fontSize = 16.sp, lineHeight = 22.sp)
    val sub = TextStyle(fontSize = 14.sp, lineHeight = 19.sp)
    val subBold = sub.copy(fontWeight = FontWeight.SemiBold)
    val headline = body.copy(fontWeight = FontWeight.SemiBold)
}

@Composable
fun CorpsPicksTheme(content: @Composable () -> Unit) {
    val colors = darkColorScheme(
        primary = Palette.leaf, onPrimary = Palette.night, background = Palette.night, onBackground = Palette.chalk,
        surface = Palette.night, onSurface = Palette.chalk, onSurfaceVariant = Palette.haze,
        surfaceContainer = Palette.panel, surfaceContainerLow = Palette.night, surfaceContainerHigh = Palette.panel,
        surfaceContainerHighest = Palette.panel, secondaryContainer = Palette.blue, onSecondaryContainer = Color.White,
        error = Palette.flare,
    )
    MaterialTheme(colorScheme = colors) {
        CompositionLocalProvider(LocalContentColor provides Palette.chalk, LocalTextStyle provides Type.body, content = content)
    }
}

/** A flag: a rectangle whose trailing edge leans. */
object Silk : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val lean = with(density) { 14.dp.toPx() }
        return Outline.Generic(Path().apply {
            if (layoutDirection == LayoutDirection.Ltr) {
                lineTo(size.width, 0f); lineTo(size.width - lean, size.height); lineTo(0f, size.height)
            } else {
                moveTo(size.width, 0f); lineTo(0f, 0f); lineTo(lean, size.height); lineTo(size.width, size.height)
            }
            close()
        })
    }
}

fun plural(count: Int, noun: String) = "$count $noun" + if (count == 1) "" else "s"

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier.fillMaxWidth().padding(top = 10.dp).semantics { heading() }, style = Type.title2)
}

@Composable
fun Dim(text: String, modifier: Modifier = Modifier, style: TextStyle = Type.sub, color: Color = Palette.haze) =
    Text(text, modifier, style = style, color = color)

@Composable
fun Notice(message: String, icon: ImageVector = Icons.Default.Warning) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Palette.panel).padding(16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, Modifier.size(22.dp))
        Text(message)
    }
}

@Composable
fun DoublePointsTag() {
    Row(Modifier.clip(CircleShape).background(Palette.brass).padding(horizontal = 10.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Default.Star, null, Modifier.size(15.dp), tint = Palette.night)
        Text("Double points", style = Type.sub.copy(fontWeight = FontWeight.Bold), color = Palette.night)
    }
}

@DrawableRes
private fun Medal.image() = when (this) {
    Medal.GOLD -> R.drawable.medal_gold
    Medal.SILVER -> R.drawable.medal_silver
    Medal.BRONZE -> R.drawable.medal_bronze
}

@Composable
fun MedalImage(medal: Medal, size: Dp = 44.dp) =
    Image(painterResource(medal.image()), "${medal.label.replaceFirstChar(Char::uppercase)} medal", Modifier.size(size))

/** A card that presses in, so it feels like a button. */
@Composable
fun CardButton(onClick: () -> Unit, modifier: Modifier = Modifier, enabled: Boolean = true, radius: Dp = 12.dp,
               fill: Color = Palette.panel, content: @Composable BoxScope.() -> Unit) {
    val touches = remember { MutableInteractionSource() }
    val pressed by touches.collectIsPressedAsState()
    Box(modifier.scale(if (pressed) 0.97f else 1f).clip(RoundedCornerShape(radius)).background(fill)
        .clickable(touches, ripple(), enabled, role = Role.Button, onClick = onClick), content = content)
}

/** Shows a spinner while its work runs, and can't be pressed twice. */
@Composable
fun BigButton(title: String, modifier: Modifier = Modifier, flag: Flag = Flag.BLUE, enabled: Boolean = true, action: suspend () -> Unit) {
    val scope = rememberCoroutineScope()
    var isWorking by remember { mutableStateOf(false) }
    CardButton({
        isWorking = true
        scope.launch { try { action() } finally { isWorking = false } }
    }, modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.5f), enabled && !isWorking, fill = flag.fill) {
        Box(Modifier.fillMaxWidth().heightIn(min = 52.dp), Alignment.Center) {
            if (isWorking) CircularProgressIndicator(Modifier.size(24.dp), flag.ink, 2.5.dp)
            else Text(title, Modifier.padding(horizontal = 8.dp), style = Type.title3, color = flag.ink)
        }
    }
}

/** A place painted on the field like a yard number, then the name. */
@Composable
fun PlaceRow(place: Int, name: String, modifier: Modifier = Modifier, detail: String? = null, numberColor: Color = Palette.chalk) {
    Row(modifier, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Box(Modifier.widthIn(min = 34.dp), Alignment.Center) { Text("$place", style = Type.large, color = numberColor) }
        Column {
            Text(name, style = Type.title3)
            if (detail != null) Text(detail, style = Type.sub, color = Palette.chalk.copy(alpha = 0.85f))
        }
    }
}

@Composable
fun Divide() = HorizontalDivider(color = Palette.haze.copy(alpha = 0.25f))

/** Help and the privacy policy share one web page. */
@Composable
fun HelpLinks(modifier: Modifier = Modifier, color: Color = Palette.haze) {
    val browser = LocalUriHandler.current
    Row(modifier, Arrangement.spacedBy(24.dp)) {
        for ((title, url) in listOf("Help and Contact" to AppConfig.HELP_URL, "Privacy Policy" to AppConfig.PRIVACY_URL)) {
            Box(Modifier.heightIn(min = 48.dp).clickable(role = Role.Button) { runCatching { browser.openUri(url) } }, Alignment.Center) {
                Text(title, style = Type.sub, color = color, textDecoration = TextDecoration.Underline)
            }
        }
    }
}
