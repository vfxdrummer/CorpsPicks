package com.timios.corpspicks.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.serialization.json.*
import java.io.File
import java.time.Duration
import java.time.Instant
import java.util.UUID

/** What to tell the player. Anything unexpected gets a plain message, never technical text. */
internal fun playerMessage(error: Exception) =
    (error as? ServerError)?.message ?: "Something went wrong. Try again in a moment."

data class Schedule(val events: List<Event> = emptyList(), val isLoading: Boolean = false, val error: String? = null) {
    /**
     * Soonest first. An event stays here until every class has scores, or for a few days if some never
     * arrive, since a WGI weekend can have scored and open classes at once.
     */
    fun upcoming(circuit: Circuit?, now: Instant = Instant.now()): List<Event> {
        val cutoff = now.minus(Duration.ofDays(4))
        return events.filter { !it.isFullyScored && it.startsAt > cutoff && (circuit == null || it.circuit == circuit) }
    }

    /** Most recent first. */
    fun scored(circuit: Circuit?) =
        events.reversed().filter { it.hasScores && (circuit == null || it.circuit == circuit) }

    fun event(id: String) = events.firstOrNull { it.id == id }
    fun contest(id: String) = events.firstNotNullOfOrNull { event -> event.contests.firstOrNull { it.id == id } }

    val circuits get() = Circuit.entries.filter { circuit -> events.any { it.circuit == circuit } }
}

class EventStore(private val service: EventService) {
    private val _state = MutableStateFlow(Schedule())
    val state: StateFlow<Schedule> = _state.asStateFlow()

    suspend fun load() {
        _state.update { it.copy(isLoading = true) }
        try {
            val events = service.events().sortedBy { it.startsAt }
            _state.update { it.copy(events = events, error = null) }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            _state.update { it.copy(error = playerMessage(error)) }
        } finally {
            _state.update { it.copy(isLoading = false) }
        }
    }
}

data class SavedPicks(
    val picks: Map<String, Pick> = emptyMap(),
    /** Changed here and not yet accepted by the server. Everything starts this way. */
    val unsynced: Set<String> = emptySet(),
    /** Made before signing in and too late to send. Kept for the player, but not counted in leagues. */
    val localOnly: Set<String> = emptySet(),
    val error: String? = null,
)

/**
 * Picks are saved on this device first, so making them never waits on the network.
 * Once the player signs in, they're copied to the server, which enforces the lock time.
 * Use from the main thread.
 */
class PickStore(private val file: File, private val scope: CoroutineScope, seed: List<Pick> = emptyList()) {
    private val _state = MutableStateFlow(read(seed))
    val state: StateFlow<SavedPicks> = _state.asStateFlow()

    private var service: PlayerService? = null
    private var syncJob: Job? = null

    /** `seed` is used only when nothing has been saved yet. */
    private fun read(seed: List<Pick>): SavedPicks {
        if (!file.exists()) return SavedPicks(seed.associateBy { it.contestId }, seed.map { it.contestId }.toSet())
        return try {
            val json = Json.parseToJsonElement(file.readText()).jsonObject
            val picks = json.list("picks").map {
                Pick(it.obj.text("contest"), it.obj.getValue("ranking").toStrings(), it.obj.getValue("scores").toScores())
            }
            SavedPicks(picks.associateBy { it.contestId }, json.getValue("unsynced").toStrings().toSet(),
                json.getValue("localOnly").toStrings().toSet())
        } catch (error: Exception) {
            // Keep the unreadable file so the next save doesn't destroy it.
            file.renameTo(File(file.path + ".unreadable-" + UUID.randomUUID()))
            SavedPicks(error = "Your saved picks couldn't be read.")
        }
    }

    /** Returns false, and changes nothing, once the contest has locked. */
    fun save(pick: Pick, contest: Contest, now: Instant = Instant.now()): Boolean {
        if (pick.contestId != contest.id || contest.status(now) != ContestStatus.OPEN) return false
        _state.update {
            it.copy(picks = if (pick.ranking.isEmpty()) it.picks - contest.id else it.picks + (contest.id to pick),
                unsynced = it.unsynced + contest.id)
        }
        write()
        scheduleSync()
        return true
    }

    fun connect(service: PlayerService) { this.service = service }

    /** The server has the picks, so signing out leaves none behind for the next person. */
    fun disconnectAndClear() {
        syncJob?.cancel()
        service = null
        _state.value = SavedPicks()
        write()
    }

    /** Waits for a pause, so typing a score doesn't send every digit. */
    private fun scheduleSync() {
        if (service == null) return
        syncJob?.cancel()
        syncJob = scope.launch {
            delay(1500)
            sync()
        }
    }

    /** Sends what changed here, then takes everything else from the server. */
    suspend fun sync() {
        val service = service ?: return
        try {
            for (id in _state.value.unsynced) {
                val sent = _state.value.picks[id]
                val result = service.push(sent ?: Pick(id, emptyList()))
                if (this.service == null) return
                // Edited again while sending: leave it for the next sync.
                if (_state.value.picks[id] != sent) continue
                _state.update {
                    it.copy(unsynced = it.unsynced - id,
                        localOnly = if (result == PushResult.REFUSED && sent != null) it.localOnly + id else it.localOnly)
                }
            }
            val remote = service.picks()
            if (this.service == null) return
            _state.update { state ->
                // The server's version wins, including over an edit it refused.
                val fresh = remote.filter { it.contestId !in state.unsynced }.associateBy { it.contestId }
                val mine = state.picks.filterKeys { it in state.unsynced || it in state.localOnly }
                state.copy(picks = mine + fresh, localOnly = state.localOnly - fresh.keys)
            }
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            // Offline or signed out. Unsent picks stay marked and go next time.
        }
        write()
    }

    private fun write() {
        val state = _state.value
        val json = JsonObject(mapOf(
            "picks" to JsonArray(state.picks.values.sortedBy { it.contestId }.map {
                JsonObject(mapOf("contest" to JsonPrimitive(it.contestId), "ranking" to it.ranking.toJson(), "scores" to it.scores.toJson()))
            }),
            "unsynced" to state.unsynced.sorted().toJson(),
            "localOnly" to state.localOnly.sorted().toJson(),
        ))
        val error = try {
            file.parentFile?.mkdirs()
            // Written beside the real file first, so a crash can't leave half a file.
            val draft = File(file.path + ".new")
            draft.writeText(json.toString())
            if (draft.renameTo(file)) null else "Your picks couldn't be saved."
        } catch (_: Exception) {
            "Your picks couldn't be saved."
        }
        _state.update { it.copy(error = error) }
    }
}
