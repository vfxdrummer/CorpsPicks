package com.timios.corpspicks.core

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

data class Spot(val x: Double, val y: Double)

/** Marching formations for the animated field. Spots are 0..1 across and 0..1 deep. */
enum class Formation {
    BLOCK, ARCS, DIAMOND, WAVE, STAR;

    val spots: List<Spot> by lazy { List(PERFORMERS, ::spot) }

    private fun spot(i: Int): Spot = when (this) {
        BLOCK -> Spot(0.17 + i % 12 * 0.06, 0.22 + i / 12 * 0.14)
        ARCS -> {
            val angle = PI * (0.08 + i % 20 / 19.0 * 0.84)
            val radius = 0.24 + i / 20 * 0.1
            Spot(0.5 - cos(angle) * radius, 0.95 - sin(angle) * radius * 1.75)
        }
        DIAMOND -> {
            val ring = i % 3 + 1
            val side = i / 3 / 20.0 * 4
            val corners = listOf(0.0 to -1.0, 1.0 to 0.0, 0.0 to 1.0, -1.0 to 0.0, 0.0 to -1.0)
            val (x, y) = between(corners[side.toInt()], corners[side.toInt() + 1], side % 1)
            Spot(0.5 + x * 0.13 * ring, 0.5 + y * 0.14 * ring)
        }
        WAVE -> {
            val along = i / 3 / 19.0
            Spot(0.08 + along * 0.84, 0.3 + i % 3 * 0.2 + sin(along * PI * 3) * 0.12)
        }
        STAR -> {
            val turn = i.toDouble() / PERFORMERS * 10
            fun vertex(n: Int): Pair<Double, Double> {
                val radius = if (n % 2 == 0) 1.0 else 0.42
                val angle = n * PI / 5 - PI / 2
                return cos(angle) * radius to sin(angle) * radius
            }
            val (x, y) = between(vertex(turn.toInt()), vertex(turn.toInt() + 1), turn % 1)
            Spot(0.5 + x * 0.34, 0.54 + y * 0.44)
        }
    }

    companion object {
        const val PERFORMERS = 60
        private const val HOLD = 2.5
        private const val MOVE = 4.0

        private fun between(a: Pair<Double, Double>, b: Pair<Double, Double>, step: Double) =
            a.first + (b.first - a.first) * step to a.second + (b.second - a.second) * step

        /** Where everyone stands at a moment: hold a set, then march to the next one. */
        fun positions(seconds: Double): List<Spot> {
            val cycle = maxOf(0.0, seconds) / (HOLD + MOVE)
            val index = (cycle % entries.size).toInt()
            val raw = maxOf(0.0, cycle % 1 * (HOLD + MOVE) - HOLD) / MOVE
            val progress = raw * raw * (3 - 2 * raw)
            return entries[index].spots.zip(entries[(index + 1) % entries.size].spots) { from, to ->
                Spot(from.x + (to.x - from.x) * progress, from.y + (to.y - from.y) * progress)
            }
        }
    }
}
