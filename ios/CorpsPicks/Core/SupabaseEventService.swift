import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Fill in both values from Supabase dashboard > Project Settings > API Keys.
/// The publishable key is meant to ship in apps. Never put the secret key here.
enum AppConfig {
    static let supabaseURL = "https://lxcuwkveoskqkvuknvsa.supabase.co"
    static let supabasePublishableKey = "sb_publishable_wXUWq_GC3_MfbnZjmsVC4A_-NfK00_i"

    /// Set to true to see every screen with made-up events. Release builds ignore it.
    static let useSampleData = false
}

/// Reads published events and scores.
struct SupabaseEventService: EventService {
    let baseURL: String
    let publishableKey: String

    enum ServiceError: LocalizedError {
        case notConfigured, badResponse

        var errorDescription: String? {
            switch self {
            case .notConfigured: "The app isn't connected to its server yet."
            case .badResponse: "Events couldn't be loaded. Try again in a moment."
            }
        }
    }

    func events() async throws -> [Event] {
        guard !publishableKey.isEmpty, var url = URLComponents(string: baseURL), url.host != nil else {
            throw ServiceError.notConfigured
        }
        let oneYearAgo = Date.now.addingTimeInterval(-365 * 86_400)
        url.path = "/rest/v1/events"
        url.queryItems = [
            URLQueryItem(name: "select", value: "id,circuit,name,city,time_zone,starts_at,time_confirmed,points_multiplier,contests(id,name,locks_at,position,entries(position,score,ensembles(id,name,hometown)))"),
            URLQueryItem(name: "published", value: "is.true"),
            URLQueryItem(name: "starts_at", value: "gte.\(ISO8601DateFormatter().string(from: oneYearAgo))"),
            URLQueryItem(name: "order", value: "starts_at")
        ]
        guard let requestURL = url.url else { throw ServiceError.notConfigured }

        var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ServiceError.badResponse }
        return try Self.decode(data)
    }

    static func decode(_ data: Data) throws -> [Event] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions.insert(.withFractionalSeconds)
            if let date = formatter.date(from: text) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Bad date: \(text)")
        }
        // An event this version can't read, such as a new circuit, is skipped
        // so it doesn't take the whole schedule down with it.
        return try decoder.decode([Lenient<ScheduledEvent>].self, from: data).compactMap { $0.value?.event }
    }
}

private struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

private struct ScheduledEvent: Decodable {
    let id: String
    let circuit: Circuit
    let name: String
    let city: String
    let timeZone: String
    let startsAt: Date
    let timeConfirmed: Bool
    let pointsMultiplier: Int
    let contests: [ScheduledContest]

    var event: Event {
        Event(id: id, circuit: circuit, name: name, city: city, timeZoneID: timeZone, startsAt: startsAt,
              timeConfirmed: timeConfirmed, pointsMultiplier: pointsMultiplier,
              contests: contests.sorted { $0.position < $1.position }.map(\.contest))
    }
}

private struct ScheduledContest: Decodable {
    let id: String
    let name: String
    let locksAt: Date
    let position: Int
    let entries: [ScheduledEntry]

    var contest: Contest {
        let entries = entries.sorted { $0.position < $1.position }
        return Contest(id: id, name: name, locksAt: locksAt, lineup: entries.map(\.ensembles),
                       scores: entries.compactMap { entry in
                           entry.score.map { Score(ensembleID: entry.ensembles.id, total: $0) }
                       })
    }
}

private struct ScheduledEntry: Decodable {
    let position: Int
    let score: Double?
    let ensembles: Ensemble
}
