package com.timios.corpspicks.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircle
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.timios.corpspicks.core.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToInt

@Composable
fun ContestScreen(id: String, go: Go) {
    val stores = LocalStores.current
    val schedule = schedule()
    val contest = schedule.contest(id)
    val pick = savedPicks().picks[id]
    // Re-checks the clock so the editor closes when picks lock.
    val now by produceState(Instant.now()) { while (true) { delay(15_000); value = Instant.now() } }
    if (contest == null) { Screen("", go) { item { Loading() } }; return }

    val circuit = schedule.events.first { event -> event.contests.any { it.id == id } }.circuit
    CompositionLocalProvider(LocalCircuit provides circuit) {
        val editor = remember(id) { PickEditor(contest, pick) }
        val error = savedPicks().error
        // Saved here, not in the list, so scrolling can't interrupt it. Opening a pick isn't a change.
        var saved by remember(editor) { mutableStateOf(editor.pick) }
        LaunchedEffect(editor.pick) {
            if (editor.pick != saved) {
                saved = editor.pick
                stores.picks.save(saved, contest)
            }
        }
        Screen(contest.name, go, actions = { RulesButton(go) }, onRefresh = { stores.events.load() }, spacing = 0) {
            when (contest.status(now)) {
                ContestStatus.OPEN -> editor(editor, contest, error)
                ContestStatus.LOCKED -> {
                    item { Box(Modifier.padding(bottom = 16.dp)) { Notice("Picks are locked. Scores aren't in yet.", Icons.Default.Lock) } }
                    itemsOf(pick?.ranking.orEmpty()) { index, group ->
                        PlaceRow(index + 1, contest.nameOf(group), Modifier.fillMaxWidth().turfStripe(index, circuit).padding(16.dp, 8.dp))
                    }
                }
                ContestStatus.SCORED -> results(contest, pick)
            }
        }
    }
}

private fun <T> LazyListScope.itemsOf(list: List<T>, row: @Composable (Int, T) -> Unit) = items(list.size) { row(it, list[it]) }

// ---------------------------------------------------------------- choosing

/** What's on screen while picking. Every change is saved as it's made, so there's no Save button to forget. */
class PickEditor(contest: Contest, saved: Pick?) {
    /** Leaves out anyone who has dropped from the lineup since the pick was made. */
    var ranking by mutableStateOf(saved?.ranking.orEmpty().filter { contest.ensemble(it) != null })
        private set
    /** What's typed in each score field. */
    var texts by mutableStateOf(saved?.scores.orEmpty().mapValues { it.value.toBigDecimal().stripTrailingZeros().toPlainString() })
        private set
    var focused by mutableStateOf<String?>(null)
    private val contestId = contest.id
    private val limit = contest.pickCount

    val isFull get() = ranking.size >= limit
    val hasImpossibleScore get() = ranking.any { !texts[it].isNullOrBlank() && score(it) == null }
    val pick get() = Pick(contestId, ranking, ranking.mapNotNull { id -> score(id)?.let { id to it } }.toMap())

    /** Null when the field is empty or isn't a possible score. */
    private fun score(id: String) = texts[id]?.replace(',', '.')?.toDoubleOrNull()?.takeIf { it in 0.0..100.0 }

    fun add(id: String) { if (!isFull && id !in ranking) ranking = ranking + id }
    fun remove(id: String) { ranking = ranking - id }
    fun type(id: String, text: String) {
        if (text.length <= 7 && text.all { it.isDigit() || it == '.' || it == ',' }) texts = texts + (id to text)
    }
    fun move(from: Int, to: Int) {
        if (from == to || to !in ranking.indices) return
        ranking = ranking.toMutableList().apply { add(to, removeAt(from)) }
    }
    fun sort() { ranking = pick.sortedByScore().ranking }
}

