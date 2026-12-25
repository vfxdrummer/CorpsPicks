import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Session: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userID: String
}

/// Keeps the player signed in between launches.
protocol SessionStorage: Sendable {
    func load() -> Session?
    func save(_ session: Session?)
}

struct ServerError: LocalizedError, Equatable {
    let status: Int
    let message: String

    var errorDescription: String? { message }
    var isLocked: Bool { status == 409 }

    static let signedOut = ServerError(status: 401, message: "Sign in again to continue.")
    static let unreachable = ServerError(status: 0, message: "Couldn't reach the server. Check your connection and try again.")
}

/// Signs players in and calls the database functions in supabase/migrations.
actor SupabaseClient {
    private let baseURL: String
    private let publishableKey: String
    private let storage: any SessionStorage
    private var session: Session?
    private var refreshTask: Task<Session, Error>?

    init(baseURL: String, publishableKey: String, storage: any SessionStorage) {
        self.baseURL = baseURL
        self.publishableKey = publishableKey
        self.storage = storage
        session = storage.load()
    }

    var isSignedIn: Bool { session != nil }

    // MARK: Signing in

    func signIn(appleToken: String, nonce: String) async throws {
        struct Body: Encodable { let provider = "apple"; let id_token: String; let nonce: String }
        store(try await token(grant: "id_token", body: Body(id_token: appleToken, nonce: nonce)))
    }

    func signOut() async {
        if let token = session?.accessToken {
            _ = try? await send("/auth/v1/logout?scope=local", body: Data("{}".utf8), token: token)
        }
        store(nil)
    }

    /// Clears the session without telling the server, for when the account no longer exists.
    func forgetSession() { store(nil) }

    private func store(_ newSession: Session?) {
        session = newSession
        storage.save(newSession)
    }

    private struct TokenResponse: Decodable {
        struct User: Decodable { let id: String }
        let access_token: String
        let refresh_token: String
        let expires_in: Double
        let user: User
    }

    private func token(grant: String, body: some Encodable) async throws -> Session {
        let data = try await send("/auth/v1/token?grant_type=\(grant)", body: JSONEncoder().encode(body), token: nil)
        let response = try JSONDecoder().decode(TokenResponse.self, from: data)
        return Session(accessToken: response.access_token, refreshToken: response.refresh_token,
                       expiresAt: Date.now.addingTimeInterval(response.expires_in), userID: response.user.id)
    }

    /// Refresh tokens work once, so simultaneous calls share a single refresh.
    private func validToken(forceRefresh: Bool = false) async throws -> String {
        guard let session else { throw ServerError.signedOut }
        if !forceRefresh && session.expiresAt > Date.now.addingTimeInterval(60) { return session.accessToken }
        if let refreshTask { return try await refreshTask.value.accessToken }

        struct Body: Encodable { let refresh_token: String }
        let task = Task { try await self.token(grant: "refresh_token", body: Body(refresh_token: session.refreshToken)) }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let fresh = try await task.value
            // Signing out during the refresh wins.
            guard self.session == session else { throw ServerError.signedOut }
            store(fresh)
            return fresh.accessToken
        } catch let error as ServerError where (400..<500).contains(error.status) && error.status != 429 {
            if self.session == session { store(nil) }
            throw ServerError.signedOut
        }
    }

    // MARK: Calling functions

    func call<Result: Decodable>(_ function: String, _ arguments: some Encodable = [String: String]()) async throws -> Result {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Result.self, from: try await post("/rest/v1/rpc/\(function)", arguments))
    }

    func run(_ function: String, _ arguments: some Encodable = [String: String]()) async throws {
        _ = try await post("/rest/v1/rpc/\(function)", arguments)
    }

    /// Calls a server function in supabase/functions.
    func callServer<Result: Decodable>(_ function: String, _ arguments: some Encodable) async throws -> Result {
        try JSONDecoder().decode(Result.self, from: try await post("/functions/v1/\(function)", arguments))
    }

    private func post(_ path: String, _ arguments: some Encodable) async throws -> Data {
        let body = try JSONEncoder().encode(arguments)
        do {
            return try await send(path, body: body, token: try await validToken())
        } catch let error as ServerError where error.status == 401 && error != .signedOut {
            return try await send(path, body: body, token: try await validToken(forceRefresh: true))
        }
    }

    private func send(_ path: String, body: Data, token: String?) async throws -> Data {
        guard let url = URL(string: baseURL + path) else { throw ServerError.unreachable }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(publishableKey, forHTTPHeaderField: "apikey")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw ServerError.unreachable
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Failure: Decodable { let message: String?; let msg: String?; let code: String? }
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            // P0001 and PT… messages are written for players. Others are internal.
            let isForPlayers = failure?.code.map { $0 == "P0001" || $0 == "42501" || $0.hasPrefix("PT") } ?? false
            let text = isForPlayers ? failure?.message : nil
            throw ServerError(status: status, message: text ?? "Something went wrong. Try again in a moment.")
        }
        return data
    }
}
