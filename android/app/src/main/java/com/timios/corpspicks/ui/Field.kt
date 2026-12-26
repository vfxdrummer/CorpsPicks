package com.timios.corpspicks.ui

import android.provider.Settings
import androidx.compose.foundation.Canvas
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.timios.corpspicks.core.Circuit
import com.timios.corpspicks.core.Formation
import com.timios.corpspicks.core.Spot
import kotlin.math.pow

/** True when the player has turned off animations in Android's settings. */
@Composable
fun reduceMotion(): Boolean {
    val resolver = LocalContext.current.contentResolver
    return remember { Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

/** The performance surface seen from the press box, with a group moving from set to set. */
@Composable
fun DrillField(circuit: Circuit, modifier: Modifier = Modifier) {
    val isStill = reduceMotion()
    val time by produceState(0.0, isStill) {
        val start = withFrameNanos { it }
        while (!isStill) withFrameNanos { value = (it - start) / 1e9 }
    }
    Canvas(modifier.clipToBounds()) {
        drawRect(Brush.verticalGradient(listOf(circuit.surfaceDark, circuit.surface)))
        if (circuit == Circuit.WGI) drawFloor() else drawYardLines()
        Formation.positions(time).forEachIndexed { index, spot ->
            val center = place(spot.x, spot.y)
            val radius = (2.2 + 2.4 * spot.y).dp.toPx()
            drawOval(Color.Black.copy(alpha = 0.3f), Offset(center.x - radius, center.y + radius * 0.5f), Size(radius * 2, radius))
            drawCircle(Flag.turn(index).fill, radius, center)
        }
    }
}

private fun DrawScope.place(x: Double, y: Double): Offset {
    val spread = 0.72 + 0.62 * y
    return Offset((size.width * (0.5 + (x - 0.5) * spread)).toFloat(), (size.height * (0.06 + 0.94 * y.pow(1.25))).toFloat())
}

private fun DrawScope.drawYardLines() {
    val width = 1.5.dp.toPx()
    for (yard in 0..12) {
        val x = yard / 12.0 * 1.4 - 0.2
        drawLine(Palette.chalk.copy(alpha = 0.28f), place(x, 0.0), place(x, 1.0), width)
    }
    for (hash in listOf(0.36, 0.68)) for (mark in 0..48) {
        val x = mark / 48.0 * 1.4 - 0.2
        drawLine(Palette.chalk.copy(alpha = 0.35f), place(x - 0.006, hash), place(x + 0.006, hash), width)
    }
}

/** Nested panels, like a painted floor tarp. */
private fun DrawScope.drawFloor() {
    for ((low, color) in listOf(0.06 to 0xFF7A55CF, 0.18 to 0xFFB04FA8, 0.3 to 0xFFE8668A)) {
        val high = 1 - low
        val corners = listOf(Spot(0.5, low), Spot(high, 0.5), Spot(0.5, high), Spot(low, 0.5)).map { place(it.x, it.y) }
        drawPath(Path().apply {
            moveTo(corners[0].x, corners[0].y)
            corners.drop(1).forEach { lineTo(it.x, it.y) }
            close()
        }, Color(color).copy(alpha = 0.75f))
    }
}

/** One stripe of the surface, with hash marks when it's a football field. */
fun Modifier.turfStripe(index: Int, circuit: Circuit) = drawBehind {
    drawRect(if (index % 2 == 0) circuit.surface else circuit.surfaceDark)
    val line = 2.dp.toPx()
    drawRect(Palette.chalk.copy(alpha = 0.55f), Offset(0f, size.height - line), Size(size.width, line))
    if (circuit == Circuit.DCI) for (mark in 1..4) {
        val length = 10.dp.toPx()
        drawRect(Palette.chalk.copy(alpha = 0.4f), Offset(size.width - length, size.height * mark / 5), Size(length, line))
    }
}
