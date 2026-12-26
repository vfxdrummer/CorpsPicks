package com.timios.corpspicks.ui

import android.text.format.DateFormat
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.timios.corpspicks.R
import com.timios.corpspicks.core.*
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

/** Formats the start in the venue's own time zone. `skeleton` lists the parts, and Android puts them in local order. */
fun Event.text(skeleton: String): String = startsAt.text(skeleton, zone)

fun Instant.text(skeleton: String, zone: java.time.ZoneId = java.time.ZoneId.systemDefault()): String =
    DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(Locale.getDefault(), skeleton), Locale.getDefault()).format(atZone(zone))

/** "Today", "Tomorrow" or "183 days", counted on the venue's calendar. */
fun Event.countdown(now: Instant = Instant.now()): String {
    val days = ChronoUnit.DAYS.between(now.atZone(zone).toLocalDate(), startsAt.atZone(zone).toLocalDate())
    return when {
        days < 0 -> "Awaiting scores"
        days == 0L -> "Today"
        days == 1L -> "Tomorrow"
        else -> "$days days"
    }
}

fun score(value: Double) = String.format(Locale.getDefault(), "%.3f", value)

/** Shared by the Events and Scores tabs. Null means all circuits. */
private val circuitFilter = mutableStateOf<Circuit?>(null)

@Composable
fun EventListScreen(isUpcoming: Boolean, go: Go) {
    val stores = LocalStores.current
    val schedule = schedule()
    val picks = savedPicks()
    // Ignores a choice that has no events, or the list would look empty.
    val circuit = circuitFilter.value?.takeIf { it in schedule.circuits }
    val events = if (isUpcoming) schedule.upcoming(circuit) else schedule.scored(circuit)
    val next = events.firstOrNull().takeIf { isUpcoming }
    val months = events.withIndex().drop(if (next == null) 0 else 1).groupBy { it.value.text("MMMMy") }

    Screen(if (isUpcoming) "Corps Picks" else "Scores", isHome = true, onRefresh = { stores.events.load() }, actions = {
        if (schedule.circuits.size > 1) CircuitMenu(schedule.circuits, circuit)
        if (isUpcoming) RulesButton(go)
    }, overlay = {
        if (events.isEmpty() && schedule.error == null) {
            if (schedule.isLoading || schedule.events.isEmpty() && isUpcoming) CircularProgressIndicator(Modifier.align(Alignment.Center))
            else EmptyMessage(if (isUpcoming) "No Upcoming Events" else "No Scores Yet",
                if (isUpcoming) "New shows appear here when they're announced." else "Scores appear here after the first show.",
                Icons.Default.DateRange)
        }
    }) {
        if (next != null) item(next.id) { NextUpCard(next) { go.event(next.id) } }
        if (schedule.error != null) item("error") {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Notice(schedule.error)
                BigButton("Try Again") { stores.events.load() }
            }
        }
        for ((month, rows) in months) {
            item(month) { SectionTitle(month) }
            items(rows.size, { rows[it].value.id }) { EventCard(rows[it].value, Flag.turn(rows[it].index), picks) { go.event(rows[it].value.id) } }
        }
    }
}

@Composable
private fun CircuitMenu(circuits: List<Circuit>, selected: Circuit?) {
    var isOpen by remember { mutableStateOf(false) }
    Box {
        TextButton({ isOpen = true }) {
            Text(selected?.shortName ?: "All Shows")
            Icon(Icons.Default.ArrowDropDown, null)
        }
        DropdownMenu(isOpen, { isOpen = false }) {
            for (circuit in listOf(null) + circuits) DropdownMenuItem({ Text(circuit?.shortName ?: "All Shows") },
                { circuitFilter.value = circuit; isOpen = false })
        }
    }
}

@Composable
private fun NextUpCard(event: Event, onClick: () -> Unit) {
    CardButton(onClick, Modifier.fillMaxWidth(), radius = 18.dp, fill = Palette.chalk) {
        Column {
            Box(Modifier.fillMaxWidth().height(200.dp)) {
                DrillField(event.circuit, Modifier.matchParentSize())
                if (event.circuit == Circuit.WGI) Row(Modifier.align(Alignment.Center), Arrangement.spacedBy(14.dp)) {
                    for (badge in listOf(R.drawable.badge_guard, R.drawable.badge_percussion, R.drawable.badge_winds))
                        Image(painterResource(badge), null, Modifier.size(100.dp))
                } else Image(painterResource(R.drawable.figures), null, Modifier.align(Alignment.BottomStart).height(172.dp))
            }
            Column(Modifier.padding(16.dp), Arrangement.spacedBy(6.dp)) {
                Text(event.name, style = Type.large, color = Palette.night)
                if (event.isDouble) DoublePointsTag()
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("${event.text("EEEEMMMd")}, ${event.city}", Modifier.weight(1f), Palette.night, style = Type.sub.copy(fontWeight = FontWeight.Medium))
                    Text(event.countdown(), color = Palette.night, style = Type.title2)
                }
            }
        }
    }
}

