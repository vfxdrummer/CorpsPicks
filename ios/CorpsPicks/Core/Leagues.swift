import Foundation

struct League: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let code: String
    let circuit: Circuit
    let season: Int
    let isOwner: Bool
    let members: Int
    let place: Int
    let points: Int
}

struct SeasonRow: Codable, Hashable, Identifiable, Sendable {
    let userId: String
    let displayName: String
    let isMe: Bool
    let place: Int
    let points: Int
    let gold: Int
    let silver: Int
    let bronze: Int

    var id: String { userId }
}

struct ContestRow: Codable, Hashable, Identifiable, Sendable {
    let userId: String
    let displayName: String
    let isMe: Bool
    let hasPick: Bool
    /// Hidden until picks lock, except your own.
    let ranking: [Ensemble.ID]?
    let scores: [Ensemble.ID: Double]?
    let place: Int?
    let points: Int?
    let maximum: Int?

    var id: String { userId }
}

/// One player's result for a whole competition, adding up every class.
struct ShowRow: Codable, Hashable, Identifiable, Sendable {
    let eventId: String
    let userId: String
    let displayName: String
    let isMe: Bool
    let place: Int
    let points: Int
    let maximum: Int

    var id: String { eventId + userId }
}

enum PushResult: Sendable { case saved, refused }

/// Everything that needs an account.
struct BlockedPlayer: Decodable, Hashable, Identifiable, Sendable {
    let userId: String
    let displayName: String
    var id: String { userId }
}

protocol PlayerService: Sendable {
    func isSignedIn() async -> Bool
    func signIn(appleToken: String, nonce: String) async throws
    func signOut() async
    /// Takes a fresh one-time code from Apple. Returns false when the account is gone but Apple still lists the app.
    func deleteAccount(appleCode: String?) async throws -> Bool
    func displayName() async throws -> String?
    func setDisplayName(_ name: String) async throws -> String

    func leagues() async throws -> [League]
    func createLeague(name: String, circuit: Circuit) async throws -> League.ID
    func joinLeague(code: String) async throws -> League.ID
    func leaveLeague(_ id: League.ID) async throws
    func removeMember(_ userID: String, from league: League.ID) async throws
    /// Tells the admin about a player's name, or the league's own name when there's no player.
    func reportName(of userID: String?, in league: League.ID) async throws
    /// Hides a player's name from you, and keeps them out of leagues you own.
    func block(_ userID: String, in league: League.ID) async throws
    func unblock(_ userID: String) async throws
    func blockedPlayers() async throws -> [BlockedPlayer]
    func seasonBoard(_ league: League.ID) async throws -> [SeasonRow]
    /// Every scored competition this season, best score first within each.
    func showResults(_ league: League.ID) async throws -> [ShowRow]
    func contestBoard(_ league: League.ID, contest: Contest.ID) async throws -> [ContestRow]

    func picks() async throws -> [Pick]
    /// `refused` means the server will never take this pick, usually because the contest locked.
    func push(_ pick: Pick) async throws -> PushResult
}

struct SupabasePlayerService: PlayerService {
    let client: SupabaseClient

    func isSignedIn() async -> Bool { await client.isSignedIn }
    func signIn(appleToken: String, nonce: String) async throws { try await client.signIn(appleToken: appleToken, nonce: nonce) }
    func signOut() async { await client.signOut() }
    func deleteAccount(appleCode: String?) async throws -> Bool {
        struct Reply: Decodable { let revoked: Bool }
        let reply: Reply = try await client.callServer("delete-account", ["code": appleCode ?? ""])
        await client.forgetSession()
        return reply.revoked
    }
    func displayName() async throws -> String? { try await client.call("my_profile") }
    func setDisplayName(_ name: String) async throws -> String { try await client.call("set_display_name", ["p_name": name]) }

    func leagues() async throws -> [League] { try await client.call("my_leagues") }
    func createLeague(name: String, circuit: Circuit) async throws -> League.ID {
        try await client.call("create_league", ["p_name": name, "p_circuit": circuit.rawValue])
    }
    func joinLeague(code: String) async throws -> League.ID { try await client.call("join_league", ["p_code": code]) }
    func leaveLeague(_ id: League.ID) async throws { try await client.run("leave_league", ["p_league_id": id]) }
    func removeMember(_ userID: String, from league: League.ID) async throws {
        try await client.run("remove_member", ["p_league_id": league, "p_user_id": userID])
    }
    func reportName(of userID: String?, in league: League.ID) async throws {
        var arguments = ["p_league_id": league]
        arguments["p_user_id"] = userID
        try await client.run("report_name", arguments)
    }
    func block(_ userID: String, in league: League.ID) async throws {
        try await client.run("block_player", ["p_league_id": league, "p_user_id": userID])
    }
    func unblock(_ userID: String) async throws { try await client.run("unblock_player", ["p_user_id": userID]) }
    func blockedPlayers() async throws -> [BlockedPlayer] { try await client.call("my_blocks") }
    func seasonBoard(_ league: League.ID) async throws -> [SeasonRow] {
        try await client.call("season_leaderboard", ["p_league_id": league])
    }
    func showResults(_ league: League.ID) async throws -> [ShowRow] {
        try await client.call("show_results", ["p_league_id": league])
    }
    func contestBoard(_ league: League.ID, contest: Contest.ID) async throws -> [ContestRow] {
        try await client.call("contest_leaderboard", ["p_league_id": league, "p_contest_id": contest])
    }

    private struct PickRow: Decodable {
        let contestId: String
        let ranking: [Ensemble.ID]
        let scores: [Ensemble.ID: Double]
    }

    func picks() async throws -> [Pick] {
        let rows: [PickRow] = try await client.call("my_picks")
        return rows.map { Pick(contestID: $0.contestId, ranking: $0.ranking, scores: $0.scores) }
    }

    func push(_ pick: Pick) async throws -> PushResult {
        struct Arguments: Encodable {
            let p_contest_id: String
            let p_ranking: [Ensemble.ID]
            let p_scores: [Ensemble.ID: Double]
        }
        do {
            try await client.run("save_pick", Arguments(p_contest_id: pick.contestID, p_ranking: pick.ranking, p_scores: pick.scores))
            return .saved
        } catch let error as ServerError where [404, 409, 422].contains(error.status) {
            return .refused
        }
    }
}
