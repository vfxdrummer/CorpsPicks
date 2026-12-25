import SwiftUI

struct LeaguesView: View {
    @Environment(PlayerStore.self) private var player
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case create, join, account
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch player.account {
                    case .unknown:
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    case .signedOut:
                        SignInCard()
                    case .needsName:
                        NameCard(suggestion: player.suggestedName)
                    case .ready:
                        leagues
                    }
                    if let message = player.errorMessage, sheet == nil { Notice(message: message) }
                }
                .padding(16)
            }
            .refreshable { await player.refresh() }
            .nightBackground()
            .navigationTitle("Leagues")
            .navigationDestination(for: League.self) { LeagueView(league: $0) }
            .toolbar {
                if case .ready = player.account {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Your Account", systemImage: "person.crop.circle") { open(.account) }
                    }
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .create: CreateLeagueView()
                case .join: JoinLeagueView()
                case .account: AccountView()
                }
            }
        }
    }

    private func open(_ sheet: Sheet) {
        player.errorMessage = nil
        self.sheet = sheet
    }

    @ViewBuilder
    private var leagues: some View {
        if player.leagues.isEmpty && !player.isLoading {
            VStack(spacing: 10) {
                Image("badge-league").resizable().scaledToFit().frame(height: 150).accessibilityHidden(true)
                Text("Play against your people").font(.poster(.title))
                Text("Start a league and share the code, or enter a code someone sent you.")
                    .foregroundStyle(Color.haze)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        ForEach(Array(player.leagues.enumerated()), id: \.element.id) { index, league in
            NavigationLink(value: league) { LeagueCard(league: league, flag: .turn(index)) }
                .buttonStyle(CardButtonStyle())
        }
        HStack(spacing: 12) {
            BigButton(title: "Start a League", flag: .blue) { open(.create) }
            BigButton(title: "Join a League", flag: .white) { open(.join) }
        }
        .padding(.top, 6)
    }
}

struct BigButton: View {
    let title: String
    var flag = Flag.blue
    let action: () async -> Void
    @State private var isWorking = false

    var body: some View {
        Button {
            isWorking = true
            Task {
                await action()
                isWorking = false
            }
        } label: {
            Text(title)
                .font(.poster(.title3))
                .frame(maxWidth: .infinity, minHeight: 52)
                .opacity(isWorking ? 0 : 1)
                .overlay { if isWorking { ProgressView().tint(flag.ink) } }
                .foregroundStyle(flag.ink)
                .background(flag.fill, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(CardButtonStyle())
        .disabled(isWorking)
    }
}

private struct LeagueCard: View {
    let league: League
    let flag: Flag

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(league.name).font(.poster(.title)).multilineTextAlignment(.leading)
                Text("\(league.circuit.shortName) \(String(league.season)), ^[\(league.members) player](inflect: true)")
                    .font(.subheadline.weight(.medium))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: -2) {
                Text(league.place.ordinal).font(.poster(.largeTitle))
                Text("^[\(league.points) point](inflect: true)").font(.subheadline.weight(.medium))
            }
        }
        .foregroundStyle(flag.ink)
        .padding(16)
        .background(flag.fill, in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }
}

extension Int {
    /// 1st, 2nd, 3rd, 4th.
    var ordinal: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: self as NSNumber) ?? "\(self)"
    }
}

/// A sheet with one text field and one action, which closes when the action works.
private struct EntrySheet<Extra: View>: View {
    let title: String
    let prompt: String
    let action: String
    @Binding var text: String
    var capitalization = TextInputAutocapitalization.words
    let canSubmit: Bool
    let submit: () async -> Bool
    @ViewBuilder let extra: Extra

    @Environment(PlayerStore.self) private var player
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Color.haze))
                        .font(.poster(.title))
                        .textInputAutocapitalization(capitalization)
                        .autocorrectionDisabled()
                        .focused($isFocused)
                        .padding(14)
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
                    extra
                    if let message = player.errorMessage { Notice(message: message) }
                    BigButton(title: action) {
                        if await submit() { dismiss() }
                    }
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.5)
                }
                .padding(16)
            }
            .nightBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { isFocused = true }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }
}

private struct CreateLeagueView: View {
    @Environment(PlayerStore.self) private var player
    @Environment(EventStore.self) private var eventStore
    @State private var name = ""
    @State private var circuit = Circuit.dci

    private var circuits: [Circuit] {
        Circuit.allCases.filter { circuit in eventStore.events.contains { $0.circuit == circuit } }
    }

    var body: some View {
        EntrySheet(title: "Start a League", prompt: "League name", action: "Start League", text: $name,
                   canSubmit: name.trimmingCharacters(in: .whitespaces).count >= 2,
                   submit: { await player.createLeague(name: name, circuit: circuit) }) {
            if circuits.count > 1 {
                Picker("Circuit", selection: $circuit) {
                    ForEach(circuits) { Text($0.shortName).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Text("You'll get a code to share. Everyone's picks count from the first show of the season, including picks made before they joined.")
                .font(.subheadline)
                .foregroundStyle(Color.haze)
        }
        .onAppear { if let first = circuits.first { circuit = first } }
    }
}

private struct JoinLeagueView: View {
    @Environment(PlayerStore.self) private var player
    @State private var code = ""

    var body: some View {
        EntrySheet(title: "Join a League", prompt: "6-letter code", action: "Join League", text: $code,
                   capitalization: .characters, canSubmit: code.filter { $0.isLetter || $0.isNumber }.count == 6,
                   submit: { await player.joinLeague(code: code) }) {
            Text("Ask whoever runs the league for the code.").font(.subheadline).foregroundStyle(Color.haze)
        }
    }
}
