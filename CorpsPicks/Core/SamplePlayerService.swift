import Foundation

/// An invented player and league, so the league screens can be seen without an account.
actor SamplePlayerService: PlayerService {
    private var signedIn = true
    private var name: String? = "You"
    private var all = [
        League(id: "sample-1", name: "Old Snareline", code: "SNARE7", circuit: .dci, season: 2027,
               isOwner: true, members: 5, place: 2, points: 56),
        League(id: "sample-2", name: "Guard Parents", code: "FLAGS2", circuit: .wgi, season: 2027,
               isOwner: false, members: 3, place: 1, points: 41)
    ]

    func isSignedIn() async -> Bool { signedIn }
    func signIn(appleToken: String, nonce: String) async throws { signedIn = true }
    func signOut() async { signedIn = false }
    func deleteAccount(appleCode: String?) async throws -> Bool { signedIn = false; return true }
    func displayName() async throws -> String? { name }
    func setDisplayName(_ name: String) async throws -> String { self.name = name; return name }
    func leagues() async throws -> [League] { all }

    func createLeague(name: String, circuit: Circuit) async throws -> League.ID {
        let league = League(id: UUID().uuidString, name: name, code: "NEW234", circuit: circuit, season: 2027,
                            isOwner: true, members: 1, place: 1, points: 0)
        all.append(league)
        return league.id
    }
    func joinLeague(code: String) async throws -> League.ID {
        throw ServerError(status: 400, message: "No league has that code")
    }
    func leaveLeague(_ id: League.ID) async throws { all.removeAll { $0.id == id } }
    func removeMember(_ userID: String, from league: League.ID) async throws {}
    func reportName(of userID: String?, in league: League.ID) async throws {}
    func block(_ userID: String, in league: League.ID) async throws {}
    func unblock(_ userID: String) async throws {}
    func blockedPlayers() async throws -> [BlockedPlayer] { [] }

    func seasonBoard(_ league: League.ID) async throws -> [SeasonRow] {
        [SeasonRow(userId: "1", displayName: "Marcus T", isMe: false, place: 1, points: 68, gold: 1, silver: 0, bronze: 0),
         SeasonRow(userId: "me", displayName: "You", isMe: true, place: 2, points: 56, gold: 0, silver: 1, bronze: 0),
         SeasonRow(userId: "2", displayName: "Jess R", isMe: false, place: 3, points: 41, gold: 0, silver: 0, bronze: 1),
         SeasonRow(userId: "3", displayName: "Coach Dee", isMe: false, place: 4, points: 22, gold: 0, silver: 0, bronze: 0),
         SeasonRow(userId: "4", displayName: "Sam", isMe: false, place: 5, points: 0, gold: 0, silver: 0, bronze: 0)]
    }

    func showResults(_ league: League.ID) async throws -> [ShowRow] {
        [("1", "Marcus T", 1, 68), ("me", "You", 2, 56), ("2", "Jess R", 3, 41), ("3", "Coach Dee", 4, 22)].map {
            ShowRow(eventId: "dci-river-city", userId: $0.0, displayName: $0.1, isMe: $0.0 == "me",
                    place: $0.2, points: $0.3, maximum: 130)
        }
    }

    func contestBoard(_ league: League.ID, contest: Contest.ID) async throws -> [ContestRow] {
        let order = ["iron-harbor", "high-meridian", "northern-lanterns", "copper-canyon", "river-sentinels"]
        return [
            ContestRow(userId: "1", displayName: "Marcus T", isMe: false, hasPick: true, ranking: order,
                       scores: ["iron-harbor": 90], place: 1, points: 68, maximum: 80),
            ContestRow(userId: "me", displayName: "You", isMe: true, hasPick: true, ranking: SampleData.picks[0].ranking,
                       scores: SampleData.picks[0].scores, place: 2, points: 56, maximum: 80),
            ContestRow(userId: "4", displayName: "Sam", isMe: false, hasPick: false, ranking: nil, scores: nil,
                       place: nil, points: nil, maximum: nil)
        ]
    }

    func picks() async throws -> [Pick] { SampleData.picks }
    func push(_ pick: Pick) async throws -> PushResult { .saved }
}
