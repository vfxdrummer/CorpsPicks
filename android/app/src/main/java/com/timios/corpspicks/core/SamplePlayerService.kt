package com.timios.corpspicks.core

import java.util.UUID

/** An invented player and league, so the league screens can be seen without an account. */
class SamplePlayerService : PlayerService {
    override var isSignedIn = true
        private set
    private var name: String? = "You"
    private var all = listOf(
        League("sample-1", "Old Snareline", "SNARE7", Circuit.DCI, 2027, isOwner = true, members = 5, place = 2, points = 56),
        League("sample-2", "Guard Parents", "FLAGS2", Circuit.WGI, 2027, isOwner = false, members = 3, place = 1, points = 41),
    )
    private var blocked = emptyList<BlockedPlayer>()

    override suspend fun signIn(provider: String, idToken: String, nonce: String) { isSignedIn = true }
    override suspend fun signOut() { isSignedIn = false }
    override suspend fun deleteAccount() { isSignedIn = false }
    override suspend fun displayName() = name
    override suspend fun setDisplayName(name: String): String { this.name = name; return name }
    override suspend fun leagues() = all
    override suspend fun createLeague(name: String, circuit: Circuit) {
        all = all + League(UUID.randomUUID().toString(), name, "NEW234", circuit, 2027, isOwner = true, members = 1, place = 1, points = 0)
    }
    override suspend fun joinLeague(code: String): Unit = throw ServerError(400, "No league has that code")
    override suspend fun leaveLeague(leagueId: String) { all = all.filter { it.id != leagueId } }
    override suspend fun removeMember(userId: String, leagueId: String) {}
    override suspend fun reportName(userId: String?, leagueId: String) {}
    override suspend fun block(userId: String, leagueId: String) {
        blocked = blocked + BlockedPlayer(userId, board.first { it.userId == userId }.displayName)
    }
    override suspend fun unblock(userId: String) { blocked = blocked.filter { it.userId != userId } }
    override suspend fun blockedPlayers() = blocked

    private val board = listOf(
        SeasonRow("1", "Marcus T", false, 1, 68, 1, 0, 0),
        SeasonRow("me", "You", true, 2, 56, 0, 1, 0),
        SeasonRow("2", "Jess R", false, 3, 41, 0, 0, 1),
        SeasonRow("3", "Coach Dee", false, 4, 22, 0, 0, 0),
        SeasonRow("4", "Sam", false, 5, 0, 0, 0, 0),
    )
    override suspend fun seasonBoard(leagueId: String) =
        board.map { row -> if (blocked.any { it.userId == row.userId }) row.copy(displayName = "Blocked player") else row }

    override suspend fun showResults(leagueId: String) =
        board.take(4).map { ShowRow("dci-river-city", it.userId, it.displayName, it.isMe, it.place, it.points, 130) }

    override suspend fun contestBoard(leagueId: String, contestId: String): List<ContestRow> {
        val mine = SampleData.picks.first()
        if (contestId != mine.contestId) return emptyList()
        return listOf(
            ContestRow("1", "Marcus T", false, true,
                listOf("iron-harbor", "high-meridian", "northern-lanterns", "copper-canyon", "river-sentinels"),
                mapOf("iron-harbor" to 90.0), 1, 68, 80),
            ContestRow("me", "You", true, true, mine.ranking, mine.scores, 2, 56, 80),
            ContestRow("4", "Sam", false, false, null, null, null, null, null),
        )
    }

    private var stored = SampleData.picks.associateBy { it.contestId }
    override suspend fun picks() = stored.values.toList()
    override suspend fun push(pick: Pick): PushResult {
        stored = if (pick.ranking.isEmpty()) stored - pick.contestId else stored + (pick.contestId to pick)
        return PushResult.SAVED
    }
}
