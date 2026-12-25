import Foundation

/// Where events and scores come from. CorpsPicksApp decides which one to use.
protocol EventService: Sendable {
    func events() async throws -> [Event]
}

struct SampleEventService: EventService {
    func events() async throws -> [Event] { SampleData.events(now: .now) }
}
