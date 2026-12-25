import Foundation
import Observation

/// The signed-in player and their leagues.
@MainActor @Observable
final class PlayerStore {
    enum Account: Equatable { case unknown, signedOut, needsName, ready(name: String) }

    private(set) var account = Account.unknown
    private(set) var leagues: [League] = []
    private(set) var isLoading = false
    var errorMessage: String?
    /// Apple shares a name only the first time, so it's offered as a starting point.
    private(set) var suggestedName = ""

    let service: any PlayerService
    private let pickStore: PickStore

    init(service: any PlayerService, pickStore: PickStore) {
        self.service = service
        self.pickStore = pickStore
    }

    /// Safe to call often: at launch, when the app comes forward, and on pull to refresh.
    func refresh() async {
        guard await service.isSignedIn() else {
            account = .signedOut
            leagues = []
            return
        }
        isLoading = true
        defer { isLoading = false }
        pickStore.connect(service)
        await pickStore.sync()
        do {
            if let name = try await service.displayName() { account = .ready(name: name) } else { account = .needsName }
            leagues = try await service.leagues()
            errorMessage = nil
        } catch {
            await handle(error)
        }
    }

    func signIn(appleToken: String, nonce: String, givenName: String?) async {
        suggestedName = givenName ?? ""
        await attempt {
            try await self.service.signIn(appleToken: appleToken, nonce: nonce)
            await self.refresh()
        }
    }

    func signOut() async {
        await pickStore.sync()
        await service.signOut()
        pickStore.disconnectAndClear()
        await refresh()
    }

    func deleteAccount(appleCode: String?) async {
        await attempt {
            let isDisconnected = try await self.service.deleteAccount(appleCode: appleCode)
            self.pickStore.disconnectAndClear()
            await self.refresh()
            if !isDisconnected {
                self.errorMessage = "Your account is deleted. To finish on Apple's side, open Settings, tap your name, then Sign in with Apple, and remove Corps Picks."
            }
        }
    }

    @discardableResult
    func setName(_ name: String) async -> Bool {
        await attempt { self.account = .ready(name: try await self.service.setDisplayName(name)) }
    }

    func createLeague(name: String, circuit: Circuit) async -> Bool {
        await attempt {
            _ = try await self.service.createLeague(name: name, circuit: circuit)
            self.leagues = try await self.service.leagues()
        }
    }

    func joinLeague(code: String) async -> Bool {
        await attempt {
            _ = try await self.service.joinLeague(code: code)
            self.leagues = try await self.service.leagues()
        }
    }

    func leave(_ league: League) async -> Bool {
        await attempt {
            try await self.service.leaveLeague(league.id)
            self.leagues = try await self.service.leagues()
        }
    }

    func remove(_ row: SeasonRow, from league: League) async -> Bool {
        await attempt {
            try await self.service.removeMember(row.userId, from: league.id)
            self.leagues = try await self.service.leagues()
        }
    }

    /// Reports the league's own name when there's no player.
    func report(_ row: SeasonRow?, in league: League) async -> Bool {
        await attempt { try await self.service.reportName(of: row?.userId, in: league.id) }
    }

    func block(_ row: SeasonRow, in league: League) async -> Bool {
        await attempt { try await self.service.block(row.userId, in: league.id) }
    }

    func unblock(_ player: BlockedPlayer) async -> Bool {
        await attempt { try await self.service.unblock(player.userId) }
    }

    @discardableResult
    private func attempt(_ work: () async throws -> Void) async -> Bool {
        errorMessage = nil
        do {
            try await work()
            return true
        } catch {
            await handle(error)
            return false
        }
    }

    private func handle(_ error: Error) async {
        if error is CancellationError { return }
        errorMessage = error.localizedDescription
        if await !service.isSignedIn() {
            account = .signedOut
            leagues = []
        }
    }
}
