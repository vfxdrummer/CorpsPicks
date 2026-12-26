package com.timios.corpspicks.ui

import android.content.Intent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.timios.corpspicks.R
import com.timios.corpspicks.core.*
import kotlinx.coroutines.launch

/** 1st, 2nd, 3rd, 4th. */
val Int.ordinal: String
    get() = "$this" + if (this % 100 in 11..13) "th" else when (this % 10) { 1 -> "st"; 2 -> "nd"; 3 -> "rd"; else -> "th" }

private val mine = Palette.blue.copy(alpha = 0.45f)
private fun Modifier.card(radius: Int = 14, color: Color = Palette.panel) = fillMaxWidth().clip(RoundedCornerShape(radius.dp)).background(color)

@Composable
fun LeaguesScreen(go: Go) {
    val player = LocalStores.current.player
    val state = playerState()
    var sheet by rememberSaveable { mutableStateOf<String?>(null) }
    fun open(name: String) { player.showError(null); sheet = name }

    Screen("Leagues", isHome = true, onRefresh = player::refresh, actions = {
        if (state.account is Account.Ready) IconButton(go::account) { Icon(Icons.Default.AccountCircle, "Your Account") }
    }) {
        when (state.account) {
            Account.Unknown -> item { Loading() }
            Account.SignedOut -> item { SignInCard() }
            Account.NeedsName -> item { NameCard(state.suggestedName) }
            is Account.Ready -> {
                if (state.leagues.isEmpty() && !state.isLoading) item {
                    Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
                        Image(painterResource(R.drawable.badge_league), null, Modifier.height(150.dp))
                        Text("Play against your people", style = Type.title)
                        Text("Start a league and share the code, or enter a code someone sent you.", color = Palette.haze, textAlign = TextAlign.Center)
                    }
                }
                items(state.leagues.size, { state.leagues[it].id }) { LeagueCard(state.leagues[it], Flag.turn(it)) { go.league(state.leagues[it].id) } }
                item {
                    Row(Modifier.padding(top = 6.dp), Arrangement.spacedBy(12.dp)) {
                        BigButton("Start a League", Modifier.weight(1f)) { open("create") }
                        BigButton("Join a League", Modifier.weight(1f), Flag.WHITE) { open("join") }
                    }
                }
            }
        }
        if (state.error != null && sheet == null) item { Notice(state.error) }
    }
    when (sheet) {
        "create" -> CreateLeague { sheet = null }
        "join" -> JoinLeague { sheet = null }
    }
}

@Composable
private fun LeagueCard(league: League, flag: Flag, onClick: () -> Unit) {
    val small = Type.sub.copy(fontWeight = FontWeight.Medium)
    CardButton(onClick, Modifier.fillMaxWidth(), radius = 14.dp, fill = flag.fill) {
        Row(Modifier.padding(16.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(league.name, style = Type.title, color = flag.ink)
                Text("${league.circuit.shortName} ${league.season}, ${plural(league.members, "player")}", style = small, color = flag.ink)
            }
            Column(horizontalAlignment = Alignment.End) {
                Text(league.place.ordinal, style = Type.large, color = flag.ink)
                Text(plural(league.points, "point"), style = small, color = flag.ink)
            }
        }
    }
}

