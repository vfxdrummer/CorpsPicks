import SwiftUI
import UIKit

@main
struct CorpsPicksApp: App {
    @State private var eventStore: EventStore
    @State private var pickStore: PickStore
    @State private var playerStore: PlayerStore
    @State private var showsSplash = true

    init() {
        // Large titles match the poster lettering used elsewhere.
        let base = UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        UINavigationBar.appearance().largeTitleTextAttributes = [
            .font: UIFont.systemFont(ofSize: base * 1.15, weight: .black, width: .compressed)
        ]

        #if DEBUG
        let useSampleData = AppConfig.useSampleData
        #else
        let useSampleData = false
        #endif

        let events: any EventService
        let players: any PlayerService
        let picks: PickStore
        if useSampleData {
            events = SampleEventService()
            players = SamplePlayerService()
            // A separate file, so sample picks never mix with real ones.
            picks = PickStore(fileURL: PickStore.fileURL(named: "sample-picks"), seed: SampleData.picks)
        } else {
            events = SupabaseEventService(baseURL: AppConfig.supabaseURL, publishableKey: AppConfig.supabasePublishableKey)
            players = SupabasePlayerService(client: SupabaseClient(baseURL: AppConfig.supabaseURL,
                                                                   publishableKey: AppConfig.supabasePublishableKey,
                                                                   storage: KeychainSessionStorage()))
            picks = PickStore()
        }
        _eventStore = State(initialValue: EventStore(service: events))
        _pickStore = State(initialValue: picks)
        _playerStore = State(initialValue: PlayerStore(service: players, pickStore: picks))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(eventStore)
                .environment(pickStore)
                .environment(playerStore)
                .accessibilityHidden(showsSplash)
                .overlay {
                    // The app loads underneath while this plays. Shown once per launch; a tap skips it.
                    if showsSplash {
                        SplashView { withAnimation(.easeOut(duration: 0.2)) { showsSplash = false } }
                    }
                }
        }
    }
}