@Composable
private fun EventCard(event: Event, flag: Flag, picks: SavedPicks, onClick: () -> Unit) {
    val scored = event.contests.firstOrNull { it.scores.isNotEmpty() }
    val picked = event.contests.count { it.id in picks.picks }
    val status = when {
        scored != null -> Scoring.standings(scored).first().let { "${scored.nameOf(it.ensembleId)}, ${score(it.total)}" }
        picked > 0 -> "$picked of ${event.contests.size} picked"
        else -> null
    }
    CardButton(onClick, Modifier.fillMaxWidth()) {
        Row(Modifier.height(IntrinsicSize.Min).heightIn(min = 78.dp)) {
            Column(Modifier.widthIn(min = 80.dp).fillMaxHeight().clip(Silk).background(flag.fill).padding(end = 12.dp),
                Arrangement.Center, Alignment.CenterHorizontally) {
                Text(event.text("EEE"), color = flag.ink, style = Type.sub.copy(fontWeight = FontWeight.Bold))
                Text(event.text("d"), color = flag.ink, style = Type.large)
            }
            Column(Modifier.weight(1f).align(Alignment.CenterVertically).padding(12.dp), Arrangement.spacedBy(2.dp)) {
                Text(event.name, style = Type.title3)
                Dim(event.city)
                if (event.isDouble) DoublePointsTag()
                if (status != null) Text(status, color = Palette.leaf, style = Type.subBold)
            }
        }
    }
}

@Composable
fun EventScreen(id: String, go: Go) {
    val stores = LocalStores.current
    val event = schedule().event(id)
    val picks = savedPicks()
    Screen("", go, onRefresh = { stores.events.load() }) {
        if (event == null) { item { Loading() }; return@Screen }
        item {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(event.name, Modifier.semantics { heading() }, style = Type.large)
                Text(event.city, style = Type.headline)
                Text(event.text("EEEEMMMMd"))
                // Shown in the venue's time zone, with the zone named.
                Dim(if (event.timeConfirmed) event.text("jmz") else "Start time not announced", style = Type.body)
                if (event.isDouble) Box(Modifier.padding(top = 8.dp)) { DoublePointsTag() }
            }
        }
        if (event.contests.isEmpty()) item { Notice("There's nothing to pick here yet. Check back closer to the show.", Icons.Default.DateRange) }
        event.disciplines.forEachIndexed { group, discipline ->
            if (discipline.name != null) item(discipline.name) { DisciplineTitle(discipline.name) }
            items(discipline.contests.size, { discipline.contests[it].id }) {
                // WGI cards share a color within a discipline. DCI has few classes, so each gets its own.
                ContestCard(discipline.contests[it], Flag.turn(if (discipline.name == null) it else group), picks) { go.contest(discipline.contests[it].id) }
            }
        }
    }
}

@Composable
private fun DisciplineTitle(name: String) {
    val badge = mapOf("Guard" to R.drawable.badge_guard, "Percussion" to R.drawable.badge_percussion, "Winds" to R.drawable.badge_winds)[name]
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        if (badge != null) Image(painterResource(badge), null, Modifier.size(52.dp))
        SectionTitle(name)
    }
}

@Composable
private fun ContestCard(contest: Contest, flag: Flag, picks: SavedPicks, onClick: () -> Unit) {
    val pick = picks.picks[contest.id]
    val summary = when (contest.status()) {
        ContestStatus.SCORED -> pick?.let { Scoring.score(it, contest) }?.let { plural(it.points, "point") } ?: "Scores in"
        ContestStatus.LOCKED -> "Locked"
        ContestStatus.OPEN -> when {
            pick != null -> "${pick.ranking.size} of ${contest.pickCount} picked"
            contest.lineup.isEmpty() -> "Lineup soon"
            else -> "Make picks"
        }
    }
    CardButton(onClick, Modifier.fillMaxWidth(), radius = 14.dp, fill = flag.fill) {
        Row(Modifier.padding(16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(contest.className, color = flag.ink, style = Type.title)
                Text(plural(contest.lineup.size, "group"), color = flag.ink, style = Type.sub)
            }
            Text(summary, color = flag.ink, style = Type.headline)
            Icon(Icons.AutoMirrored.Default.KeyboardArrowRight, null, tint = flag.ink)
        }
    }
}
