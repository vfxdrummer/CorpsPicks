import SwiftUI

/// Saves every change as it's made, so there is no Save button to forget.
struct PickEditorView: View {
    let contest: Contest

    @Environment(PickStore.self) private var pickStore
    @State private var ranking: [Ensemble.ID]
    /// What's typed in each score field.
    @State private var scoreTexts: [Ensemble.ID: String]
    @FocusState private var focusedScore: Ensemble.ID?

    init(contest: Contest, pick: Pick?) {
        self.contest = contest
        // Leave out anyone who has dropped from the lineup since the pick was made.
        _ranking = State(initialValue: pick?.ranking.filter { contest.ensemble($0) != nil } ?? [])
        _scoreTexts = State(initialValue: (pick?.scores ?? [:]).mapValues {
            $0.formatted(.number.precision(.fractionLength(0...3)))
        })
    }

    private var remaining: [Ensemble] { contest.lineup.filter { !ranking.contains($0.id) } }
    private var isFull: Bool { ranking.count >= contest.pickCount }

    /// Nil when the field is empty or isn't a possible score.
    private func score(_ id: Ensemble.ID) -> Double? {
        guard let text = scoreTexts[id], let value = try? Double(text, format: .number),
              (0...100).contains(value) else { return nil }
        return value
    }

    private var pick: Pick {
        var scores: [Ensemble.ID: Double] = [:]
        for id in ranking { scores[id] = score(id) }
        return Pick(contestID: contest.id, ranking: ranking, scores: scores)
    }

    private var hasImpossibleScore: Bool {
        ranking.contains { !(scoreTexts[$0] ?? "").isEmpty && score($0) == nil }
    }

    var body: some View {
        List {
            Section {
                ForEach(ranking, id: \.self) { id in
                    pickedRow(id)
                }
                .onMove { ranking.move(fromOffsets: $0, toOffset: $1) }
                .onDelete { ranking.remove(atOffsets: $0) }

                ForEach(min(ranking.count, contest.pickCount)..<contest.pickCount, id: \.self) { index in
                    openSpot(index)
                }

                if hasImpossibleScore {
                    note("Scores go from 0 to 100.", color: .flare)
                } else if pick.scoresContradictRanking && focusedScore == nil {
                    note("Your scores don't match your order.", color: .flare)
                    Button("Sort by score") {
                        var sorted = pick
                        sorted.sortByScore()
                        withAnimation(.snappy) { ranking = sorted.ranking }
                    }
                    .font(.headline)
                    .foregroundStyle(Color.leaf)
                    .listRowBackground(Color.night)
                    .listRowSeparator(.hidden)
                }
                note("Exact place \(Scoring.exactPoints) points, one off \(Scoring.offByOnePoints), winner \(Scoring.winnerBonus) more. Add scores for up to \(Scoring.scoreTiers.first?.points ?? 0) more each.")
                note("Touch and hold to reorder. Picks lock \(contest.locksAt.formatted(date: .abbreviated, time: .shortened)), your time.")
            } header: {
                SectionTitle("Your top \(contest.pickCount)").textCase(nil)
            }

            if !remaining.isEmpty {
                Section {
                    ForEach(remaining) { ensemble in
                        addButton(ensemble)
                    }
                } header: {
                    SectionTitle(isFull ? "Not picked" : "Tap to add").textCase(nil)
                }
            }

            if let message = pickStore.errorMessage {
                Notice(message: message).listRowBackground(Color.panel)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .sensoryFeedback(.selection, trigger: ranking)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Button("Next") { focusNext() }.disabled(focusedScore == ranking.last)
                Spacer()
                Button("Done") { focusedScore = nil }
            }
        }
        .onChange(of: pick) { _, pick in pickStore.save(pick, for: contest) }
    }

    private func focusNext() {
        guard let current = focusedScore, let index = ranking.firstIndex(of: current),
              index + 1 < ranking.count else { return }
        focusedScore = ranking[index + 1]
    }

    private func addButton(_ ensemble: Ensemble) -> some View {
        Button {
            withAnimation(.snappy) { ranking.append(ensemble.id) }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(ensemble.name).font(.poster(.title3)).foregroundStyle(Color.chalk)
                    Text(ensemble.hometown).font(.subheadline).foregroundStyle(Color.haze)
                }
                Spacer()
                if !isFull {
                    Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.leaf)
                }
            }
            .opacity(isFull ? 0.6 : 1)
        }
        .disabled(isFull)
        .listRowBackground(Color.panel)
        .listRowSeparatorTint(Color.haze.opacity(0.3))
    }

    private func note(_ text: String, color: Color = .haze) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(color)
            .listRowBackground(Color.night)
            .listRowSeparator(.hidden)
            .moveDisabled(true)
            .deleteDisabled(true)
    }

    private func openSpot(_ index: Int) -> some View {
        PlaceRow(place: index + 1, name: index == ranking.count ? "Pick someone below" : "Open")
            .opacity(index == ranking.count ? 0.9 : 0.5)
            .listRowBackground(TurfStripe(index: index))
            .listRowSeparator(.hidden)
            .moveDisabled(true)
            .deleteDisabled(true)
    }

    private func pickedRow(_ id: Ensemble.ID) -> some View {
        let index = ranking.firstIndex(of: id) ?? 0
        let name = contest.ensemble(id)?.name ?? id
        return HStack(spacing: 10) {
            PlaceRow(place: index + 1, name: name, numberColor: index == 0 ? .brass : .chalk)
            TextField("Score for \(name)",
                      text: Binding(get: { scoreTexts[id] ?? "" }, set: { scoreTexts[id] = $0 }),
                      prompt: Text("Score").foregroundStyle(Color.chalk.opacity(0.6)))
                .font(.poster(.title3))
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
                .keyboardType(.decimalPad)
                .focused($focusedScore, equals: id)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(width: 92)
                .background(Color.night.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
            Button {
                withAnimation(.snappy) { ranking.removeAll { $0 == id } }
            } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Color.chalk.opacity(0.8))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(name)")
        }
        .listRowBackground(TurfStripe(index: index))
        .listRowSeparator(.hidden)
        .accessibilityAction(named: "Move up") {
            if index > 0 { ranking.swapAt(index, index - 1) }
        }
        .accessibilityAction(named: "Move down") {
            if index < ranking.count - 1 { ranking.swapAt(index, index + 1) }
        }
    }
}
