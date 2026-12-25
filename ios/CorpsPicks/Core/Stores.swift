import Foundation
import Observation

@MainActor @Observable
final class EventStore {
    private(set) var events: [Event] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let service: any EventService

    init(service: any EventService) { self.service = service }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            events = try await service.events().sorted { $0.startsAt < $1.startsAt }
            errorMessage = nil
        } catch is CancellationError {
            // The view went away or a newer refresh replaced this one.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Soonest first. An event stays here until every class has scores, or for a few
    /// days if some never arrive, since a WGI weekend can have scored and open classes at once.
    func upcoming(_ circuit: Circuit?, now: Date = .now) -> [Event] {
        let cutoff = now.addingTimeInterval(-4 * 86_400)
        return events.filter {
            !$0.isFullyScored && $0.startsAt > cutoff && (circuit == nil || $0.circuit == circuit)
        }
    }

    /// The latest copy of an event, so open screens update when scores arrive.
    func event(_ id: Event.ID) -> Event? { events.first { $0.id == id } }

    func contest(_ id: Contest.ID) -> Contest? {
        events.lazy.flatMap(\.contests).first { $0.id == id }
    }

    /// Most recent first.
    func scored(_ circuit: Circuit?) -> [Event] {
        events.reversed().filter { $0.hasScores && (circuit == nil || $0.circuit == circuit) }
    }
}

/// Picks are saved on this device first, so making them never waits on the network.
/// Once the player signs in, they're copied to the server, which enforces the lock time.
@MainActor @Observable
final class PickStore {
    private(set) var picks: [Contest.ID: Pick] = [:]
    private(set) var errorMessage: String?

    /// Changed here and not yet accepted by the server. Everything starts this way.
    private(set) var unsynced: Set<Contest.ID> = []
    /// Made before signing in and too late to send. Kept for the player, but not counted in leagues.
    private(set) var localOnly: Set<Contest.ID> = []

    private let fileURL: URL
    private var service: (any PlayerService)?
    private var syncTask: Task<Void, Never>?

    private struct Saved: Codable {
        var picks: [Pick]
        var unsynced: Set<Contest.ID>
        var localOnly: Set<Contest.ID>
    }

    /// `seed` is used only when nothing has been saved yet.
    init(fileURL: URL = PickStore.fileURL(named: "picks"), seed: [Pick] = []) {
        self.fileURL = fileURL
        var saved = Saved(picks: seed, unsynced: Set(seed.map(\.contestID)), localOnly: [])
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let data = try Data(contentsOf: fileURL)
                if let current = try? JSONDecoder().decode(Saved.self, from: data) {
                    saved = current
                } else {
                    // Files from before accounts were a plain list.
                    let picks = try JSONDecoder().decode([Pick].self, from: data)
                    saved = Saved(picks: picks, unsynced: Set(picks.map(\.contestID)), localOnly: [])
                }
            } catch {
                saved = Saved(picks: [], unsynced: [], localOnly: [])
                errorMessage = "Your saved picks couldn't be read."
                // Keep the unreadable file so the next save doesn't destroy it.
                let backup = fileURL.appendingPathExtension("unreadable-\(UUID().uuidString)")
                try? FileManager.default.moveItem(at: fileURL, to: backup)
            }
        }
        picks = Dictionary(saved.picks.map { ($0.contestID, $0) }, uniquingKeysWith: { _, last in last })
        unsynced = saved.unsynced
        localOnly = saved.localOnly
    }

    nonisolated static func fileURL(named name: String) -> URL {
        URL.applicationSupportDirectory.appendingPathComponent("\(name).json")
    }

    /// Returns false, and changes nothing, once the contest has locked.
    @discardableResult
    func save(_ pick: Pick, for contest: Contest, now: Date = .now) -> Bool {
        guard pick.contestID == contest.id, contest.status(at: now) == .open else { return false }
        picks[contest.id] = pick.ranking.isEmpty ? nil : pick
        unsynced.insert(contest.id)
        write()
        scheduleSync()
        return true
    }

    // MARK: Server

    func connect(_ service: any PlayerService) { self.service = service }

    /// The server has the picks, so signing out leaves none behind for the next person.
    func disconnectAndClear() {
        syncTask?.cancel()
        service = nil
        picks = [:]
        unsynced = []
        localOnly = []
        write()
    }

    /// Waits for a pause, so typing a score doesn't send every digit.
    private func scheduleSync() {
        guard service != nil else { return }
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await sync()
        }
    }

    /// Sends what changed here, then takes everything else from the server.
    func sync() async {
        guard let service else { return }
        do {
            for id in unsynced {
                let sent = picks[id]
                let result = try await service.push(sent ?? Pick(contestID: id, ranking: []))
                // Edited again while sending: leave it for the next sync.
                guard self.service != nil, picks[id] == sent else { continue }
                unsynced.remove(id)
                if result == .refused && sent != nil { localOnly.insert(id) }
            }
            let remote = try await service.picks()
            guard self.service != nil else { return }
            var merged = picks.filter { unsynced.contains($0.key) || localOnly.contains($0.key) }
            for pick in remote where !unsynced.contains(pick.contestID) {
                // The server's version wins, including over an edit it refused.
                merged[pick.contestID] = pick
                localOnly.remove(pick.contestID)
            }
            picks = merged
            write()
        } catch {
            // Offline or signed out. Unsent picks stay marked and go next time.
            write()
        }
    }

    private func write() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let saved = Saved(picks: picks.values.sorted { $0.contestID < $1.contestID },
                              unsynced: unsynced, localOnly: localOnly)
            try JSONEncoder().encode(saved).write(to: fileURL, options: .atomic)
            errorMessage = nil
        } catch {
            errorMessage = "Your picks couldn't be saved."
        }
    }
}
