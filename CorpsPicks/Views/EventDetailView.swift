import SwiftUI

struct EventDetailView: View {
    @Environment(EventStore.self) private var eventStore
    @Environment(PickStore.self) private var pickStore
    private let initialEvent: Event

    init(event: Event) { initialEvent = event }

    private var event: Event { eventStore.event(initialEvent.id) ?? initialEvent }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(event.name).font(.poster(.largeTitle)).accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 4) {
                    Text(event.city).font(.headline)
                    Text(event.text(.dateTime.weekday(.wide).month(.wide).day()))
                    // Shown in the venue's time zone, with the zone named.
                    Text(event.timeConfirmed ? event.text(.dateTime.hour().minute().timeZone())
                                             : "Start time not announced")
                        .foregroundStyle(Color.haze)
                }
                if event.isDouble { DoublePointsTag() }
                Spacer().frame(height: 4)

                if event.contests.isEmpty {
                    Notice(message: "There's nothing to pick here yet. Check back closer to the show.", systemImage: "clock.fill")
                }
                ForEach(event.disciplines) { discipline in
                    if let name = discipline.name { disciplineTitle(name).padding(.top, 8) }
                    ForEach(discipline.contests) { contest in
                        NavigationLink {
                            ContestView(contest: contest).environment(\.circuit, event.circuit)
                        } label: {
                            card(contest, flag: flag(for: contest, in: discipline))
                        }
                        .buttonStyle(CardButtonStyle())
                    }
                }
            }
            .padding(16)
        }
        .refreshable { await eventStore.load() }
        .nightBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    /// WGI cards share a color within a discipline. DCI has few classes, so each gets its own.
    private func flag(for contest: Contest, in discipline: Event.Discipline) -> Flag {
        let index = discipline.name == nil
            ? event.contests.firstIndex { $0.id == contest.id }
            : event.disciplines.firstIndex { $0.id == discipline.id }
        return .turn(index ?? 0)
    }

    private func disciplineTitle(_ name: String) -> some View {
        HStack(spacing: 10) {
            if ["Guard", "Percussion", "Winds"].contains(name) {
                Image("badge-\(name.lowercased())")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 52)
                    .accessibilityHidden(true)
            }
            SectionTitle(name)
        }
    }

    private func card(_ contest: Contest, flag: Flag) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(contest.className).font(.poster(.title)).multilineTextAlignment(.leading)
                Text("^[\(contest.lineup.count) group](inflect: true)").font(.subheadline.weight(.medium))
            }
            Spacer()
            Text(summary(for: contest)).font(.headline)
            Image(systemName: "chevron.right").font(.headline)
        }
        .foregroundStyle(flag.ink)
        .padding(16)
        .background(flag.fill, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private func summary(for contest: Contest) -> String {
        let pick = pickStore.picks[contest.id]
        switch contest.status(at: .now) {
        case .scored:
            guard let pick, let scored = Scoring.score(pick, for: contest) else { return "Scores in" }
            return "\(scored.points) points"
        case .locked:
            return "Locked"
        case .open:
            guard let pick else { return contest.lineup.isEmpty ? "Lineup soon" : "Make picks" }
            return "\(pick.ranking.count) of \(contest.pickCount) picked"
        }
    }
}
