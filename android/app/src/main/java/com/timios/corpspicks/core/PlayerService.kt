package com.timios.corpspicks.core

import kotlinx.serialization.json.*

data class League(
    val id: String, val name: String, val code: String, val circuit: Circuit, val season: Int,
    val isOwner: Boolean, val members: Int, val place: Int, val points: Int,
)

data class SeasonRow(
    val userId: String, val displayName: String, val isMe: Boolean, val place: Int, val points: Int,
    val gold: Int, val silver: Int, val bronze: Int,
)

data class ContestRow(
    val userId: String, val displayName: String, val isMe: Boolean, val hasPick: Boolean,
    /** Hidden until picks lock, except your own. */
    val ranking: List<String>?, val scores: Map<String, Double>?,
    val place: Int?, val points: Int?, val maximum: Int?,
)

/** One player's result for a whole competition, adding up every class. */
data class ShowRow(
    val eventId: String, val userId: String, val displayName: String, val isMe: Boolean,
    val place: Int, val points: Int, val maximum: Int,
)

data class BlockedPlayer(val userId: String, val displayName: String)

enum class PushResult { SAVED, REFUSED }

/** Everything that needs an account. */
interface PlayerService {
    val isSignedIn: Boolean
    suspend fun signIn(provider: String, idToken: String, nonce: String)
    suspend fun signOut()
    suspend fun deleteAccount()
    suspend fun displayName(): String?
    suspend fun setDisplayName(name: String): String

    suspend fun leagues(): List<League>
    suspend fun createLeague(name: String, circuit: Circuit)
    suspend fun joinLeague(code: String)
    suspend fun leaveLeague(leagueId: String)
    suspend fun removeMember(userId: String, leagueId: String)
    /** Tells the admin about a player's name, or the league's own name when there's no player. */
    suspend fun reportName(userId: String?, leagueId: String)
    /** Hides a player's name from you, and keeps them out of leagues you own. */
    suspend fun block(userId: String, leagueId: String)
    suspend fun unblock(userId: String)
    suspend fun blockedPlayers(): List<BlockedPlayer>
    suspend fun seasonBoard(leagueId: String): List<SeasonRow>
    /** Every scored competition this season, best score first within each. */
    suspend fun showResults(leagueId: String): List<ShowRow>
    suspend fun contestBoard(leagueId: String, contestId: String): List<ContestRow>

    suspend fun picks(): List<Pick>
    /** REFUSED means the server will never take this pick, usually because the contest locked. */
    suspend fun push(pick: Pick): PushResult
}

class SupabasePlayerService(private val client: SupabaseClient) : PlayerService {
    override val isSignedIn get() = client.isSignedIn
    override suspend fun signIn(provider: String, idToken: String, nonce: String) = client.signIn(provider, idToken, nonce)
    override suspend fun signOut() = client.signOut()

    override suspend fun deleteAccount() {
        client.callServer("delete-account", arguments("code" to ""))
        client.forgetSession()
    }

    override suspend fun displayName() = (client.call("my_profile") as? JsonPrimitive)?.contentOrNull
    override suspend fun setDisplayName(name: String) =
        client.call("set_display_name", arguments("p_name" to name)).jsonPrimitive.content

    override suspend fun leagues() = rows("my_leagues") {
        League(it.text("id"), it.text("name"), it.text("code"), requireNotNull(Circuit.of(it.text("circuit"))), it.int("season"),
            it.flag("is_owner"), it.int("members"), it.int("place"), it.int("points"))
    }
    override suspend fun createLeague(name: String, circuit: Circuit) =
        run("create_league", "p_name" to name, "p_circuit" to circuit.key)
    override suspend fun joinLeague(code: String) = run("join_league", "p_code" to code)
    override suspend fun leaveLeague(leagueId: String) = run("leave_league", "p_league_id" to leagueId)
    override suspend fun removeMember(userId: String, leagueId: String) =
        run("remove_member", "p_league_id" to leagueId, "p_user_id" to userId)
    override suspend fun reportName(userId: String?, leagueId: String) =
        run("report_name", "p_league_id" to leagueId, "p_user_id" to userId)
    override suspend fun block(userId: String, leagueId: String) =
        run("block_player", "p_league_id" to leagueId, "p_user_id" to userId)
    override suspend fun unblock(userId: String) = run("unblock_player", "p_user_id" to userId)
    override suspend fun blockedPlayers() = rows("my_blocks") { BlockedPlayer(it.text("user_id"), it.text("display_name")) }

    override suspend fun seasonBoard(leagueId: String) = rows("season_leaderboard", "p_league_id" to leagueId) {
        SeasonRow(it.text("user_id"), it.text("display_name"), it.flag("is_me"), it.int("place"), it.int("points"),
            it.int("gold"), it.int("silver"), it.int("bronze"))
    }
    override suspend fun showResults(leagueId: String) = rows("show_results", "p_league_id" to leagueId) {
        ShowRow(it.text("event_id"), it.text("user_id"), it.text("display_name"), it.flag("is_me"), it.int("place"),
            it.int("points"), it.int("maximum"))
    }
    override suspend fun contestBoard(leagueId: String, contestId: String) =
        rows("contest_leaderboard", "p_league_id" to leagueId, "p_contest_id" to contestId) {
            ContestRow(it.text("user_id"), it.text("display_name"), it.flag("is_me"), it.flag("has_pick"),
                (it["ranking"] as? JsonArray)?.toStrings(), (it["scores"] as? JsonObject)?.toScores(),
                it.intOrNull("place"), it.intOrNull("points"), it.intOrNull("maximum"))
        }

    override suspend fun picks() = rows("my_picks") {
        Pick(it.text("contest_id"), it.getValue("ranking").toStrings(), it.getValue("scores").toScores())
    }

    override suspend fun push(pick: Pick) = try {
        client.call("save_pick", JsonObject(mapOf("p_contest_id" to JsonPrimitive(pick.contestId),
            "p_ranking" to pick.ranking.toJson(), "p_scores" to pick.scores.toJson())))
        PushResult.SAVED
    } catch (error: ServerError) {
        if (error.status in listOf(404, 409, 422)) PushResult.REFUSED else throw error
    }

    private suspend fun run(function: String, vararg pairs: Pair<String, String?>) {
        client.call(function, arguments(*pairs))
    }

    private suspend fun <T> rows(function: String, vararg pairs: Pair<String, String?>, row: (JsonObject) -> T): List<T> =
        client.call(function, arguments(*pairs)).jsonArray.map { row(it.obj) }
}
