import SwiftUI

struct MyPicksView: View {
    @Environment(EventStore.self) private var eventStore
    @Environment(PickStore.self) private var pickStore

    private struct Entry: Identifiable {
        let event: Event
        let contest: Contest
        let scored: ScoredPick?
        var id: String { contest.id }
    }

    /// Newest first.
    private var entries: [Entry] {
        eventStore.events.reversed().flatMap { event in
            event.contests.compactMap { contest -> Entry? in
                guard let pick = pickStore.picks[contest.id] else { return nil }
                return Entry(event: event, contest: contest, scored: Scoring.score(pick, for: contest))
            }
        }
    }

    var body: some View {
        let entries = self.entries
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if let message = pickStore.errorMessage { Notice(message: message) }
                    ForEach(Circuit.allCases) { circuit in
                        let mine = entries.filter { $0.event.circuit == circuit }
                        if !mine.isEmpty {
                            total(for: circuit, mine)
                            ForEach(mine) { entry in
                                NavigationLink {
                                    ContestView(contest: entry.contest).environment(\.circuit, entry.event.circuit)
                                } label: {
                                    row(entry)
                                }
                                .buttonStyle(CardButtonStyle())
                            }
                        }
                    }
                }
                .padding(16)
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("No Picks Yet", systemImage: "checkmark.seal",
                                           description: Text("Open an event to pick your winners."))
                }
            }
            .nightBackground()
            .navigationTitle("My Picks")
            .toolbar { RulesButton() }
        }
    }

    private func total(for circuit: Circuit, _ mine: [Entry]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(mine.reduce(0) { $0 + ($1.scored?.points ?? 0) * $1.event.pointsMultiplier }, format: .number)
                .font(.system(size: 96, weight: .black).width(.compressed))
                .foregroundStyle(Color.brass)
            Text("\(circuit.shortName) points").font(.poster(.title2))
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ entry: Entry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.event.name).font(.poster(.title3)).multilineTextAlignment(.leading)
                Text(entry.contest.name).font(.subheadline).foregroundStyle(Color.haze)
                if entry.event.isDouble { Text("Counts double").font(.footnote.weight(.semibold)).foregroundStyle(Color.brass) }
                if pickStore.localOnly.contains(entry.contest.id) {
                    Text("Made before you signed in, so not in leagues").font(.footnote).foregroundStyle(Color.haze)
                }
            }
            Spacer()
            if let scored = entry.scored {
                if let medal = scored.medal { MedalImage(medal: medal) }
                Text("\(scored.points) of \(scored.maximumPoints)").font(.poster(.title2)).foregroundStyle(Color.brass)
            } else {
                Text("Pending").foregroundStyle(Color.haze)
            }
        }
        .foregroundStyle(Color.chalk)
        .padding(14)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