private fun LazyListScope.editor(editor: PickEditor, contest: Contest, error: String?) {
    item("title") { SectionTitle("Your top ${contest.pickCount}", Modifier.padding(bottom = 8.dp)) }
    item("picked") {
        PickedRows(editor, contest)
    }
    item("notes") {
        Column(Modifier.padding(vertical = 12.dp), Arrangement.spacedBy(10.dp)) {
            if (editor.hasImpossibleScore) Dim("Scores go from 0 to 100.", color = Palette.flare)
            else if (editor.pick.scoresContradictRanking && editor.focused == null) {
                Dim("Your scores don't match your order.", color = Palette.flare)
                TextButton(editor::sort, contentPadding = PaddingValues(0.dp)) { Text("Sort by score") }
            }
            Dim("Exact place ${Scoring.EXACT_POINTS} points, one off ${Scoring.OFF_BY_ONE_POINTS}, winner ${Scoring.WINNER_BONUS} more. " +
                "Add scores for up to ${Scoring.scoreTiers.first().points} more each.")
            Dim("Touch and hold to reorder. Picks lock ${contest.locksAt.text("yMMMd")} at ${contest.locksAt.text("jm")}, your time.")
            if (error != null) Notice(error)
        }
    }
    val remaining = contest.lineup.filter { it.id !in editor.ranking }
    if (remaining.isNotEmpty()) {
        item("add") { SectionTitle(if (editor.isFull) "Not picked" else "Tap to add", Modifier.padding(bottom = 8.dp)) }
        items(remaining.size, { remaining[it].id }) { index ->
            Box(Modifier.animateItem()) { AddRow(remaining[index], editor.isFull) { editor.add(remaining[index].id) } }
        }
    }
}

private val rowHeight = 60.dp

@Composable
private fun PickedRows(editor: PickEditor, contest: Contest) {
    val circuit = LocalCircuit.current
    val haptics = LocalHapticFeedback.current
    var dragging by remember { mutableStateOf<String?>(null) }
    var offset by remember { mutableFloatStateOf(0f) }
    Column {
        editor.ranking.forEachIndexed { index, id ->
            key(id) {
                val name = contest.nameOf(id)
                Row(
                    Modifier.fillMaxWidth().heightIn(min = rowHeight)
                        .zIndex(if (dragging == id) 1f else 0f)
                        .graphicsLayer { translationY = if (dragging == id) offset else 0f; shadowElevation = if (dragging == id) 12f else 0f }
                        .turfStripe(index, circuit)
                        .pointerInput(id) {
                            detectDragGesturesAfterLongPress(
                                onDragStart = { dragging = id; offset = 0f; haptics.performHapticFeedback(HapticFeedbackType.LongPress) },
                                onDragEnd = { dragging = null; offset = 0f },
                                onDragCancel = { dragging = null; offset = 0f },
                            ) { change, amount ->
                                change.consume()
                                offset += amount.y
                                val from = editor.ranking.indexOf(id)
                                val to = (from + (offset / size.height).roundToInt()).coerceIn(editor.ranking.indices)
                                if (to != from) {
                                    editor.move(from, to)
                                    // The row now sits in its new spot, so only the leftover distance is shown.
                                    offset -= (to - from) * size.height
                                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                }
                            }
                        }
                        .semantics {
                            customActions = listOfNotNull(
                                CustomAccessibilityAction("Move up") { editor.move(editor.ranking.indexOf(id), editor.ranking.indexOf(id) - 1); true }.takeIf { index > 0 },
                                CustomAccessibilityAction("Move down") { editor.move(editor.ranking.indexOf(id), editor.ranking.indexOf(id) + 1); true }
                                    .takeIf { index < editor.ranking.lastIndex },
                            )
                        }
                        .padding(start = 12.dp, end = 12.dp),
                    Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
                ) {
                    PlaceRow(index + 1, name, Modifier.weight(1f), numberColor = if (index == 0) Palette.brass else Palette.chalk)
                    ScoreField(editor, id, name, isLast = index == editor.ranking.lastIndex)
                    IconButton({ editor.remove(id) }, Modifier.size(44.dp)) {
                        Icon(Icons.Default.Close, "Remove $name", tint = Palette.chalk.copy(alpha = 0.85f))
                    }
                }
            }
        }
        for (index in editor.ranking.size until contest.pickCount) Box(
            Modifier.fillMaxWidth().heightIn(min = rowHeight).turfStripe(index, circuit).padding(horizontal = 12.dp), Alignment.CenterStart,
        ) {
            val isNext = index == editor.ranking.size
            PlaceRow(index + 1, if (isNext) "Pick someone below" else "Open", Modifier.alpha(if (isNext) 0.9f else 0.5f))
        }
    }
}

