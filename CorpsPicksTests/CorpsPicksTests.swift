import XCTest
@testable import CorpsPicks

final class ScoringTests: XCTestCase {
    private func contest(_ totals: [(String, Double)], lineup: [String]? = nil,
                         locksAt: Date = .distantPast) -> Contest {
        Contest(id: "c", name: "World Class", locksAt: locksAt,
                lineup: (lineup ?? totals.map(\.0)).map { Ensemble(id: $0, name: $0, hometown: "") },
                scores: totals.map { Score(ensembleID: $0.0, total: $0.1) })
    }

    func testPerfectPickEarnsMaximum() throws {
        let c = contest([("a", 90), ("b", 80), ("c", 70)])
        let result = try XCTUnwrap(Scoring.score(Pick(contestID: "c", ranking: ["a", "b", "c"]), for: c))
        XCTAssertEqual(result.points, 35)
        XCTAssertEqual(result.maximumPoints, 50)
    }

    func testOffByOneAndFartherMisses() throws {
        let c = contest([("a", 90), ("b", 80), ("c", 70)])
        let result = try XCTUnwrap(Scoring.score(Pick(contestID: "c", ranking: ["c", "a", "b"]), for: c))
        XCTAssertEqual(result.lines.map(\.points), [0, 5, 5])
    }

    func testTiesSharePlaceAndCreditEitherPosition() throws {
        let c = contest([("a", 90), ("b", 80.1), ("c", 80.1), ("d", 70)])
        XCTAssertEqual(Scoring.standings(for: c).map(\.place), [1, 2, 2, 4])
        let result = try XCTUnwrap(Scoring.score(Pick(contestID: "c", ranking: ["a", "c", "b", "d"],
                                                      scores: ["a": 90, "b": 80.6, "c": 79.6, "d": 70]), for: c))
        XCTAssertEqual(result.points, result.maximumPoints)
    }

    func testWithdrawnEnsembleScoresZero() throws {
        let c = contest([("a", 90)], lineup: ["a", "b"])
        let result = try XCTUnwrap(Scoring.score(Pick(contestID: "c", ranking: ["b", "a"]), for: c))
        XCTAssertNil(result.lines[0].actualPlace)
        XCTAssertEqual(result.points, 5)
    }

    func testTiebreakerAndUnscoredContest() throws {
        let pick = Pick(contestID: "c", ranking: ["a"], scores: ["a": 88])
        XCTAssertNil(Scoring.score(pick, for: contest([], lineup: ["a"])))
        let result = try XCTUnwrap(Scoring.score(pick, for: contest([("a", 90)])))
        XCTAssertEqual(try XCTUnwrap(result.tiebreakerError), 2, accuracy: 0.0001)
    }

    func testScorePredictionTiers() {
        let points = [88.45, 88.95, 87.95, 89.45, 90.45, 90.451].map { Scoring.scorePoints(predicted: $0, actual: 88.45) }
        XCTAssertEqual(points, [5, 5, 5, 3, 1, 0])
    }

    func testContradictingScoresCanBeSorted() {
        var pick = Pick(contestID: "c", ranking: ["a", "b", "c", "d"], scores: ["a": 80, "c": 90, "d": 85])
        XCTAssertTrue(pick.scoresContradictRanking)
        pick.sortByScore()
        XCTAssertEqual(pick.ranking, ["c", "b", "d", "a"])
        XCTAssertFalse(pick.scoresContradictRanking)
    }

