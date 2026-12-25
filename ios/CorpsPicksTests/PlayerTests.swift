import XCTest
@testable import CorpsPicks

private actor FakeService: PlayerService {
    var stored: [Contest.ID: Pick] = [:]
    var locked: Set<Contest.ID> = []
    var offline = false
    var pushes = 0

    func set(offline: Bool) { self.offline = offline }
    func lock(_ id: Contest.ID) { locked.insert(id) }
    func put(_ pick: Pick) { stored[pick.contestID] = pick }

    func picks() async throws -> [Pick] {
        if offline { throw ServerError.unreachable }
        return Array(stored.values)
    }
    func push(_ pick: Pick) async throws -> PushResult {
        if offline { throw ServerError.unreachable }
        pushes += 1
        if locked.contains(pick.contestID) { return .refused }
        stored[pick.contestID] = pick.ranking.isEmpty ? nil : pick
        return .saved
    }

    func isSignedIn() async -> Bool { signedIn }
    func signIn(appleToken: String, nonce: String) async throws {}
    func signOut() async {}
    var signedIn = true
    func deleteAccount(appleCode: String?) async throws -> Bool {
        if offline { throw ServerError.unreachable }
        signedIn = false
        return appleCode != nil
    }
    func displayName() async throws -> String? { "Me" }
    func setDisplayName(_ name: String) async throws -> String { name }
    func leagues() async throws -> [League] { [] }
    func createLeague(name: String, circuit: Circuit) async throws -> League.ID { "" }
    func joinLeague(code: String) async throws -> League.ID { "" }
    func leaveLeague(_ id: League.ID) async throws {}
    func removeMember(_ userID: String, from league: League.ID) async throws {}
    func reportName(of userID: String?, in league: League.ID) async throws {}
    func block(_ userID: String, in league: League.ID) async throws {}
    func unblock(_ userID: String) async throws {}
    func blockedPlayers() async throws -> [BlockedPlayer] { [] }
    func seasonBoard(_ league: League.ID) async throws -> [SeasonRow] { [] }
    func showResults(_ league: League.ID) async throws -> [ShowRow] { [] }
    func contestBoard(_ league: League.ID, contest: Contest.ID) async throws -> [ContestRow] { [] }
}

final class PickSyncTests: XCTestCase {
    private func contest(_ id: String) -> Contest {
        Contest(id: id, name: "", locksAt: .distantFuture, lineup: ["a", "b"].map { Ensemble(id: $0, name: $0, hometown: "") }, scores: [])
    }
    private func newURL() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/p.json") }

    @MainActor func testFirstSyncSendsLocalPicksAndTakesServerPicks() async {
        let service = FakeService()
        await service.put(Pick(contestID: "server", ranking: ["b"]))
        let store = PickStore(fileURL: newURL())
        store.save(Pick(contestID: "mine", ranking: ["a"]), for: contest("mine"))
        store.connect(service)
        await store.sync()
        XCTAssertEqual(Set(store.picks.keys), ["mine", "server"])
        XCTAssertTrue(store.unsynced.isEmpty)
        let stored = await service.stored
        XCTAssertEqual(stored["mine"]?.ranking, ["a"])
    }

    @MainActor func testLateUnsentPickIsKeptButNotResent() async {
        let service = FakeService()
        await service.lock("old")
        let url = newURL()
        let store = PickStore(fileURL: url)
        store.save(Pick(contestID: "old", ranking: ["a"]), for: contest("old"))
        store.connect(service)
        await store.sync()
        await store.sync()
        XCTAssertEqual(store.picks["old"]?.ranking, ["a"])
        XCTAssertEqual(PickStore(fileURL: url).localOnly, ["old"])
        let pushes = await service.pushes
        XCTAssertEqual(pushes, 1)
    }

    @MainActor func testServerVersionReplacesARefusedEdit() async {
        let service = FakeService()
        await service.put(Pick(contestID: "c", ranking: ["a", "b"]))
        await service.lock("c")
        let store = PickStore(fileURL: newURL())
        store.save(Pick(contestID: "c", ranking: ["b", "a"]), for: contest("c"))
        store.connect(service)
        await store.sync()
        XCTAssertEqual(store.picks["c"]?.ranking, ["a", "b"])
        XCTAssertTrue(store.localOnly.isEmpty)
    }

    @MainActor func testOfflinePicksWaitAndDeletionsSync() async {
        let service = FakeService()
        await service.set(offline: true)
        let url = newURL()
        let store = PickStore(fileURL: url)
        store.connect(service)
        store.save(Pick(contestID: "c", ranking: ["a"]), for: contest("c"))
        await store.sync()
        XCTAssertEqual(PickStore(fileURL: url).unsynced, ["c"])
        await service.set(offline: false)
        await store.sync()
        XCTAssertTrue(store.unsynced.isEmpty)
        store.save(Pick(contestID: "c", ranking: []), for: contest("c"))
        await store.sync()
        let stored = await service.stored
        XCTAssertTrue(stored.isEmpty)
        XCTAssertTrue(store.picks.isEmpty)
    }

    @MainActor func testSigningOutLeavesNothingBehind() async {
        let url = newURL()
        let store = PickStore(fileURL: url)
        store.save(Pick(contestID: "c", ranking: ["a"]), for: contest("c"))
        store.disconnectAndClear()
        XCTAssertTrue(PickStore(fileURL: url).picks.isEmpty)
    }

    @MainActor func testDeletingClearsEverything() async {
        let store = PickStore(fileURL: newURL())
        let player = PlayerStore(service: FakeService(), pickStore: store)
        await player.refresh()
        store.save(Pick(contestID: "c", ranking: ["a"]), for: contest("c"))
        await player.deleteAccount(appleCode: "code")
        XCTAssertEqual(player.account, .signedOut)
        XCTAssertTrue(store.picks.isEmpty)
        XCTAssertNil(player.errorMessage)
    }

    @MainActor func testDeletingWithoutAppleExplainsTheLastStep() async {
        let player = PlayerStore(service: FakeService(), pickStore: PickStore(fileURL: newURL()))
        await player.refresh()
        await player.deleteAccount(appleCode: nil)
        XCTAssertEqual(player.account, .signedOut)
        XCTAssertEqual(player.errorMessage?.contains("Sign in with Apple"), true)
    }

    @MainActor func testFailedDeletionKeepsTheAccount() async {
        let service = FakeService()
        let store = PickStore(fileURL: newURL())
        let player = PlayerStore(service: service, pickStore: store)
        await player.refresh()
        store.save(Pick(contestID: "c", ranking: ["a"]), for: contest("c"))
        await service.set(offline: true)
        await player.deleteAccount(appleCode: "code")
        XCTAssertEqual(player.account, .ready(name: "Me"))
        XCTAssertFalse(store.picks.isEmpty)
        XCTAssertNotNil(player.errorMessage)
    }
}
