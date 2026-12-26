package com.timios.corpspicks

import com.timios.corpspicks.core.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test
import java.nio.file.Files
import java.time.Instant

private val FUTURE: Instant = Instant.parse("2100-01-01T00:00:00Z")

private fun contest(totals: List<Pair<String, Double>>, lineup: List<String> = totals.map { it.first },
                    locksAt: Instant = Instant.EPOCH, id: String = "c") =
    Contest(id, "World Class", locksAt, lineup.map { Ensemble(it, it, "") }, totals.map { Score(it.first, it.second) })

private fun newFile() = Files.createTempDirectory("picks").resolve("inner/picks.json").toFile()

class ScoringTest {
    private fun score(ranking: List<String>, contest: Contest, scores: Map<String, Double> = emptyMap()) =
        Scoring.score(Pick("c", ranking, scores), contest)!!

    @Test fun perfectPickEarnsMaximum() {
        val result = score(listOf("a", "b", "c"), contest(listOf("a" to 90.0, "b" to 80.0, "c" to 70.0)))
        assertEquals(35, result.points)
        assertEquals(50, result.maximumPoints)
    }

    @Test fun offByOneAndFartherMisses() {
        val result = score(listOf("c", "a", "b"), contest(listOf("a" to 90.0, "b" to 80.0, "c" to 70.0)))
        assertEquals(listOf(0, 5, 5), result.lines.map { it.points })
    }

    @Test fun tiesSharePlaceAndCreditEitherPosition() {
        val c = contest(listOf("a" to 90.0, "b" to 80.1, "c" to 80.1, "d" to 70.0))
        assertEquals(listOf(1, 2, 2, 4), Scoring.standings(c).map { it.place })
        val result = score(listOf("a", "c", "b", "d"), c, mapOf("a" to 90.0, "b" to 80.6, "c" to 79.6, "d" to 70.0))
        assertEquals(result.maximumPoints, result.points)
    }

    @Test fun withdrawnEnsembleScoresZero() {
        val result = score(listOf("b", "a"), contest(listOf("a" to 90.0), lineup = listOf("a", "b")), mapOf("b" to 90.0))
        assertNull(result.lines[0].actualPlace)
        assertEquals(5, result.points)
    }

    @Test fun tiebreakerAndUnscoredContest() {
        val pick = Pick("c", listOf("a"), mapOf("a" to 88.0))
        assertNull(Scoring.score(pick, contest(emptyList(), lineup = listOf("a"))))
        assertEquals(2.0, Scoring.score(pick, contest(listOf("a" to 90.0)))!!.tiebreakerError!!, 0.0001)
    }

    @Test fun scorePredictionTiers() = assertEquals(listOf(5, 5, 5, 3, 1, 0),
        listOf(88.45, 88.95, 87.95, 89.45, 90.45, 90.451).map { Scoring.scorePoints(it, 88.45) })

    @Test fun contradictingScoresCanBeSorted() {
        val pick = Pick("c", listOf("a", "b", "c", "d"), mapOf("a" to 80.0, "c" to 90.0, "d" to 85.0))
        assertTrue(pick.scoresContradictRanking)
        assertEquals(listOf("c", "b", "d", "a"), pick.sortedByScore().ranking)
        assertFalse(pick.sortedByScore().scoresContradictRanking)
    }

    @Test fun medals() = assertEquals(
        listOf(Medal.GOLD, Medal.GOLD, Medal.SILVER, Medal.SILVER, Medal.BRONZE, Medal.BRONZE, null),
        listOf(80, 64, 63, 48, 47, 32, 31).map { ScoredPick(emptyList(), it, 80, null).medal })

    @Test fun largeClassLimitsPicks() = assertEquals(5, contest(emptyList(), lineup = (1..40).map { "$it" }).pickCount)

    @Test fun formationsStayOnTheField() {
        var time = 0.0
        while (time <= 40) {
            val spots = Formation.positions(time)
            assertEquals(Formation.PERFORMERS, spots.size)
            assertTrue("$time", spots.all { it.x in 0.0..1.0 && it.y in 0.0..1.0 })
            time += 0.5
        }
    }
}

