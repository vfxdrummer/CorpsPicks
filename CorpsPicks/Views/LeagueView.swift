import SwiftUI

struct LeagueView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(EventStore.self) private var eventStore
    @Environment(\.dismiss) private var dismiss
    private let initialLeague: League

    @State private var rows: [SeasonRow] = []
    @State private var results: [Event.ID: [ShowRow]] = [:]
    @State private var loadError: String?
    @State private var isLoading = true
    @State private var isConfirmingLeave = false
    @State private var removing: SeasonRow?
    @State private var blocking: SeasonRow?
    @State private var hasReported = false

    init(league: League) { initialLeague = league }

    private var league: League { player.leagues.first { $0.id == initialLeague.id } ?? initialLeague }

    /// This season's competitions with at least one class locked, newest first.
    private var shows: [Event] {
        eventStore.events.reversed().filter { event in
            guard event.circuit == league.circuit else { return false }
            let year = Calendar.current.component(.year, from: event.startsAt)
            return (year == league.season || player.service is SamplePlayerService)
                && event.contests.contains { $0.status(at: .now) != .open }
        }
    }

    private func wins(_ row: SeasonRow) -> Int {
        results.values.filter { show in show.contains { $0.userId == row.userId && $0.place == 1 } }.count
    }

    private func winsText(_ row: SeasonRow) -> String? {
        switch wins(row) {
        case 0: nil
        case 1: "Won 1 show"
        case let count: "Won \(count) shows"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                invite
                SectionTitle("Season standings").padding(.top, 10)
                if let loadError { Notice(message: loadError) }
                if isLoading && rows.isEmpty { ProgressView().frame(maxWidth: .infinity).padding() }
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        standing(row)
                        Divider().overlay(Color.haze.opacity(0.25))
                    }
                }
                .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))

                if !shows.isEmpty { SectionTitle("Competitions").padding(.top, 10) }
                ForEach(shows) { event in
                    NavigationLink {
                        CompetitionView(league: league, event: event, rows: results[event.id] ?? [])
                    } label: {
                        ShowCard(event: event, rows: results[event.id] ?? [])
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
            .padding(16)
        }
        .refreshable { await load() }
        .task { await load() }
        .nightBackground()
        .navigationTitle(league.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("League Options", systemImage: "ellipsis.circle") {
                    if !league.isOwner {
                        Button("Report League Name", systemImage: "flag") { report(nil) }
                    }
                    Button("Leave League", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        isConfirmingLeave = true
                    }
                }
            }
        }
        .confirmationDialog("Leave \(league.name)?", isPresented: $isConfirmingLeave, titleVisibility: .visible) {
            Button("Leave League", role: .destructive) {
                Task { if await player.leave(league) { dismiss() } else { loadError = player.errorMessage } }
            }
        } message: {
            Text(league.members == 1 ? "You're the only player, so the league will be deleted."
                 : league.isOwner ? "Your picks stay yours. The league passes to its longest-standing player."
                 : "Your picks stay yours, and you can rejoin with the code.")
        }
        .confirmationDialog("Remove \(removing?.displayName ?? "player")?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { row in
            Button("Remove Player", role: .destructive) {
                Task {
                    if await player.remove(row, from: league) { await load() } else { loadError = player.errorMessage }
                }
            }
        } message: { _ in
            Text("The league gets a new code, so they can't rejoin with the old one.")
        }
        .confirmationDialog("Block \(blocking?.displayName ?? "player")?",
                            isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }),
                            titleVisibility: .visible, presenting: blocking) { row in
            Button("Block Player", role: .destructive) {
                Task { if await player.block(row, in: league) { await load() } else { loadError = player.errorMessage } }
            }
        } message: { _ in
            Text("You won't see their name, and they can't join leagues you own. They aren't told. You can unblock them in Your Account.")
        }
        .alert("Thanks for telling us", isPresented: $hasReported) {
        } message: {
            Text("We'll take a look at that name.")
        }
    }

    private func report(_ row: SeasonRow?) {
        Task { if await player.report(row, in: league) { hasReported = true } else { loadError = player.errorMessage } }
    }

    private var invite: some View {
        HStack(spacing: 14) {
            Image("badge-league").resizable().scaledToFit().frame(height: 74).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("League code").font(.subheadline.weight(.medium))
                Text(league.code)
                    .font(.poster(.largeTitle))
                    .textSelection(.enabled)
                    .accessibilityLabel(league.code.map(String.init).joined(separator: " "))
            }
            Spacer()
            ShareLink(item: "Join my Corps Picks league, \(league.name). Open the app, go to Leagues, and enter the code \(league.code).") {
                Label("Invite", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .foregroundStyle(.white)
                    .background(Color.corpsBlue, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .foregroundStyle(Color.night)
        .padding(14)
        .background(Color.chalk, in: RoundedRectangle(cornerRadius: 18))
    }

    private func standing(_ row: SeasonRow) -> some View {
        HStack(spacing: 10) {
            PlaceRow(place: row.place, name: row.displayName, detail: winsText(row),
                     numberColor: row.place == 1 ? .brass : .haze)
            medals(row)
            Text(row.points, format: .number)
                .font(.poster(.title))
                .foregroundStyle(row.place == 1 ? Color.brass : Color.chalk)
                .frame(minWidth: 44, alignment: .trailing)
            if !row.isMe {
                Menu {
                    Button("Report Name", systemImage: "flag") { report(row) }
                    Button("Block Player", systemImage: "hand.raised") { blocking = row }
                    if league.isOwner {
                        Button("Remove from League", systemImage: "person.badge.minus", role: .destructive) { removing = row }
                    }
                } label: {
                    Image(systemName: "ellipsis").foregroundStyle(Color.haze).frame(width: 28, height: 44)
                }
                .accessibilityLabel("Options for \(row.displayName)")
            } else {
                // Keeps the points lined up with rows that have a menu.
                Color.clear.frame(width: 28, height: 44)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(row.isMe ? Color.corpsBlue.opacity(0.45) : .clear)
    }

    private func medals(_ row: SeasonRow) -> some View {
        HStack(spacing: 6) {
            ForEach([(Medal.gold, row.gold), (.silver, row.silver), (.bronze, row.bronze)], id: \.0) { medal, count in
                if count > 0 {
                    HStack(spacing: 1) {
                        MedalImage(medal: medal, size: 26)
                        if count > 1 { Text("\(count)").font(.caption.weight(.bold)) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(count) \(medal.rawValue)")
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let season = player.service.seasonBoard(league.id)
            async let shows = player.service.showResults(league.id)
            (rows, results) = (try await season, Dictionary(grouping: try await shows, by: \.eventId))
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}

/// A competition in the league's list, with who won it and how you did.
private struct ShowCard: View {
    let event: Event
    let rows: [ShowRow]

    private var headline: String {
        let winners = rows.filter { $0.place == 1 }
        guard let first = winners.first else { return event.hasScores ? "Nobody made picks" : "Waiting for scores" }
        let names = winners.count > 2 ? "\(winners.count)-way tie" : winners.map { $0.isMe ? "You" : $0.displayName }.joined(separator: " and ")
        return "\(names) won with \(first.points)"
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.name).font(.poster(.title3)).multilineTextAlignment(.leading)
                Text(event.text(.dateTime.month().day())).font(.subheadline).foregroundStyle(Color.haze)
                if event.isDouble { Text("Double points").font(.subheadline.weight(.semibold)).foregroundStyle(Color.brass) }
                Text(headline).font(.subheadline.weight(.semibold)).foregroundStyle(Color.leaf)
            }
            Spacer()
            if let mine = rows.first(where: \.isMe) {
                VStack(alignment: .trailing, spacing: -2) {
                    Text(mine.place.ordinal).font(.poster(.title)).foregroundStyle(mine.place == 1 ? Color.brass : Color.chalk)
                    Text("^[\(mine.points) point](inflect: true)").font(.subheadline).foregroundStyle(Color.haze)
                }
            }
            Image(systemName: "chevron.right").foregroundStyle(Color.haze)
        }
        .foregroundStyle(Color.chalk)
        .padding(14)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

/// The league's result for one competition, then each class.
private struct CompetitionView: View {
    let league: League
    let event: Event
    let rows: [ShowRow]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(event.name).font(.poster(.largeTitle)).accessibilityAddTraits(.isHeader)
                Text("\(event.text(.dateTime.weekday(.wide).month(.wide).day())), \(event.city)").foregroundStyle(Color.haze)

                if event.isDouble { DoublePointsTag() }

                if rows.isEmpty {
                    Notice(message: event.hasScores ? "Nobody in the league made picks for this one." : "Results appear here when scores are in.",
                           systemImage: "clock.fill")
                } else {
                    SectionTitle("Results").padding(.top, 10)
                    VStack(spacing: 0) {
                        ForEach(rows) { row in
                            HStack {
                                PlaceRow(place: row.place, name: row.displayName,
                                         numberColor: row.place == 1 ? .brass : .haze)
                                Text("\(row.points) of \(row.maximum)")
                                    .font(.poster(.title3))
                                    .foregroundStyle(row.place == 1 ? Color.brass : Color.chalk)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(row.isMe ? Color.corpsBlue.opacity(0.45) : .clear)
                            Divider().overlay(Color.haze.opacity(0.25))
                        }
                    }
                    .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
                }

                SectionTitle("Everyone's picks").padding(.top, 10)
                ForEach(Array(event.contests.enumerated()), id: \.element.id) { index, contest in
                    let isOpen = contest.status(at: .now) == .open
                    NavigationLink {
                        ContestBoardView(league: league, contest: contest).environment(\.circuit, league.circuit)
                    } label: {
                        let flag = Flag.turn(index)
                        HStack {
                            Text(contest.name).font(.poster(.title3)).multilineTextAlignment(.leading)
                            Spacer()
                            if isOpen { Text("Hidden until picks lock").font(.subheadline) }
                            Image(systemName: isOpen ? "lock.fill" : "chevron.right")
                        }
                        .foregroundStyle(flag.ink)
                        .padding(16)
                        .background(flag.fill, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
            .padding(16)
        }
        .nightBackground()
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// How everyone in the league did on one contest.
struct ContestBoardView: View {
    let league: League
    let contest: Contest

    @Environment(PlayerStore.self) private var player
    @State private var rows: [ContestRow] = []
    @State private var loadError: String?
    @State private var isLoading = true

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let loadError { Notice(message: loadError) }
                if isLoading && rows.isEmpty { ProgressView().frame(maxWidth: .infinity).padding() }
                ForEach(rows) { row in card(row) }
            }
            .padding(16)
        }
        .refreshable { await load() }
        .task { await load() }
        .nightBackground()
        .navigationTitle(contest.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func card(_ row: ContestRow) -> some View {
        let pick = row.ranking.map { Pick(contestID: contest.id, ranking: $0, scores: row.scores ?? [:]) }
        let scored = pick.flatMap { Scoring.score($0, for: contest) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let place = row.place {
                    Text(place.ordinal).font(.poster(.title)).foregroundStyle(place == 1 ? Color.brass : Color.haze)
                }
                Text(row.isMe ? "\(row.displayName) (you)" : row.displayName).font(.poster(.title2))
                Spacer()
                if let medal = scored?.medal { MedalImage(medal: medal) }
                if let points = row.points {
                    Text(points, format: .number).font(.poster(.title))
                } else {
                    Text(row.hasPick ? "Pending" : "No picks").foregroundStyle(Color.haze)
                }
            }
            if let pick, contest.scores.isEmpty {
                ForEach(Array(pick.ranking.enumerated()), id: \.element) { index, id in
                    HStack {
                        Text("\(index + 1)  \(contest.ensemble(id)?.name ?? "Left the lineup")")
                        Spacer()
                        if let score = pick.scores[id] {
                            Text(score.formatted(.number.precision(.fractionLength(3)))).monospacedDigit()
                        }
                    }
                    .font(.subheadline)
                }
            } else if let scored, !scored.lines.isEmpty {
                DrillChart(contest: contest, standings: Scoring.standings(for: contest), lines: scored.lines)
            }
        }
        .padding(14)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            rows = try await player.service.contestBoard(league.id, contest: contest.id)
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }
}
