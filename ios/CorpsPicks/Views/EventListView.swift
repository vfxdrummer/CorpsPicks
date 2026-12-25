import SwiftUI

struct EventListView: View {
    enum Mode { case upcoming, scored }

    let mode: Mode
    @Binding var circuitFilter: String

    @Environment(EventStore.self) private var eventStore

    private struct Month: Identifiable {
        let id: String
        var events: [(index: Int, event: Event)]
    }

    private var circuits: [Circuit] {
        Circuit.allCases.filter { circuit in eventStore.events.contains { $0.circuit == circuit } }
    }

    /// Nil for all. Ignores a saved choice that has no events, or the list would look empty.
    private var selectedCircuit: Circuit? {
        Circuit(rawValue: circuitFilter).flatMap { circuits.contains($0) ? $0 : nil }
    }

    private var events: [Event] {
        mode == .upcoming ? eventStore.upcoming(selectedCircuit) : eventStore.scored(selectedCircuit)
    }

    private func months(_ events: [Event]) -> [Month] {
        var months: [Month] = []
        for (index, event) in events.enumerated() {
            let name = event.text(.dateTime.month(.wide).year())
            if months.last?.id == name {
                months[months.count - 1].events.append((index, event))
            } else {
                months.append(Month(id: name, events: [(index, event)]))
            }
        }
        return months
    }

    var body: some View {
        let events = self.events
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if mode == .upcoming, let next = events.first {
                        NavigationLink(value: next) { NextUpCard(event: next) }
                            .buttonStyle(CardButtonStyle())
                            .padding(.bottom, 8)
                    }
                    if let message = eventStore.errorMessage {
                        Notice(message: message)
                        Button("Try Again") { Task { await eventStore.load() } }
                            .buttonStyle(.borderedProminent)
                            .foregroundStyle(Color.night)
                    }
                    ForEach(months(mode == .upcoming ? Array(events.dropFirst()) : events)) { month in
                        SectionTitle(month.id).padding(.top, 12)
                        ForEach(month.events, id: \.event.id) { item in
                            NavigationLink(value: item.event) {
                                EventCard(event: item.event, flag: .turn(item.index))
                            }
                            .buttonStyle(CardButtonStyle())
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .overlay {
                if events.isEmpty && eventStore.errorMessage == nil {
                    if eventStore.isLoading {
                        ProgressView()
                    } else {
                        ContentUnavailableView(
                            mode == .upcoming ? "No Upcoming Events" : "No Scores Yet",
                            systemImage: "flag",
                            description: Text(mode == .upcoming ? "New shows appear here when they're announced."
                                                                : "Scores appear here after the first show.")
                        )
                    }
                }
            }
            .nightBackground()
            .navigationTitle(mode == .upcoming ? "Corps Picks" : "Scores")
            .toolbar {
                if circuits.count > 1 {
                    ToolbarItem(placement: .topBarLeading) { circuitMenu }
                }
                if mode == .upcoming {
                    ToolbarItem(placement: .topBarTrailing) { RulesButton() }
                }
            }
            .navigationDestination(for: Event.self) { EventDetailView(event: $0) }
            .refreshable { await eventStore.load() }
        }
    }

    private var circuitMenu: some View {
        Menu {
            Picker("Show", selection: $circuitFilter) {
                Text("All Shows").tag("")
                ForEach(circuits) { Text($0.shortName).tag($0.rawValue) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(selectedCircuit?.shortName ?? "All Shows").font(.headline)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
            }
            .padding(.horizontal, 6)
        }
        .accessibilityLabel("Showing \(selectedCircuit?.shortName ?? "all shows")")
    }
}

extension Event {
    /// Formats the start in the venue's own time zone.
    func text(_ style: Date.FormatStyle) -> String {
        var style = style
        style.timeZone = timeZone
        return startsAt.formatted(style)
    }

    /// "Today", "Tomorrow" or "183 days", counted on the venue's calendar.
    func countdown(now: Date = .now) -> String {
        var calendar = Calendar.current
        calendar.timeZone = timeZone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: startsAt)).day ?? 0
        switch days {
        case ..<0: return "Awaiting scores"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "\(days) days"
        }
    }
}

private struct NextUpCard: View {
    let event: Event

    @ViewBuilder
    private var artwork: some View {
        if event.circuit == .wgi {
            HStack(spacing: 14) {
                ForEach(["badge-guard", "badge-percussion", "badge-winds"], id: \.self) { name in
                    Image(name).resizable().scaledToFit()
                }
            }
            .frame(height: 104)
            .padding(.horizontal, 16)
            .accessibilityHidden(true)
        } else {
            Image("figures").resizable().scaledToFit().frame(height: 178).accessibilityHidden(true)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DrillField(circuit: event.circuit)
                .frame(height: 210)
                .overlay(alignment: event.circuit == .wgi ? .center : .bottomLeading) { artwork }
                .clipped()
            VStack(alignment: .leading, spacing: 6) {
                Text(event.name)
                    .font(.poster(.largeTitle))
                    .lineLimit(3)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
                if event.isDouble { DoublePointsTag() }
                HStack(alignment: .firstTextBaseline) {
                    Text("\(event.text(.dateTime.weekday(.wide).month().day())), \(event.city)")
                        .font(.subheadline.weight(.medium))
                        .multilineTextAlignment(.leading)
                    Spacer()
                    Text(event.countdown()).font(.poster(.title2))
                }
            }
            .foregroundStyle(Color.night)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.chalk)
        }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Next event")
    }
}

private struct EventCard: View {
    let event: Event
    let flag: Flag
    @Environment(PickStore.self) private var pickStore

    private var status: String? {
        if let contest = event.contests.first(where: { !$0.scores.isEmpty }),
           let winner = Scoring.standings(for: contest).first {
            let name = contest.ensemble(winner.ensembleID)?.name ?? winner.ensembleID
            return "\(name), \(winner.total.formatted(.number.precision(.fractionLength(3))))"
        }
        let picked = event.contests.filter { pickStore.picks[$0.id] != nil }.count
        return picked > 0 ? "\(picked) of \(event.contests.count) picked" : nil
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: -4) {
                Text(event.text(.dateTime.weekday(.abbreviated))).font(.caption.weight(.bold))
                Text(event.text(.dateTime.day())).font(.poster(.largeTitle))
            }
            .foregroundStyle(flag.ink)
            .padding(.trailing, 10)
            .frame(minWidth: 78, maxHeight: .infinity)
            .background(Silk().fill(flag.fill))

            VStack(alignment: .leading, spacing: 2) {
                Text(event.name)
                    .font(.poster(.title3))
                    .foregroundStyle(Color.chalk)
                    .multilineTextAlignment(.leading)
                Text(event.city).font(.subheadline).foregroundStyle(Color.haze)
                if event.isDouble { DoublePointsTag().padding(.vertical, 3) }
                if let status {
                    Text(status).font(.subheadline.weight(.semibold)).foregroundStyle(Color.leaf)
                }
            }
            .padding(.vertical, 12)
            Spacer(minLength: 8)
        }
        .frame(minHeight: 78)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
