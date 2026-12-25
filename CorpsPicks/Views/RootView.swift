import AuthenticationServices
import SwiftUI

struct RootView: View {
    @Environment(EventStore.self) private var eventStore
    @Environment(PlayerStore.self) private var player
    @Environment(\.scenePhase) private var scenePhase
    /// Shared by the Events and Scores tabs. An empty string means all circuits.
    @AppStorage("circuitFilter") private var circuitFilter = ""

    var body: some View {
        TabView {
            EventListView(mode: .upcoming, circuitFilter: $circuitFilter)
                .tabItem { Label("Events", systemImage: "flag.fill") }
            EventListView(mode: .scored, circuitFilter: $circuitFilter)
                .tabItem { Label("Scores", systemImage: "list.number") }
            MyPicksView()
                .tabItem { Label("My Picks", systemImage: "checkmark.seal.fill") }
            LeaguesView()
                .tabItem { Label("Leagues", systemImage: "trophy.fill") }
        }
        .tint(.leaf)
        .preferredColorScheme(.dark)
        // Removing the app in the Apple Account settings signs the player out here too.
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            Task { await player.signOut() }
        }
        // Loads at launch and again whenever the app comes back to the front.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            async let events: Void = eventStore.load()
            async let leagues: Void = player.refresh()
            _ = await (events, leagues)
        }
    }
}
