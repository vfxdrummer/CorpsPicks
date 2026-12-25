import Foundation

/// Marching formations for the animated field. Points are 0...1 across and 0...1 deep.
enum Formation: Int, CaseIterable, Sendable {
    case block, arcs, diamond, wave, star

    static let performers = 60

    var points: [CGPoint] {
        (0..<Self.performers).map { index in
            let i = Double(index)
            let t = i / Double(Self.performers)
            switch self {
            case .block:
                let column = Double(index % 12), row = Double(index / 12)
                return CGPoint(x: 0.17 + column * 0.06, y: 0.22 + row * 0.14)
            case .arcs:
                let row = Double(index / 20), along = Double(index % 20) / 19
                let angle = Double.pi * (0.08 + along * 0.84)
                let radius = 0.24 + row * 0.1
                return CGPoint(x: 0.5 - cos(angle) * radius, y: 0.95 - sin(angle) * radius * 1.75)
            case .diamond:
                let ring = Double(index % 3) + 1
                let side = (Double(index / 3) / 20) * 4
                let step = side.truncatingRemainder(dividingBy: 1)
                let corners = [(0.0, -1.0), (1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)]
                let a = corners[Int(side)], b = corners[Int(side) + 1]
                return CGPoint(x: 0.5 + (a.0 + (b.0 - a.0) * step) * 0.13 * ring,
                               y: 0.5 + (a.1 + (b.1 - a.1) * step) * 0.14 * ring)
            case .wave:
                let line = Double(index % 3), along = Double(index / 3) / 19
                return CGPoint(x: 0.08 + along * 0.84,
                               y: 0.3 + line * 0.2 + sin(along * .pi * 3) * 0.12)
            case .star:
                let turn = t * 10
                let step = turn.truncatingRemainder(dividingBy: 1)
                func vertex(_ n: Int) -> (Double, Double) {
                    let radius = n % 2 == 0 ? 1.0 : 0.42
                    let angle = Double(n) * .pi / 5 - .pi / 2
                    return (cos(angle) * radius, sin(angle) * radius)
                }
                let a = vertex(Int(turn)), b = vertex(Int(turn) + 1)
                return CGPoint(x: 0.5 + (a.0 + (b.0 - a.0) * step) * 0.34,
                               y: 0.54 + (a.1 + (b.1 - a.1) * step) * 0.44)
            }
        }
    }

    /// Where everyone stands at a moment: hold a set, then march to the next one.
    static func positions(at time: TimeInterval, hold: Double = 2.5, move: Double = 4) -> [CGPoint] {
        let cycle = max(0, time) / (hold + move)
        let index = Int(cycle.truncatingRemainder(dividingBy: Double(allCases.count)))
        let elapsed = cycle.truncatingRemainder(dividingBy: 1) * (hold + move)
        let raw = max(0, elapsed - hold) / move
        let progress = raw * raw * (3 - 2 * raw)
        let from = allCases[index].points
        let to = allCases[(index + 1) % allCases.count].points
        return zip(from, to).map {
            CGPoint(x: $0.x + ($1.x - $0.x) * progress, y: $0.y + ($1.y - $0.y) * progress)
        }
    }
}
