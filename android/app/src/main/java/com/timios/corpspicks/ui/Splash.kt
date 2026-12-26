package com.timios.corpspicks.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.unit.dp
import com.timios.corpspicks.R
import com.timios.corpspicks.core.Formation
import kotlinx.coroutines.delay
import kotlin.math.exp
import kotlin.math.pow
import kotlin.math.sin

/** Seconds from the start. */
private const val LAND = 0.85
private const val TITLE = 1.0
private const val SWEEP = 1.75
private const val END = 2.55

private fun ease(x: Double) = x.coerceIn(0.0, 1.0).let { it * it * (3 - 2 * it) }
private fun easeOut(x: Double) = 1 - (1 - x.coerceIn(0.0, 1.0)).pow(3)
private fun fade(x: Double) = x.coerceIn(0.0, 1.0).toFloat()

/** The opening: performers march in and form the shield, it lands, then three flags sweep the app into view. */
@Composable
fun Splash(onFinish: () -> Unit) {
    val isStill = reduceMotion()
    val haptics = LocalHapticFeedback.current
    val finish by rememberUpdatedState(onFinish)
    var time by remember { mutableDoubleStateOf(0.0) }

    LaunchedEffect(Unit) {
        if (isStill) {
            delay(1000)
        } else {
            var last = withFrameNanos { it }
            while (time < END) {
                val before = time
                // A slow frame while the app starts up pauses the opening rather than skipping part of it.
                withFrameNanos { time += minOf((it - last) / 1e9, 0.05); last = it }
                if (before < LAND && time >= LAND) haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            }
        }
        finish()
    }
    BoxWithConstraints(
        Modifier.fillMaxSize().pointerInput(Unit) { detectTapGestures { finish() } }
            .clearAndSetSemantics { contentDescription = "Corps Picks"; onClick("Skip") { finish(); true } },
        Alignment.Center,
    ) {
        SplashFrame(if (isStill) 1.5 else time, minOf(maxWidth * 0.62f, 320.dp).value, isStill)
    }
}

/** One moment of the opening. */
@Composable
fun SplashFrame(time: Double, shieldDp: Float, isStill: Boolean = false) {
    val shield = shieldDp.dp
    Box(Modifier.fillMaxSize(), Alignment.Center) {
        // Once the flags cover the screen, the app is behind them.
        if (time < (SWEEP + END) / 2) {
            val landed = time - LAND
            Canvas(Modifier.fillMaxSize().background(Palette.night)) {
                drawRect(Brush.radialGradient(listOf(Palette.blue.copy(alpha = 0.55f), Color.Transparent), radius = shield.toPx() * 1.2f),
                    alpha = fade(time / 0.4))
                if (!isStill) drawPerformers(time, shield.toPx())
            }
            Image(painterResource(R.drawable.logo), null, Modifier.size(shield).graphicsLayer {
                // Drops in from close up, then rings slightly.
                val ring = maxOf(0.0, landed)
                val scale = if (isStill) 1.0 else 1 + 0.9 * (1 - easeOut(landed / 0.16)) + 0.05 * exp(-ring * 7) * sin(ring * 30)
                scaleX = scale.toFloat(); scaleY = scale.toFloat()
                alpha = fade(landed / 0.06)
            })
            Text("CORPS PICKS", Modifier.offset(y = shield * 0.72f).graphicsLayer {
                val scale = (1 + 0.5 * (1 - easeOut((time - TITLE) / 0.2))).toFloat()
                scaleX = scale; scaleY = scale
                alpha = fade((time - TITLE) / 0.1)
            }, color = Palette.chalk, style = poster(54), softWrap = false)
            if (landed >= 0 && !isStill) Box(Modifier.fillMaxSize().background(Color.White.copy(alpha = fade(0.5 * (1 - landed / 0.3)))))
        }
        if (!isStill) Canvas(Modifier.fillMaxSize()) { drawFlags(time) }
    }
}

private fun DrawScope.drawPerformers(time: Double, shield: Float) {
    val landed = time - LAND
    val opacity = if (landed < 0) 1f else fade(1 - landed / 0.8)
    if (opacity == 0f) return
    val origin = Offset((size.width - shield) / 2, (size.height - shield) / 2)
    shieldSpots.forEachIndexed { index, spot ->
        var x = origin.x + spot.x * shield
        var y = origin.y + spot.y * shield
        if (landed < 0) {
            // Enters from above or below the screen, scattered across it.
            val fromX = ((index * 0.618 % 1) * 1.4 - 0.2).toFloat() * size.width
            val depth = index * 0.377 % 1 * 0.35
            val fromY = (if (index % 2 == 0) -0.05 - depth else 1.05 + depth).toFloat() * size.height
            val progress = ease((time - index % 12 * 0.015) / (LAND - 0.2)).toFloat()
            x = fromX + (x - fromX) * progress
            y = fromY + (y - fromY) * progress
        } else {
            // The landing knocks everyone outward.
            val push = easeOut(landed / 0.8).toFloat() * 1.4f * shield
            x += (spot.x - 0.5f) * push
            y += (spot.y - 0.5f) * push
        }
        drawCircle(Flag.turn(index).fill, shield * 0.021f, Offset(x, y), opacity)
    }
}

private fun DrawScope.drawFlags(time: Double) {
    val progress = ((time - SWEEP) / (END - SWEEP)).toFloat()
    if (progress !in 0f..1f) return
    val lean = size.height * 0.2f
    // Three flags together are wider than the screen, so they hide it completely halfway through.
    val width = (size.width + lean) * 0.45f
    val left = -(width * 3 + lean) + progress * (width * 3 + lean + size.width + lean)
    listOf(Palette.red, Palette.chalk, Palette.blue).forEachIndexed { index, color ->
        val x = left + index * width
        drawPath(Path().apply {
            moveTo(x + lean, 0f)
            lineTo(x + lean + width + 1, 0f)
            lineTo(x + width + 1, size.height)
            lineTo(x, size.height)
            close()
        }, color)
    }
}

/** Evenly spaced around the edge of the shield, 0..1 in both directions. */
private val shieldSpots: List<Offset> by lazy {
    val outline = Path().apply {
        moveTo(500f, 14f)
        lineTo(888f, 112f)
        quadraticTo(912f, 118f, 915f, 144f)
        lineTo(962f, 560f)
        quadraticTo(965f, 590f, 948f, 616f)
        quadraticTo(800f, 850f, 526f, 982f)
        quadraticTo(500f, 994f, 474f, 982f)
        quadraticTo(200f, 850f, 52f, 616f)
        quadraticTo(35f, 590f, 38f, 560f)
        lineTo(85f, 144f)
        quadraticTo(88f, 118f, 112f, 112f)
        close()
    }
    val measure = PathMeasure().apply { setPath(outline, false) }
    List(Formation.PERFORMERS) { measure.getPosition(measure.length * (it + 0.5f) / Formation.PERFORMERS) / 1000f }
}
