import SwiftUI

struct ContestResultsView: View {
    let contest: Contest
    let pick: Pick?

    var body: some View {
        let standings = Scoring.standings(for: contest)
        let scoredPick = pick.flatMap { Scoring.score($0, for: contest) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let scoredPick {
                    points(scoredPick)
                    if !scoredPick.lines.isEmpty {
                        SectionTitle("Pick to placement").padding(.top, 10)
                        DrillChart(contest: contest, standings: standings, lines: scoredPick.lines)
                    }
                }
                SectionTitle("Scores").padding(.top, 10)
                VStack(spacing: 0) {
                    ForEach(standings) { standing in
                        HStack {
                            PlaceRow(place: standing.place,
                                     name: contest.ensemble(standing.ensembleID)?.name ?? standing.ensembleID,
                                     detail: detail(for: standing, in: scoredPick),
                                     numberColor: standing.place == 1 ? .brass : .haze)
                            Text(scoreText(standing.total))
                                .font(.poster(.title))
                                .monospacedDigit()
                                .foregroundStyle(standing.place == 1 ? Color.brass : Color.chalk)
                        }
                        .padding(.vertical, 6)
                        .accessibilityElement(children: .combine)
                        Divider().overlay(Color.haze.opacity(0.3))
                    }
                }
            }
            .padding(16)
        }
    }

    private func points(_ scored: ScoredPick) -> some View {
        HStack {
          VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(scored.points, format: .number)
                    .font(.system(size: 96, weight: .black).width(.compressed))
                Text("of \(scored.maximumPoints)").font(.poster(.title2))
            }
            if let error = scored.tiebreakerError {
                Text("Winning score guess was off by \(scoreText(error))").font(.subheadline.weight(.medium))
            }
          }
          Spacer(minLength: 0)
          if let medal = scored.medal { MedalImage(medal: medal, size: 110) }
        }
        .foregroundStyle(Color.night)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.chalk, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    private func detail(for standing: Standing, in scored: ScoredPick?) -> String? {
        guard let line = scored?.lines.first(where: { $0.ensembleID == standing.ensembleID }) else { return nil }
        guard let guess = line.predictedScore else { return "+\(line.points)" }
        return "You said \(scoreText(guess)), +\(line.points)"
    }

    private func scoreText(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(3)))
    }
}

/// Each pick marches from the place you gave it to the place it finished.
struct DrillChart: View {
    let contest: Contest
    let standings: [Standing]
    let lines: [ScoredPick.Line]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.circuit) private var circuit
    @ScaledMetric(relativeTo: .headline) private var rowHeight = 46.0
    @State private var progress = 0.0

    private func finish(_ line: ScoredPick.Line) -> Int? {
        standings.firstIndex { $0.ensembleID == line.ensembleID }
    }

    var body: some View {
        let shown = Array(standings.prefix(max(lines.count, (lines.compactMap(finish).max() ?? 0) + 1)))
        HStack(alignment: .top, spacing: 8) {
            column(lines.map { ($0.predictedPlace, $0.ensembleID, color($0)) }, alignment: .leading)
            GeometryReader { proxy in
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                    if let finish = finish(line) {
                        let start = CGPoint(x: 5, y: (Double(index) + 0.5) * rowHeight)
                        let end = CGPoint(x: proxy.size.width - 5, y: (Double(finish) + 0.5) * rowHeight)
                        Path { path in
                            path.move(to: start)
                            path.addCurve(to: end,
                                          control1: CGPoint(x: proxy.size.width * 0.5, y: start.y),
                                          control2: CGPoint(x: proxy.size.width * 0.5, y: end.y))
                        }
                        .trim(from: 0, to: progress)
                        .stroke(color(line), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.9).delay(Double(index) * 0.15),
                                   value: progress)
                        Circle().fill(color(line)).frame(width: 12, height: 12).position(start)
                        Circle().fill(color(line)).frame(width: 12, height: 12).position(end)
                    }
                }
            }
            .frame(minWidth: 60, maxWidth: 110)
            column(shown.map { standing in
                (standing.place, standing.ensembleID,
                 lines.first { $0.ensembleID == standing.ensembleID }.map(color) ?? Color.chalk.opacity(0.65))
            }, alignment: .trailing)
        }
        .frame(height: Double(max(lines.count, shown.count)) * rowHeight)
        .padding(14)
        .background(circuit.surfaceDark, in: RoundedRectangle(cornerRadius: 18))
        .onAppear { progress = 1 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.map { line in
            let name = contest.ensemble(line.ensembleID)?.name ?? line.ensembleID
            let actual = line.actualPlace.map { "finished \($0)" } ?? "did not score"
            return "\(name): picked \(line.predictedPlace), \(actual), \(line.points) points"
        }.joined(separator: ". "))
    }

    private func column(_ rows: [(Int, Ensemble.ID, Color)], alignment: Alignment) -> some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.1) { place, id, color in
                HStack(spacing: 6) {
                    Text(place, format: .number).font(.poster(.title3))
                    Text(contest.ensemble(id)?.name ?? id)
                        .font(.poster(.subheadline))
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: alignment)
                .frame(height: rowHeight)
            }
        }
    }

    /// Brass for exact, white for one off, orange for a miss.
    private func color(_ line: ScoredPick.Line) -> Color {
        line.placePoints >= Scoring.exactPoints ? .brass : line.placePoints > 0 ? .chalk : .flare
    }
}
