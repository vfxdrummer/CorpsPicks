import Foundation

/// The organization that runs an event. Add a case here to support another one (BOA, for example).
enum Circuit: String, Codable, CaseIterable, Identifiable, Sendable {
    case dci, wgi

    var id: String { rawValue }
    var shortName: String { rawValue.uppercased() }
}

/// A corps, guard, percussion ensemble or winds group.
struct Ensemble: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let hometown: String
}

struct Event: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let circuit: Circuit
    let name: String
    let city: String
    let timeZoneID: String
    let startsAt: Date
    /// False when only the date is known, so the app doesn't show a made-up time.
    var timeConfirmed = true
    /// 2 for championship events, which count double in standings and competition results.
    var pointsMultiplier = 1
    let contests: [Contest]

    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
    var isFullyScored: Bool { !contests.isEmpty && contests.allSatisfy { !$0.scores.isEmpty } }
    var isDouble: Bool { pointsMultiplier > 1 }
    var hasScores: Bool { contests.contains { !$0.scores.isEmpty } }
}

extension Event {
    /// Contests that share a discipline, such as WGI's guard, percussion and winds.
    struct Discipline: Identifiable, Sendable {
        /// Nil for events that aren't split up, which covers DCI.
        let name: String?
        var contests: [Contest]
        var id: String { name ?? "" }
    }

    /// In the order each discipline first appears.
    var disciplines: [Discipline] {
        var result: [Discipline] = []
        for contest in contests {
            if let index = result.firstIndex(where: { $0.name == contest.disciplineName }) {
                result[index].contests.append(contest)
            } else {
                result.append(Discipline(name: contest.disciplineName, contests: [contest]))
            }
        }
        return result
    }
}

/// One judged class within an event, such as World Class or Independent A guard.
/// Picks are always made for a contest, never for a whole event.
struct Contest: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    let locksAt: Date
    let lineup: [Ensemble]
    /// Empty until scores are released.
    let scores: [Score]

    static let maximumPicks = 5
    private static let separator = " · "

    /// "Guard" in "Guard · Independent A". Nil when the name has no discipline.
    var disciplineName: String? {
        name.range(of: Self.separator).map { String(name[..<$0.lowerBound]) }
    }
    /// The name without its discipline.
    var className: String {
        name.range(of: Self.separator).map { String(name[$0.upperBound...]) } ?? name
    }

    /// Big WGI classes can have dozens of entries, so only the top few are picked.
    var pickCount: Int { min(Self.maximumPicks, lineup.count) }

    func ensemble(_ id: Ensemble.ID) -> Ensemble? { lineup.first { $0.id == id } }

    func status(at now: Date) -> ContestStatus {
        if !scores.isEmpty { return .scored }
        return now < locksAt ? .open : .locked
    }
}

enum ContestStatus: Sendable { case open, locked, scored }

struct Score: Codable, Hashable, Sendable {
    let ensembleID: Ensemble.ID
    let total: Double
}

struct Pick: Codable, Hashable, Sendable {
    let contestID: Contest.ID
    /// First place first.
    var ranking: [Ensemble.ID]
    /// Predicted scores. Optional for each ensemble.
    var scores: [Ensemble.ID: Double] = [:]

    /// True when a lower-placed pick was given a higher score than one above it.
    var scoresContradictRanking: Bool {
        let given = ranking.compactMap { scores[$0] }
        return zip(given, given.dropFirst()).contains { $0 < $1 }
    }

    /// Reorders the scored picks among the spots they already hold, highest first.
    mutating func sortByScore() {
        let spots = ranking.indices.filter { scores[ranking[$0]] != nil }
        let sorted = spots.map { ranking[$0] }.enumerated().sorted {
            let left = scores[$0.element] ?? 0, right = scores[$1.element] ?? 0
            return left != right ? left > right : $0.offset < $1.offset
        }
        for (spot, pick) in zip(spots, sorted) { ranking[spot] = pick.element }
    }
}

extension Pick {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        contestID = try values.decode(Contest.ID.self, forKey: .contestID)
        ranking = try values.decode([Ensemble.ID].self, forKey: .ranking)
        // Picks saved before score predictions existed don't have this.
        scores = try values.decodeIfPresent([Ensemble.ID: Double].self, forKey: .scores) ?? [:]
    }
}
