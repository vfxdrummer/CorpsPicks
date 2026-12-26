package com.timios.corpspicks.core

import kotlin.math.abs
import kotlin.math.roundToLong

data class Standing(
    val ensembleId: String,
    val total: Double,
    /** Tied ensembles share a place, and the next place is skipped: 1, 2, 2, 4. */
    val place: Int,
    /** Every position the tie covers. Two ensembles tied for second cover 2..3. */
    val positions: IntRange,
)

data class ScoredPick(
    val lines: List<Line>,
    val points: Int,
    val maximumPoints: Int,
    /** How far the score given to the first-place pick was from the winning score. Lower wins a tie. */
    val tiebreakerError: Double?,
) {
    data class Line(
        val ensembleId: String,
        val predictedPlace: Int,
        /** Null when the ensemble has no score, for example after a withdrawal. */
        val actualPlace: Int?,
        val predictedScore: Double?,
        /** For the place, including the winner bonus. */
        val placePoints: Int,
        /** For how close the predicted score was. */
        val scorePoints: Int,
    ) {
        val points get() = placePoints + scorePoints
    }

    /** Null below the bronze mark. */
    val medal: Medal?
        get() = if (maximumPoints <= 0) null else Medal.entries.firstOrNull { points.toDouble() / maximumPoints >= it.threshold }
}

/** Awarded for each contest by share of the possible points. */
enum class Medal(val threshold: Double) {
    GOLD(0.8), SILVER(0.6), BRONZE(0.4);

    val label get() = name.lowercase()
}

/** Must match ios/CorpsPicks/Core/Scoring.swift and private.pick_points in the database. */
object Scoring {
    const val EXACT_POINTS = 10
    const val OFF_BY_ONE_POINTS = 5
    const val WINNER_BONUS = 5

    /** Points for a predicted score, closest first. `within` is the largest miss that counts. */
    data class Tier(val within: Double, val points: Int)
    val scoreTiers = listOf(Tier(0.5, 5), Tier(1.0, 3), Tier(2.0, 1))

    /** Compares in thousandths, so floating point noise can't break a tie or move half a point. */
    private fun thousandths(value: Double) = (value * 1000).roundToLong()

    fun scorePoints(predicted: Double, actual: Double): Int {
        val miss = thousandths(abs(predicted - actual))
        return scoreTiers.firstOrNull { miss <= thousandths(it.within) }?.points ?: 0
    }

    fun standings(contest: Contest): List<Standing> {
        val counts = contest.scores.groupingBy { thousandths(it.total) }.eachCount()
        return contest.scores
            .sortedWith(compareByDescending<Score> { thousandths(it.total) }.thenBy { it.ensembleId })
            .map { score ->
                val key = thousandths(score.total)
                val place = 1 + contest.scores.count { thousandths(it.total) > key }
                Standing(score.ensembleId, score.total, place, place until place + counts.getValue(key))
            }
    }

    /** Null until the contest has scores. */
    fun score(pick: Pick, contest: Contest): ScoredPick? {
        val standings = standings(contest)
        val winner = standings.firstOrNull() ?: return null
        val lines = pick.ranking.take(contest.pickCount).mapIndexed { index, id ->
            val standing = standings.firstOrNull { it.ensembleId == id }
            val guess = pick.scores[id]
            ScoredPick.Line(
                ensembleId = id,
                predictedPlace = index + 1,
                actualPlace = standing?.place,
                predictedScore = guess,
                placePoints = standing?.let { placePoints(index + 1, it.positions) } ?: 0,
                scorePoints = if (standing != null && guess != null) scorePoints(guess, standing.total) else 0,
            )
        }
        return ScoredPick(
            lines = lines,
            points = lines.sumOf { it.points },
            maximumPoints = contest.pickCount * (EXACT_POINTS + scoreTiers.first().points) + WINNER_BONUS,
            tiebreakerError = pick.ranking.firstOrNull()?.let { pick.scores[it] }?.let { abs(it - winner.total) },
        )
    }

    private fun placePoints(predicted: Int, actual: IntRange) = when {
        predicted in actual -> EXACT_POINTS + if (predicted == 1) WINNER_BONUS else 0
        predicted == actual.first - 1 || predicted == actual.last + 1 -> OFF_BY_ONE_POINTS
        else -> 0
    }
}