/** A sheet with one text field and one action, which closes when the action works. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EntrySheet(title: String, action: String, canSubmit: Boolean, onClose: () -> Unit, submit: suspend () -> Boolean,
                       content: @Composable ColumnScope.() -> Unit) {
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    ModalBottomSheet(onClose, sheetState = state, containerColor = Palette.night) {
        Column(Modifier.padding(start = 16.dp, end = 16.dp, bottom = 24.dp).imePadding(), Arrangement.spacedBy(16.dp)) {
            Text(title, Modifier.semantics { heading() }, style = Type.title)
            content()
            playerState().error?.let { Notice(it) }
            BigButton(action, enabled = canSubmit) { if (submit()) { scope.launch { state.hide() }.join(); onClose() } }
        }
    }
}

@Composable
private fun CreateLeague(onClose: () -> Unit) {
    val player = LocalStores.current.player
    val circuits = schedule().circuits
    var name by rememberSaveable { mutableStateOf("") }
    var chosen by rememberSaveable { mutableStateOf<Circuit?>(null) }
    val circuit = chosen ?: circuits.firstOrNull() ?: Circuit.DCI
    EntrySheet("Start a League", "Start League", name.trim().length in 2..32, onClose, { player.createLeague(name, circuit) }) {
        EntryField(name, { name = it }, "League name")
        if (circuits.size > 1) SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
            circuits.forEachIndexed { index, option ->
                SegmentedButton(option == circuit, { chosen = option }, SegmentedButtonDefaults.itemShape(index, circuits.size)) { Text(option.shortName) }
            }
        }
        Dim("You'll get a code to share. Everyone's picks count from the first show of the season, including picks made before they joined.")
    }
}

@Composable
private fun JoinLeague(onClose: () -> Unit) {
    val player = LocalStores.current.player
    var code by rememberSaveable { mutableStateOf("") }
    EntrySheet("Join a League", "Join League", code.count(Char::isLetterOrDigit) == 6, onClose, { player.joinLeague(code) }) {
        EntryField(code, { code = it.uppercase() }, "6-letter code", KeyboardCapitalization.Characters)
        Dim("Ask whoever runs the league for the code.")
    }
}

// ---------------------------------------------------------------- one league

private sealed interface Question {
    data object Leave : Question
    data object Thanks : Question
    data class Remove(val row: SeasonRow) : Question
    data class Block(val row: SeasonRow) : Question
}

private data class Board<T>(val rows: T, val isLoading: Boolean = true, val error: String? = null)

@Composable
fun LeagueScreen(id: String, go: Go) {
    val player = LocalStores.current.player
    val schedule = schedule()
    val scope = rememberCoroutineScope()
    val league = playerState().leagues.firstOrNull { it.id == id }
    var board by remember { mutableStateOf(Board(emptyList<SeasonRow>())) }
    var results by remember { mutableStateOf(emptyMap<String, List<ShowRow>>()) }
    var question by remember { mutableStateOf<Question?>(null) }

    suspend fun load() {
        board = try {
            val rows = player.service.seasonBoard(id)
            results = player.service.showResults(id).groupBy { it.eventId }
            Board(rows, false)
        } catch (error: ServerError) {
            board.copy(isLoading = false, error = error.message)
        }
    }
    LaunchedEffect(id) { load() }
    if (league == null) { Screen("", go) { item { Loading() } }; return }

    fun act(work: suspend () -> Boolean, then: suspend () -> Unit) {
        scope.launch { if (work()) then() else board = board.copy(error = player.state.value.error) }
    }
    fun report(row: SeasonRow?) = act({ player.report(row, league) }) { question = Question.Thanks }

    // This season's competitions with at least one class locked, newest first.
    val shows = schedule.events.reversed().filter { event ->
        event.circuit == league.circuit && (event.startsAt.atZone(event.zone).year == league.season || player.service is SamplePlayerService) &&
            event.contests.any { it.status() != ContestStatus.OPEN }
    }

    Screen(league.name, go, onRefresh = ::load, actions = {
        OptionsMenu("League Options") { close ->
            if (!league.isOwner) DropdownMenuItem({ Text("Report League Name") }, { close(); report(null) })
            DropdownMenuItem({ Text("Leave League", color = Palette.flare) }, { close(); question = Question.Leave })
        }
    }) {
        item { Invite(league) }
        item { SectionTitle("Season standings") }
        board.error?.let { item { Notice(it) } }
        if (board.isLoading) item { Loading() }
        if (board.rows.isNotEmpty()) item {
            Column(Modifier.card()) {
                for (row in board.rows) {
                    StandingRow(row, results.values.count { show -> show.any { it.userId == row.userId && it.place == 1 } }) { close ->
                        DropdownMenuItem({ Text("Report Name") }, { close(); report(row) })
                        DropdownMenuItem({ Text("Block Player") }, { close(); question = Question.Block(row) })
                        if (league.isOwner) DropdownMenuItem({ Text("Remove from League", color = Palette.flare) }, { close(); question = Question.Remove(row) })
                    }
                    Divide()
                }
            }
        }
        if (shows.isNotEmpty()) item { SectionTitle("Competitions") }
        items(shows.size, { shows[it].id }) { ShowCard(shows[it], results[shows[it].id].orEmpty()) { go.competition(id, shows[it].id) } }
    }

    val dismiss = { question = null }
    when (val asked = question) {
        null -> {}
        Question.Leave -> Confirm("Leave ${league.name}?", when {
            league.members == 1 -> "You're the only player, so the league will be deleted."
            league.isOwner -> "Your picks stay yours. The league passes to its longest-standing player."
            else -> "Your picks stay yours, and you can rejoin with the code."
        }, "Leave League", dismiss) { act({ player.leave(league) }) { go.back() } }
        is Question.Remove -> Confirm("Remove ${asked.row.displayName}?", "The league gets a new code, so they can't rejoin with the old one.",
            "Remove Player", dismiss) { act({ player.remove(asked.row, league) }, ::load) }
        is Question.Block -> Confirm("Block ${asked.row.displayName}?",
            "You won't see their name, and they can't join leagues you own. They aren't told. You can unblock them in Your Account.",
            "Block Player", dismiss) { act({ player.block(asked.row, league) }, ::load) }
        Question.Thanks -> AlertDialog(dismiss, { TextButton(dismiss) { Text("OK") } }, title = { Text("Thanks for telling us", style = Type.title2) },
            text = { Text("We'll take a look at that name.") }, containerColor = Palette.panel)
    }
}

@Composable
private fun OptionsMenu(label: String, tint: Color = LocalContentColor.current, items: @Composable ColumnScope.(() -> Unit) -> Unit) {
    var isOpen by remember { mutableStateOf(false) }
    Box {
        IconButton({ isOpen = true }, Modifier.size(44.dp)) { Icon(Icons.Default.MoreVert, label, tint = tint) }
        DropdownMenu(isOpen, { isOpen = false }) { items { isOpen = false } }
    }
}

@Composable
private fun Invite(league: League) {
    val context = LocalContext.current
    Row(Modifier.card(18, Palette.chalk).padding(14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Image(painterResource(R.drawable.badge_league), null, Modifier.height(70.dp))
        Column(Modifier.weight(1f)) {
            Text("League code", style = Type.sub, color = Palette.night)
            SelectionContainer {
                Text(league.code, Modifier.semantics { contentDescription = league.code.toList().joinToString(" ") }, Palette.night, style = Type.large)
            }
        }
        Button({
            val invite = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,
                "Join my Corps Picks league, ${league.name}. Open the app, go to Leagues, and enter the code ${league.code}.")
            context.startActivity(Intent.createChooser(invite, null))
        }, shape = RoundedCornerShape(10.dp), contentPadding = PaddingValues(horizontal = 14.dp),
            colors = ButtonDefaults.buttonColors(Palette.blue, Color.White)) {
            Icon(Icons.Default.Share, null, Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("Invite")
        }
    }
}

@Composable
private fun StandingRow(row: SeasonRow, wins: Int, menu: @Composable ColumnScope.(() -> Unit) -> Unit) {
    val isFirst = row.place == 1
    Row(Modifier.fillMaxWidth().background(if (row.isMe) mine else Color.Transparent).padding(start = 12.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
        PlaceRow(row.place, row.displayName, Modifier.weight(1f), if (wins > 0) "Won ${plural(wins, "show")}" else null,
            if (isFirst) Palette.brass else Palette.haze)
        for ((medal, count) in listOf(Medal.GOLD to row.gold, Medal.SILVER to row.silver, Medal.BRONZE to row.bronze)) if (count > 0) {
            Row(Modifier.semantics(mergeDescendants = true) { contentDescription = "$count" }, verticalAlignment = Alignment.CenterVertically) {
                MedalImage(medal, 26.dp)
                if (count > 1) Text("$count", style = Type.sub.copy(fontWeight = FontWeight.Bold))
            }
        }
        Text("${row.points}", Modifier.widthIn(min = 44.dp), if (isFirst) Palette.brass else Palette.chalk, style = Type.title, textAlign = TextAlign.End)
        // Keeps the points lined up with rows that have a menu.
        if (row.isMe) Spacer(Modifier.width(44.dp)) else OptionsMenu("Options for ${row.displayName}", Palette.haze, menu)
    }
}

/** A competition in the league's list, with who won it and how you did. */
@Composable
private fun ShowCard(event: Event, rows: List<ShowRow>, onClick: () -> Unit) {
    val winners = rows.filter { it.place == 1 }
    val headline = when {
        winners.size > 2 -> "${winners.size}-way tie won with ${winners[0].points}"
        winners.isNotEmpty() -> winners.joinToString(" and ") { if (it.isMe) "You" else it.displayName } + " won with ${winners[0].points}"
        event.hasScores -> "Nobody made picks"
        else -> "Waiting for scores"
    }
    CardButton(onClick, Modifier.fillMaxWidth()) {
        Row(Modifier.padding(14.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(event.name, style = Type.title3)
                Dim(event.text("MMMd"))
                if (event.isDouble) Text("Double points", style = Type.subBold, color = Palette.brass)
                Text(headline, style = Type.subBold, color = Palette.leaf)
            }
            rows.firstOrNull { it.isMe }?.let {
                Column(horizontalAlignment = Alignment.End) {
                    Text(it.place.ordinal, style = Type.title, color = if (it.place == 1) Palette.brass else Palette.chalk)
                    Dim(plural(it.points, "point"))
                }
            }
            Icon(Icons.AutoMirrored.Default.KeyboardArrowRight, null, tint = Palette.haze)
        }
    }
}