class EventsTest {
    @Test fun decodesOrdersAndSkipsUnknownCircuits() {
        val events = SupabaseEventService.decode("""
            [{"id":"e1","circuit":"wgi","name":"Regional","city":"Dayton, OH","time_zone":"America/New_York",
              "starts_at":"2027-02-13T15:00:00+00:00","time_confirmed":false,"points_multiplier":2,"contests":[
                {"id":"c2","name":"Winds","locks_at":"2027-02-13T18:00:00.5+00:00","position":2,"entries":[]},
                {"id":"c1","name":"Guard","locks_at":"2027-02-13T15:00:00+00:00","position":1,"entries":[
                  {"position":2,"score":null,"ensembles":{"id":"b","name":"B","hometown":""}},
                  {"position":1,"score":81.35,"ensembles":{"id":"a","name":"A","hometown":"Troy, OH"}}]}]},
             {"id":"e2","circuit":"future","name":"X","city":"","time_zone":"UTC","starts_at":"2027-02-13T15:00:00+00:00","time_confirmed":true,"points_multiplier":1,"contests":[]}]
        """)
        assertEquals(listOf("e1"), events.map { it.id })
        val event = events.single()
        assertEquals(listOf("c1", "c2"), event.contests.map { it.id })
        assertEquals(listOf("a", "b"), event.contests[0].lineup.map { it.id })
        assertEquals(listOf(Score("a", 81.35)), event.contests[0].scores)
        assertFalse(event.isFullyScored)
        assertFalse(event.timeConfirmed)
        assertTrue(event.isDouble)
    }

    @Test fun circuitFilterAndSampleData() = runBlocking {
        val store = EventStore(SampleEventService())
        store.load()
        val state = store.state.value
        assertEquals(3, state.upcoming(null).size)
        assertEquals(listOf("wgi-desert"), state.upcoming(Circuit.WGI).map { it.id })
        assertEquals(listOf("wgi-lakeshore", "dci-river-city"), state.scored(null).map { it.id })
        assertEquals(listOf("Guard", "Percussion", "Winds"), state.event("wgi-desert")!!.disciplines.map { it.name })
        assertEquals("Independent A", state.event("wgi-desert")!!.contests[0].className)
        assertEquals(listOf(2), state.event("dci-prairie")!!.disciplines.map { it.contests.size })
        for (pick in SampleData.picks) assertTrue(pick.ranking.all { state.contest(pick.contestId)!!.ensemble(it) != null })
    }

    @Test fun failedLoadKeepsWhatWasThere() = runBlocking {
        var fail = false
        val store = EventStore(object : EventService {
            override suspend fun events() = if (fail) throw ServerError.unreachable else SampleData.events(Instant.now())
        })
        store.load()
        fail = true
        store.load()
        assertEquals(5, store.state.value.events.size)
        assertEquals(ServerError.unreachable.message, store.state.value.error)
        assertFalse(store.state.value.isLoading)
    }
}

private class FakeService(private val inner: PlayerService = SamplePlayerService()) : PlayerService by inner {
    val stored = mutableMapOf<String, Pick>()
    val locked = mutableSetOf<String>()
    var offline = false
    var pushes = 0

    override suspend fun picks(): List<Pick> = if (offline) throw ServerError.unreachable else stored.values.toList()
    override suspend fun push(pick: Pick): PushResult {
        if (offline) throw ServerError.unreachable
        pushes++
        if (pick.contestId in locked) return PushResult.REFUSED
        if (pick.ranking.isEmpty()) stored.remove(pick.contestId) else stored[pick.contestId] = pick
        return PushResult.SAVED
    }
    override suspend fun deleteAccount() = if (offline) throw ServerError.unreachable else inner.deleteAccount()
}

class PicksTest {
    private val scope = CoroutineScope(Dispatchers.Unconfined)
    private fun open(id: String) = contest(emptyList(), listOf("a", "b"), FUTURE, id)

