import SwiftUI

/// Point values come from Scoring, so this page can't drift from the real rules.
struct RulesView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Image("logo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 150)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                    Text("Predict the order of finish before the show. The closer you get, the more you score.")
                        .font(.title3)

                    points(Scoring.exactPoints, "Exact place", "You picked them 3rd and they finished 3rd.", .leaf)
                    points(Scoring.offByOnePoints, "One place off", "You picked them 3rd and they finished 2nd or 4th.", .chalk)
                    points(Scoring.winnerBonus, "Winner bonus", "Added when your first-place pick wins.", .flare)

                    SectionTitle("Score predictions").padding(.top, 10)
                    rule("Give any of your picks a score to earn extra points for how close you get.")
                    ForEach(Scoring.scoreTiers, id: \.points) { tier in
                        points(tier.points, "Within \(tier.within.formatted())",
                               "They scored 88.450 and you said \((88.45 + tier.within).formatted(.number.precision(.fractionLength(3)))).",
                               .brass)
                    }

                    SectionTitle("Medals").padding(.top, 10)
                    ForEach(Medal.allCases, id: \.self) { medal in
                        HStack(spacing: 14) {
                            MedalImage(medal: medal, size: 64)
                            Text("\(medal.threshold.formatted(.percent)) or more of a contest's points")
                        }
                    }

                    SectionTitle("Leagues").padding(.top, 10)
                    rule("Start a private league and share its code, or join one with a code you're given. You need to sign in with Apple to play in a league, but not to make picks.")
                    rule("Each league runs all season for one circuit. Every competition also has its own winner, adding up points from all of its classes.")
                    rule("Championship events count double in season standings and competition results. Look for the Double points tag.")
                    rule("Nobody can see your picks until the contest locks. After that, the whole league can.")

                    SectionTitle("Making picks").padding(.top, 10)
                    rule("Each class at a show is its own contest. Pick your top \(Contest.maximumPicks), or everyone if fewer are competing.")
                    rule("Your picks save as you make them. Any spots you leave open earn nothing.")
                    rule("You can change picks until they lock. The lock time is shown under your picks.")

                    SectionTitle("Ties and changes").padding(.top, 10)
                    rule("If groups tie, either position counts as exact. Two groups tied for 2nd cover both 2nd and 3rd.")
                    rule("When players tie on points, whoever's first-place score is closest to the winning score is ahead.")
                    rule("A group that doesn't get a score earns nothing, wherever you placed it.")
                    rule("If official scores are corrected, your points update to match.")

                    HelpLinks().foregroundStyle(Color.haze).padding(.top, 14)
                    Text("Artwork by Mike Krejci").font(.footnote).foregroundStyle(Color.haze)
                    Text("Corps Picks is an independent app. It isn't affiliated with or endorsed by DCI or WGI.")
                        .font(.footnote)
                        .foregroundStyle(Color.haze)
                }
                .padding(16)
            }
            .nightBackground()
            .navigationTitle("How to Play")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func points(_ value: Int, _ title: String, _ example: String, _ color: Color) -> some View {
        HStack(spacing: 14) {
            Text("+\(value)")
                .font(.poster(.largeTitle))
                .foregroundStyle(Color.night)
                .padding(.trailing, 10)
                .frame(minWidth: 84, maxHeight: .infinity)
                .background(Silk().fill(color))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.poster(.title3))
                Text(example).font(.subheadline).foregroundStyle(Color.haze)
            }
            .padding(.vertical, 12)
            Spacer(minLength: 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(Color.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private func rule(_ text: String) -> some View {
        Text(text).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A toolbar button that opens the rules.
struct RulesButton: View {
    @State private var isShowing = false

    var body: some View {
        Button("How to Play", systemImage: "questionmark.circle") { isShowing = true }
            .sheet(isPresented: $isShowing) { RulesView() }
    }
}
