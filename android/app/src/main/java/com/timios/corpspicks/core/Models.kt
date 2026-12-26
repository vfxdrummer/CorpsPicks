package com.timios.corpspicks.core

import java.time.Instant
import java.time.ZoneId

/** The organization that runs an event. */
enum class Circuit(val key: String) {
    DCI("dci"), WGI("wgi");

    val shortName get() = name

    companion object {
        fun of(key: String?) = entries.firstOrNull { it.key == key }
    }
}

/** A corps, guard, percussion ensemble or winds group. */
data class Ensemble(val id: String, val name: String, val hometown: String)

data class Event(
    val id: String,
    val circuit: Circuit,
    val name: String,
    val city: String,
    val timeZoneId: String,
    val startsAt: Instant,
    /** False when only the date is known, so the app doesn't show a made-up time. */
    val timeConfirmed: Boolean = true,
    /** 2 for championship events, which count double in standings and competition results. */
    val pointsMultiplier: Int = 1,
    val contests: List<Contest>,
) {
    val zone: ZoneId get() = runCatching { ZoneId.of(timeZoneId) }.getOrElse { ZoneId.systemDefault() }
    val isFullyScored get() = contests.isNotEmpty() && contests.all { it.scores.isNotEmpty() }
    val isDouble get() = pointsMultiplier > 1
    val hasScores get() = contests.any { it.scores.isNotEmpty() }

    /** Contests that share a discipline, in the order each first appears. DCI has one group with no name. */
    val disciplines: List<Discipline>
        get() = contests.groupBy { it.disciplineName }.map { Discipline(it.key, it.value) }
}

data class Discipline(val name: String?, val contests: List<Contest>)

/**
 * One judged class within an event, such as World Class or Independent A guard.
 * Picks are always made for a contest, never for a whole event.
 */
data class Contest(
    val id: String,
    val name: String,
    val locksAt: Instant,
    val lineup: List<Ensemble>,
    /** Empty until scores are released. */
    val scores: List<Score> = emptyList(),
) {
    /** "Guard" in "Guard · Independent A". Null when the name has no discipline. */
    val disciplineName: String? get() = if (SEPARATOR in name) name.substringBefore(SEPARATOR) else null

    /** The name without its discipline. */
    val className: String get() = name.substringAfter(SEPARATOR)

    /** Big WGI classes can have dozens of entries, so only the top few are picked. */
    val pickCount: Int get() = minOf(MAXIMUM_PICKS, lineup.size)

    fun ensemble(id: String) = lineup.firstOrNull { it.id == id }
    fun nameOf(id: String) = ensemble(id)?.name ?: id

    fun status(now: Instant = Instant.now()) = when {
        scores.isNotEmpty() -> ContestStatus.SCORED
        now < locksAt -> ContestStatus.OPEN
        else -> ContestStatus.LOCKED
    }

    companion object {
        const val MAXIMUM_PICKS = 5
        private const val SEPARATOR = " · "
    }
}

enum class ContestStatus { OPEN, LOCKED, SCORED }

data class Score(val ensembleId: String, val total: Double)

data class Pick(
    val contestId: String,
    /** First place first. */
    val ranking: List<String>,
    /** Predicted scores. Optional for each ensemble. */
    val scores: Map<String, Double> = emptyMap(),
) {
    /** True when a lower-placed pick was given a higher score than one above it. */
    val scoresContradictRanking: Boolean
        get() = ranking.mapNotNull { scores[it] }.zipWithNext().any { (above, below) -> above < below }

    /** Reorders the scored picks among the spots they already hold, highest first. */
    fun sortedByScore(): Pick {
        val spots = ranking.indices.filter { ranking[it] in scores }
        val sorted = spots.map { ranking[it] }.sortedByDescending { scores.getValue(it) }
        val result = ranking.toMutableList()
        spots.zip(sorted).forEach { (spot, id) -> result[spot] = id }
        return copy(ranking = result)
    }
}