/** The league's result for one competition, then each class. */
@Composable
fun CompetitionScreen(leagueId: String, eventId: String, go: Go) {
    val player = LocalStores.current.player
    val event = schedule().event(eventId)
    var board by remember { mutableStateOf(Board(emptyList<ShowRow>())) }
    suspend fun load() {
        board = try {
            Board(player.service.showResults(leagueId).filter { it.eventId == eventId }, false)
        } catch (error: ServerError) {
            board.copy(isLoading = false, error = error.message)
        }
    }
    LaunchedEffect(eventId) { load() }

    Screen("", go, onRefresh = ::load) {
        if (event == null) { item { Loading() }; return@Screen }
        item {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(event.name, Modifier.semantics { heading() }, style = Type.large)
                Dim("${event.text("EEEEMMMMd")}, ${event.city}", style = Type.body)
                if (event.isDouble) DoublePointsTag()
            }
        }
        board.error?.let { item { Notice(it) } }
        if (board.isLoading) item { Loading() }
        else if (board.rows.isNotEmpty()) {
            item { SectionTitle("Results") }
            item {
                Column(Modifier.card()) {
                    for (row in board.rows) {
                        val color = if (row.place == 1) Palette.brass else Palette.chalk
                        Row(Modifier.background(if (row.isMe) mine else Color.Transparent).padding(12.dp, 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            PlaceRow(row.place, row.displayName, Modifier.weight(1f), numberColor = if (row.place == 1) Palette.brass else Palette.haze)
                            Text("${row.points} of ${row.maximum}", style = Type.title3, color = color)
                        }
                        Divide()
                    }
                }
            }
        } else if (board.error == null) item {
            Notice(if (event.hasScores) "Nobody in the league made picks for this one." else "Results appear here when scores are in.", Icons.Default.DateRange)
        }
        item { SectionTitle("Everyone's picks") }
        items(event.contests.size, { event.contests[it].id }) {
            val contest = event.contests[it]
            val flag = Flag.turn(it)
            val isOpen = contest.status() == ContestStatus.OPEN
            CardButton({ go.board(leagueId, contest.id) }, Modifier.fillMaxWidth(), fill = flag.fill) {
                Row(Modifier.padding(16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Text(contest.name, Modifier.weight(1f), flag.ink, style = Type.title3)
                    if (isOpen) Text("Hidden until picks lock", style = Type.sub, color = flag.ink)
                    Icon(if (isOpen) Icons.Default.Lock else Icons.AutoMirrored.Default.KeyboardArrowRight, null, tint = flag.ink)
                }
            }
        }
    }
}

/** How everyone in the league did on one contest. */
@Composable
fun BoardScreen(leagueId: String, contestId: String, go: Go) {
    val player = LocalStores.current.player
    val schedule = schedule()
    val contest = schedule.contest(contestId)
    var board by remember { mutableStateOf(Board(emptyList<ContestRow>())) }
    suspend fun load() {
        board = try {
            Board(player.service.contestBoard(leagueId, contestId), false)
        } catch (error: ServerError) {
            board.copy(isLoading = false, error = error.message)
        }
    }
    LaunchedEffect(contestId) { load() }
    if (contest == null) { Screen("", go) { item { Loading() } }; return }

    val circuit = schedule.events.first { event -> event.contests.any { it.id == contestId } }.circuit
    CompositionLocalProvider(LocalCircuit provides circuit) {
        Screen(contest.name, go, onRefresh = ::load) {
            board.error?.let { item { Notice(it) } }
            if (board.isLoading) item { Loading() }
            items(board.rows.size, { board.rows[it].userId }) { PlayerPicks(board.rows[it], contest) }
        }
    }
}

@Composable
private fun PlayerPicks(row: ContestRow, contest: Contest) {
    val pick = row.ranking?.let { Pick(contest.id, it, row.scores.orEmpty()) }
    val scored = remember(row, contest) { pick?.let { Scoring.score(it, contest) } }
    Column(Modifier.card().padding(14.dp), Arrangement.spacedBy(10.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            if (row.place != null) Text(row.place.ordinal, style = Type.title, color = if (row.place == 1) Palette.brass else Palette.haze)
            Text(row.displayName + if (row.isMe) " (you)" else "", Modifier.weight(1f), style = Type.title2)
            scored?.medal?.let { MedalImage(it) }
            if (row.points != null) Text("${row.points}", style = Type.title)
            else Dim(if (row.hasPick) "Pending" else "No picks", style = Type.body)
        }
        if (pick != null && contest.scores.isEmpty()) pick.ranking.forEachIndexed { index, id ->
            Row {
                Text("${index + 1}  ${contest.ensemble(id)?.name ?: "Left the lineup"}", Modifier.weight(1f), style = Type.sub)
                pick.scores[id]?.let { Text(score(it), style = Type.sub) }
            }
        } else if (scored != null && scored.lines.isNotEmpty()) DrillChart(contest, Scoring.standings(contest), scored.lines)
    }
}