@Composable
private fun ScoreField(editor: PickEditor, id: String, name: String, isLast: Boolean) {
    val focus = LocalFocusManager.current
    val text = editor.texts[id].orEmpty()
    BasicTextField(
        text, { editor.type(id, it) },
        Modifier.width(84.dp).clip(RoundedCornerShape(8.dp)).background(Palette.night.copy(alpha = 0.45f))
            .onFocusChanged { if (it.isFocused) editor.focused = id else if (editor.focused == id) editor.focused = null }
            .semantics { contentDescription = "Score for $name" }
            .padding(horizontal = 10.dp, vertical = 9.dp),
        textStyle = Type.title3.copy(color = Color.White, textAlign = TextAlign.End),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = if (isLast) ImeAction.Done else ImeAction.Next),
        keyboardActions = KeyboardActions(onNext = { focus.moveFocus(FocusDirection.Next) }, onDone = { focus.clearFocus() }),
        singleLine = true,
        cursorBrush = SolidColor(Palette.brass),
        decorationBox = { field ->
            Box(contentAlignment = Alignment.CenterEnd) {
                if (text.isEmpty()) Text("Score", style = Type.title3, color = Palette.chalk.copy(alpha = 0.6f))
                field()
            }
        },
    )
}

@Composable
private fun AddRow(group: Ensemble, isFull: Boolean, onClick: () -> Unit) {
    CardButton(onClick, Modifier.fillMaxWidth(), !isFull, 0.dp) {
        Row(Modifier.alpha(if (isFull) 0.6f else 1f).padding(16.dp, 10.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(group.name, style = Type.title3)
                if (group.hometown.isNotEmpty()) Dim(group.hometown)
            }
            if (!isFull) Icon(Icons.Default.AddCircle, null, tint = Palette.leaf)
        }
        Box(Modifier.align(Alignment.BottomCenter)) { Divide() }
    }
}

// ---------------------------------------------------------------- results

private fun LazyListScope.results(contest: Contest, pick: Pick?) {
    val standings = Scoring.standings(contest)
    val scored = pick?.let { Scoring.score(it, contest) }
    if (scored != null) {
        item { PointsCard(scored) }
        if (scored.lines.isNotEmpty()) item {
            SectionTitle("Pick to placement", Modifier.padding(vertical = 10.dp))
            DrillChart(contest, standings, scored.lines)
        }
    }
    item { SectionTitle("Scores", Modifier.padding(vertical = 8.dp)) }
    itemsOf(standings) { _, standing ->
        val line = scored?.lines?.firstOrNull { it.ensembleId == standing.ensembleId }
        val detail = line?.let { if (it.predictedScore == null) "+${it.points}" else "You said ${score(it.predictedScore)}, +${it.points}" }
        val isWinner = standing.place == 1
        Column {
            Row(Modifier.padding(vertical = 6.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                PlaceRow(standing.place, contest.nameOf(standing.ensembleId), Modifier.weight(1f), detail, if (isWinner) Palette.brass else Palette.haze)
                Text(score(standing.total), style = Type.title, color = if (isWinner) Palette.brass else Palette.chalk)
            }
            Divide()
        }
    }
}

@Composable
private fun PointsCard(scored: ScoredPick) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(Palette.chalk).padding(16.dp).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("${scored.points}", Modifier.alignByBaseline(), Palette.night, style = Type.hero)
                Text("of ${scored.maximumPoints}", Modifier.alignByBaseline(), Palette.night, style = Type.title2)
            }
            if (scored.tiebreakerError != null)
                Text("Winning score guess was off by ${score(scored.tiebreakerError)}", color = Palette.night, style = Type.sub)
        }
        scored.medal?.let { MedalImage(it, 100.dp) }
    }
}

/** Brass for exact, white for one off, orange for a miss. */
private fun color(line: ScoredPick.Line) = when {
    line.placePoints >= Scoring.EXACT_POINTS -> Palette.brass
    line.placePoints > 0 -> Palette.chalk
    else -> Palette.flare
}

