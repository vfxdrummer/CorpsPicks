import SwiftUI

struct ContestView: View {
    @Environment(EventStore.self) private var eventStore
    @Environment(PickStore.self) private var pickStore
    private let initialContest: Contest

    init(contest: Contest) { initialContest = contest }

    private var contest: Contest { eventStore.contest(initialContest.id) ?? initialContest }

    var body: some View {
        // Re-checks the clock so the editor closes when picks lock.
        TimelineView(.periodic(from: .now, by: 15)) { context in
            switch contest.status(at: context.date) {
            case .open:
                PickEditorView(contest: contest, pick: pickStore.picks[contest.id])
            case .locked:
                LockedPickView(contest: contest, pick: pickStore.picks[contest.id])
            case .scored:
                ContestResultsView(contest: contest, pick: pickStore.picks[contest.id])
            }
        }
        .refreshable { await eventStore.load() }
        .nightBackground()
        .navigationTitle(contest.name)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { RulesButton() } }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct LockedPickView: View {
    let contest: Contest
    let pick: Pick?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Notice(message: "Picks are locked. Scores aren't in yet.", systemImage: "lock.fill")
                    .padding(16)
                ForEach(Array((pick?.ranking ?? []).enumerated()), id: \.element) { index, id in
                    PlaceRow(place: index + 1, name: contest.ensemble(id)?.name ?? id)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(TurfStripe(index: index))
                }
            }
        }
    }
}

/// A place painted on the field like a yard number, then the name.
struct PlaceRow: View {
    let place: Int
    let name: String
    var detail: String?
    var numberColor = Color.chalk

    var body: some View {
        HStack(spacing: 14) {
            Text(place, format: .number)
                .font(.poster(.largeTitle))
                .foregroundStyle(numberColor)
                .frame(minWidth: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.poster(.title3))
                if let detail {
                    Text(detail).font(.subheadline).opacity(0.85)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.chalk)
        .accessibilityElement(children: .combine)
    }
}