    @Test fun picksPersistAndLock() {
        val file = newFile()
        val lock = Instant.ofEpochSecond(1000)
        val c = contest(emptyList(), listOf("a", "b"), lock)
        val pick = Pick("c", listOf("b", "a"), mapOf("b" to 88.45))
        assertTrue(PickStore(file, scope).save(pick, c, lock.minusSeconds(1)))
        val reloaded = PickStore(file, scope)
        assertEquals(pick, reloaded.state.value.picks["c"])
        assertFalse(reloaded.save(Pick("c", listOf("a")), c, lock))
        assertEquals(pick, reloaded.state.value.picks["c"])
    }

    @Test fun unreadablePicksAreBackedUp() {
        val file = newFile()
        file.parentFile!!.mkdirs()
        file.writeText("nope")
        assertNotNull(PickStore(file, scope).state.value.error)
        assertFalse(file.exists())
        assertEquals(1, file.parentFile!!.list()!!.size)
    }

    @Test fun firstSyncSendsLocalPicksAndTakesServerPicks() = runBlocking {
        val service = FakeService().apply { stored["server"] = Pick("server", listOf("b")) }
        val store = PickStore(newFile(), scope)
        store.save(Pick("mine", listOf("a")), open("mine"))
        store.connect(service)
        store.sync()
        assertEquals(setOf("mine", "server"), store.state.value.picks.keys)
        assertTrue(store.state.value.unsynced.isEmpty())
        assertEquals(listOf("a"), service.stored["mine"]?.ranking)
    }

    @Test fun lateUnsentPickIsKeptButNotResent() = runBlocking {
        val service = FakeService().apply { locked += "old" }
        val file = newFile()
        val store = PickStore(file, scope)
        store.save(Pick("old", listOf("a")), open("old"))
        store.connect(service)
        store.sync()
        store.sync()
        assertEquals(listOf("a"), store.state.value.picks["old"]?.ranking)
        assertEquals(setOf("old"), PickStore(file, scope).state.value.localOnly)
        assertEquals(1, service.pushes)
    }

    @Test fun serverVersionReplacesARefusedEdit() = runBlocking {
        val service = FakeService().apply { stored["c"] = Pick("c", listOf("a", "b")); locked += "c" }
        val store = PickStore(newFile(), scope)
        store.save(Pick("c", listOf("b", "a")), open("c"))
        store.connect(service)
        store.sync()
        assertEquals(listOf("a", "b"), store.state.value.picks["c"]?.ranking)
        assertTrue(store.state.value.localOnly.isEmpty())
    }

    @Test fun offlinePicksWaitAndDeletionsSync() = runBlocking {
        val service = FakeService().apply { offline = true }
        val file = newFile()
        val store = PickStore(file, scope)
        store.connect(service)
        store.save(Pick("c", listOf("a")), open("c"))
        store.sync()
        assertEquals(setOf("c"), PickStore(file, scope).state.value.unsynced)
        service.offline = false
        store.sync()
        assertTrue(store.state.value.unsynced.isEmpty())
        store.save(Pick("c", emptyList()), open("c"))
        store.sync()
        assertTrue(service.stored.isEmpty())
        assertTrue(store.state.value.picks.isEmpty())
    }

    @Test fun signingOutAndDeletingLeaveNothingBehind() = runBlocking {
        val file = newFile()
        val store = PickStore(file, scope)
        val player = PlayerStore(FakeService(), store)
        player.refresh()
        assertEquals(Account.Ready("You"), player.state.value.account)
        store.save(Pick("c", listOf("a")), open("c"))
        assertTrue(player.deleteAccount())
        assertEquals(Account.SignedOut, player.state.value.account)
        assertTrue(PickStore(file, scope).state.value.picks.isEmpty())
        assertNull(player.state.value.error)
    }