/** Each pick marches from the place you gave it to the place it finished. */
@Composable
fun DrillChart(contest: Contest, standings: List<Standing>, lines: List<ScoredPick.Line>) {
    val isStill = reduceMotion()
    val progress = remember(lines) { lines.map { Animatable(if (isStill) 1f else 0f) } }
    LaunchedEffect(lines) {
        progress.forEachIndexed { index, line -> launch { line.animateTo(1f, tween(900, index * 150, FastOutSlowInEasing)) } }
    }
    fun finish(line: ScoredPick.Line) = standings.indexOfFirst { it.ensembleId == line.ensembleId }
    val shown = standings.take(maxOf(lines.size, (lines.maxOfOrNull(::finish) ?: 0) + 1))
    // Grows with the player's text size.
    val row = with(androidx.compose.ui.platform.LocalDensity.current) { 44.dp * fontScale.coerceAtLeast(1f) }

    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(LocalCircuit.current.surfaceDark).padding(14.dp)
            .clearAndSetSemantics {
                contentDescription = lines.joinToString(". ") {
                    "${contest.nameOf(it.ensembleId)}: picked ${it.predictedPlace}, " +
                        (it.actualPlace?.let { place -> "finished $place" } ?: "did not score") + ", ${it.points} points"
                }
            },
        Arrangement.spacedBy(8.dp),
    ) {
        Column(Modifier.weight(1f)) {
            for (line in lines) ChartLabel(line.predictedPlace, contest.nameOf(line.ensembleId), color(line), row, isEnd = false)
        }
        Canvas(Modifier.width(74.dp).height(row * maxOf(lines.size, shown.size))) {
            val dot = 6.dp.toPx()
            lines.forEachIndexed { index, line ->
                val end = finish(line)
                if (end < 0) return@forEachIndexed
                val from = Offset(dot, (index + 0.5f) * row.toPx())
                val to = Offset(size.width - dot, (end + 0.5f) * row.toPx())
                val whole = Path().apply { moveTo(from.x, from.y); cubicTo(size.width / 2, from.y, size.width / 2, to.y, to.x, to.y) }
                val part = Path()
                PathMeasure().apply { setPath(whole, false) }.let { it.getSegment(0f, it.length * progress[index].value, part) }
                drawPath(part, color(line), style = Stroke(4.dp.toPx(), cap = StrokeCap.Round))
                drawCircle(color(line), dot, from)
                drawCircle(color(line), dot, to)
            }
        }
        Column(Modifier.weight(1f)) {
            for (standing in shown) ChartLabel(standing.place, contest.nameOf(standing.ensembleId),
                lines.firstOrNull { it.ensembleId == standing.ensembleId }?.let(::color) ?: Palette.chalk.copy(alpha = 0.65f), row, isEnd = true)
        }
    }
}

@Composable
private fun ChartLabel(place: Int, name: String, color: Color, height: androidx.compose.ui.unit.Dp, isEnd: Boolean) {
    Row(Modifier.fillMaxWidth().height(height), Arrangement.spacedBy(6.dp, if (isEnd) Alignment.End else Alignment.Start), Alignment.CenterVertically) {
        Text("$place", style = Type.title3, color = color)
        Text(name, Modifier.weight(1f, fill = false), color, style = Type.small, maxLines = 2, overflow = TextOverflow.Ellipsis,
            textAlign = if (isEnd) TextAlign.End else TextAlign.Start)
    }
}

// ---------------------------------------------------------------- my picks

@Composable
fun MyPicksScreen(go: Go) {
    data class Entry(val event: Event, val contest: Contest, val scored: ScoredPick?)
    val schedule = schedule()
    val saved = savedPicks()
    // Newest first.
    val entries = schedule.events.reversed().flatMap { event ->
        event.contests.mapNotNull { contest -> saved.picks[contest.id]?.let { Entry(event, contest, Scoring.score(it, contest)) } }
    }.groupBy { it.event.circuit }

    Screen("My Picks", isHome = true, actions = { RulesButton(go) }, overlay = {
        if (entries.isEmpty()) EmptyMessage("No Picks Yet", "Open an event to pick your winners.", Icons.Default.CheckCircle)
    }) {
        if (saved.error != null) item { Notice(saved.error) }
        for ((circuit, mine) in entries.toSortedMap()) {
            item(circuit.name) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
                    Text("${mine.sumOf { (it.scored?.points ?: 0) * it.event.pointsMultiplier }}", Modifier.alignByBaseline(), Palette.brass, style = Type.hero)
                    Text("${circuit.shortName} points", Modifier.alignByBaseline(), style = Type.title2)
                }
            }
            items(mine.size, { mine[it].contest.id }) {
                val (event, contest, scored) = mine[it]
                CardButton({ go.contest(contest.id) }, Modifier.fillMaxWidth()) {
                    Row(Modifier.padding(14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                            Text(event.name, style = Type.title3)
                            Dim(contest.name)
                            if (event.isDouble) Text("Counts double", style = Type.subBold, color = Palette.brass)
                            if (contest.id in saved.localOnly) Dim("Made before you signed in, so not in leagues")
                        }
                        scored?.medal?.let { medal -> MedalImage(medal) }
                        if (scored != null) Text("${scored.points} of ${scored.maximumPoints}", style = Type.title2, color = Palette.brass)
                        else Dim("Pending", style = Type.body)
                    }
                }
            }
        }
    }
}
