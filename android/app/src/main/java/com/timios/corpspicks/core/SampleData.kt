package com.timios.corpspicks.core

import java.time.Duration
import java.time.Instant

/**
 * Invented ensembles, events and scores, for development only.
 * Dates are relative to today, so there is always something open and something scored.
 */
object SampleData {
    private val corps = listOf(ensemble("Northern Lanterns", "Duluth, MN"),
        ensemble("Iron Harbor", "Erie, PA"),
        ensemble("Copper Canyon", "Tucson, AZ"),
        ensemble("High Meridian", "Denver, CO"),
        ensemble("River Sentinels", "Memphis, TN"),
        ensemble("Gulf Vanguard Brass", "Mobile, AL"))
    private val openCorps = listOf(ensemble("Cedar Regiment", "Eugene, OR"),
        ensemble("Harvest Guard", "Salina, KS"),
        ensemble("Blue Hollow", "Roanoke, VA"))
    private val guards = listOf(ensemble("Velvet Hour", "Columbus, OH"),
        ensemble("Paper Lantern", "Ann Arbor, MI"),
        ensemble("Field Notes", "Madison, WI"),
        ensemble("Ninth Street", "Dayton, OH"))
    private val percussion = listOf(ensemble("Westbrook HS", "Westbrook, IL"),
        ensemble("Falcon Ridge HS", "Falcon Ridge, IN"),
        ensemble("Lakeview Central HS", "Lakeview, MI"))
    private val winds = listOf(ensemble("Aether Winds", "Phoenix, AZ"),
        ensemble("Sixth Breath", "Las Vegas, NV"),
        ensemble("Open Air Project", "El Paso, TX"))

    fun events(now: Instant): List<Event> {
        fun event(id: String, circuit: Circuit, name: String, city: String, zone: String, day: Long, vararg contests: Contest) =
            Event(id, circuit, name, city, zone, now.plus(Duration.ofDays(day)),
                contests = contests.map { it.copy(locksAt = now.plus(Duration.ofDays(day))) })

        return listOf(
            event("dci-river-city", Circuit.DCI, "River City Brass Classic", "Louisville, KY", "America/Kentucky/Louisville", -6,
                contest("dci-river-city-world", "World Class", corps, 88.45, 90.125, 86.3, 88.45, 83.75, 81.2),
                contest("dci-river-city-open", "Open Class", openCorps, 71.6, 74.05, 69.9)),
            event("wgi-lakeshore", Circuit.WGI, "Lakeshore Regional", "Grand Rapids, MI", "America/Detroit", -2,
                contest("wgi-lakeshore-guard-a", "Guard · Independent A", guards, 78.9, 81.35, 76.2, 80.1),
                contest("wgi-lakeshore-perc-open", "Percussion · Scholastic Open", percussion, 84.15, 82.6, 85.05)),
            event("dci-prairie", Circuit.DCI, "Prairie Thunder", "Omaha, NE", "America/Chicago", 1,
                contest("dci-prairie-world", "World Class", corps),
                contest("dci-prairie-open", "Open Class", openCorps)),
            event("wgi-desert", Circuit.WGI, "Desert Regional", "Mesa, AZ", "America/Phoenix", 4,
                contest("wgi-desert-guard-a", "Guard · Independent A", guards),
                contest("wgi-desert-perc-open", "Percussion · Scholastic Open", percussion),
                contest("wgi-desert-winds", "Winds · Independent Open", winds)),
            event("dci-coastal", Circuit.DCI, "Coastal Showcase", "San Diego, CA", "America/Los_Angeles", 9,
                contest("dci-coastal-world", "World Class", corps)),
        )
    }

    /** Picks for the finished events, so the scoring screens have something to show. */
    val picks = listOf(
        Pick("dci-river-city-world",
            listOf("iron-harbor", "northern-lanterns", "copper-canyon", "high-meridian", "river-sentinels"),
            mapOf("iron-harbor" to 89.5, "northern-lanterns" to 88.6, "copper-canyon" to 87.0, "high-meridian" to 85.1)),
        Pick("wgi-lakeshore-guard-a", listOf("paper-lantern", "velvet-hour", "ninth-street", "field-notes"),
            mapOf("paper-lantern" to 81.0, "velvet-hour" to 80.4)),
    )

    private fun ensemble(name: String, hometown: String) = Ensemble(name.lowercase().replace(" ", "-"), name, hometown)

    private fun contest(id: String, name: String, lineup: List<Ensemble>, vararg totals: Double) =
        Contest(id, name, Instant.EPOCH, lineup, lineup.zip(totals.toList()) { group, total -> Score(group.id, total) })
}
