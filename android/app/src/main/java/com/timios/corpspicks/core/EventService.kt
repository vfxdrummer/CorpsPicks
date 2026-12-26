package com.timios.corpspicks.core

import kotlinx.serialization.json.*
import java.net.URLEncoder
import java.time.Duration
import java.time.Instant
import java.time.OffsetDateTime

interface EventService {
    suspend fun events(): List<Event>
}

class SampleEventService : EventService {
    override suspend fun events() = SampleData.events(Instant.now())
}

/** Reads published events and scores. */
class SupabaseEventService(private val http: Http) : EventService {
    override suspend fun events(): List<Event> {
        val since = Instant.now().minus(Duration.ofDays(365)).epochSecond.let(Instant::ofEpochSecond)
        val query = mapOf(
            "select" to "id,circuit,name,city,time_zone,starts_at,time_confirmed,points_multiplier," +
                "contests(id,name,locks_at,position,entries(position,score,ensembles(id,name,hometown)))",
            "published" to "is.true",
            "starts_at" to "gte.$since",
            "order" to "starts_at",
        ).entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" }
        val reply = http.send("GET", "/rest/v1/events?$query", null, null)
        return try {
            decode(reply)
        } catch (error: IllegalArgumentException) {
            throw ServerError(200, "Events couldn't be loaded. Try again in a moment.")
        }
    }

    companion object {
        /**
         * An event this version can't read, such as a new circuit, is skipped
         * so it doesn't take the whole schedule down with it.
         */
        fun decode(json: String): List<Event> =
            Json.parseToJsonElement(json).jsonArray.mapNotNull { runCatching { event(it.obj) }.getOrNull() }

        private fun event(json: JsonObject) = Event(
            id = json.text("id"),
            circuit = requireNotNull(Circuit.of(json.text("circuit"))),
            name = json.text("name"),
            city = json.text("city"),
            timeZoneId = json.text("time_zone"),
            startsAt = date(json.text("starts_at")),
            timeConfirmed = json.flag("time_confirmed"),
            pointsMultiplier = json.int("points_multiplier"),
            contests = json.list("contests").map { it.obj }.sortedBy { it.int("position") }.map(::contest),
        )

        private fun contest(json: JsonObject): Contest {
            val entries = json.list("entries").map { it.obj }.sortedBy { it.int("position") }
            return Contest(
                id = json.text("id"),
                name = json.text("name"),
                locksAt = date(json.text("locks_at")),
                lineup = entries.map { entry ->
                    val group = entry.getValue("ensembles").obj
                    Ensemble(group.text("id"), group.text("name"), group.text("hometown"))
                },
                scores = entries.mapNotNull { entry ->
                    entry.getValue("score").jsonPrimitive.doubleOrNull?.let { Score(entry.getValue("ensembles").obj.text("id"), it) }
                },
            )
        }

        private fun date(text: String): Instant = OffsetDateTime.parse(text).toInstant()
    }
}
