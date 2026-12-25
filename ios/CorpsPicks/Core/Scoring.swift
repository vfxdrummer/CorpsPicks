import Foundation

struct Standing: Hashable, Identifiable, Sendable {
    let ensembleID: Ensemble.ID
    let total: Double
    /// Tied ensembles share a place, and the next place is skipped: 1, 2, 2, 4.
    let place: Int
    /// Every position the tie covers. Two ensembles tied for second cover 2...3.
    let positions: ClosedRange<Int>

    var id: String { ensembleID }
}

struct ScoredPick: Hashable, Sendable {
    struct Line: Hashable, Identifiable, Sendable {
        let ensembleID: Ensemble.ID
        let predictedPlace: Int
        /// Nil when the ensemble has no score, for example after a withdrawal.
        let actualPlace: Int?
        let predictedScore: Double?
        /// For the place, including the winner bonus.
        let placePoints: Int
        /// For how close the predicted score was.
        let scorePoints: Int

        var points: Int { placePoints + scorePoints }
        var id: String { ensembleID }
    }

    let lines: [Line]
    let points: Int
    let maximumPoints: Int
    /// How far the score given to the first-place pick was from the winning score. Lower wins a tie.
    let tiebreakerError: Double?
}

/// Awarded for each contest by share of the possible points.
enum Medal: String, CaseIterable, Sendable {
    case gold, silver, bronze

    var threshold: Double {
        switch self {
        case .gold: 0.8
        case .silver: 0.6
        case .bronze: 0.4
        }
    }
}

extension ScoredPick {
    /// Nil below the bronze mark.
    var medal: Medal? {
        guard maximumPoints > 0 else { return nil }
        let share = Double(points) / Double(maximumPoints)
        return Medal.allCases.first { share >= $0.threshold }
    }
}

enum Scoring {
    static let exactPoints = 10
    static let offByOnePoints = 5
    static let winnerBonus = 5
    /// Points for a predicted score, closest first. `within` is the largest miss that counts.
    static let scoreTiers: [(within: Double, points: Int)] = [(0.5, 5), (1, 3), (2, 1)]

    static func scorePoints(predicted: Double, actual: Double) -> Int {
        // Compare in thousandths, so exactly half a point off counts as half a point.
        let miss = Int((abs(predicted - actual) * 1000).rounded())
        return scoreTiers.first { miss <= Int(($0.within * 1000).rounded()) }?.points ?? 0
    }

    static func standings(for contest: Contest) -> [Standing] {
        // Compare in thousandths so floating point noise can't break a tie.
        func key(_ score: Score) -> Int { Int((score.total * 1000).rounded()) }

        let counts = Dictionary(grouping: contest.scores, by: key).mapValues(\.count)
        let sorted = contest.scores.sorted {
            key($0) != key($1) ? key($0) > key($1) : $0.ensembleID < $1.ensembleID
        }
        return sorted.map { score in
            let place = 1 + contest.scores.filter { key($0) > key(score) }.count
            let last = place + counts[key(score), default: 1] - 1
            return Standing(ensembleID: score.ensembleID, total: score.total,
                            place: place, positions: place...last)
        }
    }

    /// Nil until the contest has scores.
    static func score(_ pick: Pick, for contest: Contest) -> ScoredPick? {
        let standings = standings(for: contest)
        guard let winner = standings.first else { return nil }

        let lines = pick.ranking.prefix(contest.pickCount).enumerated().map { index, id in
            let predicted = index + 1
            let guess = pick.scores[id]
            guard let standing = standings.first(where: { $0.ensembleID == id }) else {
                return ScoredPick.Line(ensembleID: id, predictedPlace: predicted, actualPlace: nil,
                                       predictedScore: guess, placePoints: 0, scorePoints: 0)
            }
            return ScoredPick.Line(
                ensembleID: id, predictedPlace: predicted, actualPlace: standing.place, predictedScore: guess,
                placePoints: points(predicted: predicted, actual: standing.positions),
                scorePoints: guess.map { scorePoints(predicted: $0, actual: standing.total) } ?? 0
            )
        }
        return ScoredPick(
            lines: lines,
            points: lines.reduce(0) { $0 + $1.points },
            maximumPoints: contest.pickCount * (exactPoints + (scoreTiers.first?.points ?? 0)) + winnerBonus,
            tiebreakerError: pick.ranking.first.flatMap { pick.scores[$0] }.map { abs($0 - winner.total) }
        )
    }

    private static func points(predicted: Int, actual: ClosedRange<Int>) -> Int {
        if actual.contains(predicted) {
            return exactPoints + (predicted == 1 ? winnerBonus : 0)
        }
        let distance = predicted < actual.lowerBound
            ? actual.lowerBound - predicted
            : predicted - actual.upperBound
        return distance == 1 ? offByOnePoints : 0
    }
}