    func testReadsPicksSavedBeforeScorePredictions() throws {
        let old = Data(#"{"contestID":"c","ranking":["a"],"winningScore":88}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(Pick.self, from: old), Pick(contestID: "c", ranking: ["a"]))
    }

    func testMedals() {
        func medal(_ points: Int) -> Medal? {
            ScoredPick(lines: [], points: points, maximumPoints: 80, tiebreakerError: nil).medal
        }
        XCTAssertEqual([80, 64, 63, 48, 47, 32, 31].map(medal), [.gold, .gold, .silver, .silver, .bronze, .bronze, nil])
    }

    func testLargeClassLimitsPicks() {
        XCTAssertEqual(contest([], lineup: (1...40).map(String.init)).pickCount, 5)
    }

    @MainActor func testPicksPersistAndLock() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/picks.json")
        let lock = Date(timeIntervalSince1970: 1_000)
        let c = contest([], lineup: ["a", "b"], locksAt: lock)
        let pick = Pick(contestID: "c", ranking: ["b", "a"], scores: ["b": 88.45])

        XCTAssertTrue(PickStore(fileURL: url).save(pick, for: c, now: lock.addingTimeInterval(-1)))
        let reloaded = PickStore(fileURL: url)
        XCTAssertEqual(reloaded.picks["c"], pick)
        XCTAssertFalse(reloaded.save(Pick(contestID: "c", ranking: ["a"]), for: c, now: lock))
        XCTAssertEqual(reloaded.picks["c"], pick)
    }

    @MainActor func testUnreadablePicksAreBackedUp() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("picks.json")
        try Data("nope".utf8).write(to: url)

        let store = PickStore(fileURL: url)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    @MainActor func testCircuitFilterAndSampleData() async {
        let store = EventStore(service: SampleEventService())
        await store.load()
        XCTAssertEqual(store.upcoming(nil).count, 3)
        XCTAssertEqual(store.upcoming(.wgi).map(\.id), ["wgi-desert"])
        XCTAssertEqual(store.scored(nil).map(\.id), ["wgi-lakeshore", "dci-river-city"])
        XCTAssertEqual(store.event("wgi-desert")?.disciplines.map(\.name), ["Guard", "Percussion", "Winds"])
        XCTAssertEqual(store.event("wgi-desert")?.contests[0].className, "Independent A")
        XCTAssertEqual(store.event("dci-prairie")?.disciplines.map(\.contests.count), [2])
        let contests = store.events.flatMap(\.contests)
        for pick in SampleData.picks {
            let match = contests.first { $0.id == pick.contestID }
            XCTAssertNotNil(match)
            XCTAssertTrue(pick.ranking.allSatisfy { match?.ensemble($0) != nil })
        }
    }
}

final class SupabaseDecodingTests: XCTestCase {
    func testDecodesOrdersAndSkipsUnknownCircuits() throws {
        let json = #"""
        [{"id":"e1","circuit":"wgi","name":"Regional","city":"Dayton, OH","time_zone":"America/New_York",
          "starts_at":"2027-02-13T15:00:00+00:00","time_confirmed":false,"points_multiplier":2,"contests":[
            {"id":"c2","name":"Winds","locks_at":"2027-02-13T18:00:00.5+00:00","position":2,"entries":[]},
            {"id":"c1","name":"Guard","locks_at":"2027-02-13T15:00:00+00:00","position":1,"entries":[
              {"position":2,"score":null,"ensembles":{"id":"b","name":"B","hometown":""}},
              {"position":1,"score":81.35,"ensembles":{"id":"a","name":"A","hometown":"Troy, OH"}}]}]},
         {"id":"e2","circuit":"future","name":"X","city":"","time_zone":"UTC","starts_at":"2027-02-13T15:00:00+00:00","time_confirmed":true,"points_multiplier":1,"contests":[]}]
        """#
        let events = try SupabaseEventService.decode(Data(json.utf8))
        XCTAssertEqual(events.map(\.id), ["e1"])
        XCTAssertEqual(events[0].contests.map(\.id), ["c1", "c2"])
        XCTAssertEqual(events[0].contests[0].lineup.map(\.id), ["a", "b"])
        XCTAssertEqual(events[0].contests[0].scores, [Score(ensembleID: "a", total: 81.35)])
        XCTAssertFalse(events[0].isFullyScored)
        XCTAssertFalse(events[0].timeConfirmed)
        XCTAssertTrue(events[0].isDouble)
    }

    func testFormationsStayOnTheField() {
        for time in stride(from: 0.0, through: 40, by: 0.5) {
            let points = Formation.positions(at: time)
            XCTAssertEqual(points.count, Formation.performers)
            XCTAssertTrue(points.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }, "\(time)")
        }
    }
}