    @Test fun failedDeletionKeepsTheAccount() = runBlocking {
        val service = FakeService()
        val store = PickStore(newFile(), scope)
        val player = PlayerStore(service, store)
        player.refresh()
        store.save(Pick("c", listOf("a")), open("c"))
        service.offline = true
        assertFalse(player.deleteAccount())
        assertEquals(Account.Ready("You"), player.state.value.account)
        assertFalse(store.state.value.picks.isEmpty())
        assertNotNull(player.state.value.error)
    }

    @Test fun leagueErrorsAreShownToThePlayer() = runBlocking {
        val player = PlayerStore(FakeService(), PickStore(newFile(), scope))
        player.refresh()
        assertFalse(player.joinLeague("NOPE22"))
        assertEquals("No league has that code", player.state.value.error)
        assertTrue(player.createLeague("New", Circuit.DCI))
        assertEquals(3, player.state.value.leagues.size)
        assertNull(player.state.value.error)
    }
}

/** Hands out numbered tokens and accepts only the newest one. */
private class FakeHttp : Http {
    var tokens = 0
    var refreshStatus = 200
    var expired = false
    val calls = mutableListOf<String>()

    override suspend fun send(method: String, path: String, body: String?, token: String?): String {
        delay(5)
        calls += path
        if (path.startsWith("/auth/v1/token")) {
            if ("refresh" in path && refreshStatus != 200) throw ServerError(refreshStatus, "x")
            if ("refresh" in path) check("refresh-$tokens" in body!!) { "a refresh token was used twice" }
            tokens++
            expired = false
            return """{"access_token":"t$tokens","refresh_token":"refresh-$tokens","expires_in":3600,"user":{"id":"u"}}"""
        }
        if (path.startsWith("/auth/v1/logout")) return ""
        if (token != "t$tokens" || expired) throw ServerError(401, "x")
        return "\"ok\""
    }
}

private class MemoryStorage(var session: Session? = null) : SessionStorage {
    override fun load() = session
    override fun save(session: Session?) { this.session = session }
}

class SupabaseClientTest {
    @Test fun signsInCallsAndSignsOut() = runBlocking {
        val http = FakeHttp()
        val storage = MemoryStorage()
        val client = SupabaseClient(http, storage)
        assertFalse(client.isSignedIn)
        client.signIn("google", "id", "nonce")
        client.call("x")
        assertEquals("t1", storage.session?.accessToken)
        client.signOut()
        assertNull(storage.session)
        assertFalse(client.isSignedIn)
    }

    @Test fun simultaneousCallsShareOneRefresh() = runBlocking {
        val http = FakeHttp().apply { tokens = 1 }
        val client = SupabaseClient(http, MemoryStorage(Session("t1", "refresh-1", Instant.now())))
        List(8) { async { client.call("x") } }.awaitAll()
        assertEquals(1, http.calls.count { "refresh" in it })
    }

    @Test fun rejectedTokenIsReplacedOnce() = runBlocking {
        val http = FakeHttp()
        val client = SupabaseClient(http, MemoryStorage())
        client.signIn("google", "id", "nonce")
        http.expired = true
        List(4) { async { client.call("x") } }.awaitAll()
        assertEquals(1, http.calls.count { "refresh" in it })
    }

    @Test fun refusedRefreshSignsOutButOfflineDoesNot() = runBlocking {
        val http = FakeHttp().apply { tokens = 1; refreshStatus = 0 }
        val client = SupabaseClient(http, MemoryStorage(Session("t1", "refresh-1", Instant.now())))
        assertEquals(0, runCatching { client.call("x") }.exceptionOrNull().let { (it as ServerError).status })
        assertTrue(client.isSignedIn)
        http.refreshStatus = 400
        assertEquals(ServerError.signedOut, runCatching { client.call("x") }.exceptionOrNull())
        assertFalse(client.isSignedIn)
    }

    @Test fun onlyMessagesWrittenForPlayersAreShown() {
        assertEquals("That league is full", SupabaseHttp.playerMessage("""{"code":"P0001","message":"That league is full"}"""))
        assertNull(SupabaseHttp.playerMessage("""{"code":"22P02","message":"invalid input syntax"}"""))
        assertNull(SupabaseHttp.playerMessage("<html>"))
    }
}
