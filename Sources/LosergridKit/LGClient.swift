import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An app-scoped client. Never embed app client secrets in a distributed application.
public actor LGClient {
    private let root: URL
    private let session: URLSession
    private var token: LGToken?
    private var expiresAt = Date.distantPast
    private var generation = 0
    private var refreshing: Task<LGToken, Error>?
    private var refreshID = UUID()

    public init(baseURL: URL, organization: String, application: String, session: URLSession = .shared) throws {
        guard ["http", "https"].contains(baseURL.scheme?.lowercased() ?? ""), baseURL.host != nil,
              baseURL.query == nil, baseURL.fragment == nil, baseURL.user == nil, baseURL.password == nil else {
            throw LGError.invalidConfiguration
        }
        self.root = try Self.url(baseURL, [organization, application])
        self.session = session
    }
    private static func url(_ base: URL, _ path: [String]) throws -> URL {
        var result = base
        for segment in path {
            guard !segment.isEmpty, segment != ".", segment != "..",
                  !segment.contains("/"), !segment.contains("\\") else { throw LGError.invalidPath }
            result.appendPathComponent(segment)
        }
        return result
    }
    private func raw(_ method: String, _ path: [String], query: [URLQueryItem] = [], body: Data? = nil,
                     contentType: String = "application/json", accept: String = "application/json", bearer: String? = nil) async throws -> Data {
        let url = try Self.url(root, path)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(accept, forHTTPHeaderField: "Accept")
        if body != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw LGError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else {
            struct Failure: Decodable { let error: String?; let error_description: String? }
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            throw LGError.http(status: response.statusCode, code: failure?.error, message: failure?.error_description)
        }
        return data
    }
    private func grant(_ body: [String: String]) async throws -> LGToken {
        try JSONDecoder().decode(LGToken.self, from: await raw("POST", ["token"], body: JSONEncoder().encode(body)))
    }
    private func install(_ value: LGToken) { token = value; expiresAt = Date().addingTimeInterval(value.expiresIn) }
    @discardableResult public func login(username: String, password: String) async throws -> LGToken {
        generation += 1
        let version = generation
        refreshing?.cancel(); refreshing = nil; token = nil
        let value = try await grant(["grant_type": "password", "username": username, "password": password])
        guard version == generation else { throw LGError.sessionChanged }
        install(value)
        return value
    }
    /// Refreshes once for concurrent callers; refresh tokens are single-use on the server.
    @discardableResult public func refresh() async throws -> LGToken {
        let version = generation
        let task: Task<LGToken, Error>
        if let existing = refreshing { task = existing }
        else {
            guard let refresh = token?.refreshToken else { throw LGError.missingRefreshToken }
            task = Task { try await self.grant(["grant_type": "refresh_token", "refresh_token": refresh]) }
            refreshID = UUID()
            refreshing = task
        }
        let operation = refreshID
        do {
            let value = try await task.value
            guard version == generation else { throw LGError.sessionChanged }
            if refreshID == operation { install(value); refreshing = nil }
            return value
        } catch {
            if version == generation && refreshID == operation { refreshing = nil }
            throw error
        }
    }
    public func logout() async throws {
        generation += 1
        let old = token
        let pending = refreshing
        refreshing = nil; token = nil; expiresAt = .distantPast
        // Await any rotation so its newly issued tokens are revoked too.
        var tokens = [old?.accessToken, old?.refreshToken].compactMap { $0 }
        if let pending, let rotated = try? await pending.value {
            tokens += [rotated.accessToken, rotated.refreshToken].compactMap { $0 }
        }
        var failure: (any Error)?
        for value in tokens {
            do { _ = try await raw("POST", ["token", "revoke"], body: JSONEncoder().encode(["token": value])) }
            catch { failure = error }
        }
        if let failure { throw failure }
    }
    /// Restored tokens are refreshed before their first use because their original issue time is unknown.
    public func restore(_ value: LGToken) {
        generation += 1
        refreshing?.cancel(); refreshing = nil
        token = value; expiresAt = .distantPast
    }
    public func currentToken() -> LGToken? { token }
    public func feed<T: Decodable & Sendable>(ownerCollection: String = "users", owner: String = "me", query: LGQuery = .init(), as: T.Type = T.self) async throws -> LGPage<T> {
        try await page([ownerCollection, owner, "feed"], query: query, as: T.self)
    }
    private func bearer() async throws -> String? {
        if token != nil && Date() >= expiresAt.addingTimeInterval(-30), token?.refreshToken != nil { _ = try await refresh() }
        return token?.accessToken
    }
    public func page<T: Decodable & Sendable>(_ path: [String], query: LGQuery = .init(), cursor: String? = nil, as: T.Type = T.self) async throws -> LGPage<T> {
        var items = query.items
        if let cursor { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        let auth = try await bearer()
        return try JSONDecoder().decode(LGPage<T>.self, from: await raw("GET", path, query: items, bearer: auth))
    }
    public func query<T: Decodable & Sendable>(_ collection: String, query: LGQuery = .init(), as: T.Type = T.self) async throws -> [T] {
        try await page([collection], query: query, as: T.self).entities
    }
    public func save<T: Encodable & Sendable, R: Decodable & Sendable>(_ path: [String], value: T, update: Bool = false, as: R.Type = R.self) async throws -> LGPage<R> {
        let auth = try await bearer()
        return try JSONDecoder().decode(LGPage<R>.self, from: await raw(update ? "PUT" : "POST", path, body: JSONEncoder().encode(value), bearer: auth))
    }
    public func delete(_ path: [String]) async throws {
        let auth = try await bearer()
        _ = try await raw("DELETE", path, bearer: auth)
    }
    public func connect(from: [String], relationship: String, to: [String], remove: Bool = false) async throws {
        let auth = try await bearer()
        _ = try await raw(remove ? "DELETE" : "POST", from + [relationship] + to, bearer: auth)
    }
    /// Losergrid supports direct binary PUT, avoiding multipart filename/header injection.
    public func upload(_ data: Data, to path: [String], contentType: String) async throws {
        let auth = try await bearer()
        _ = try await raw("PUT", path, body: data, contentType: contentType, bearer: auth)
    }
    public func download(_ path: [String]) async throws -> Data {
        let auth = try await bearer()
        return try await raw("GET", path, query: [.init(name: "download", value: "true")], accept: "application/octet-stream", bearer: auth)
    }
    public nonisolated func pages<T: Decodable & Sendable>(_ path: [String], query: LGQuery = .init(), as: T.Type = T.self) -> LGPages<T> {
        LGPages(client: self, path: path, query: query)
    }
}

public struct LGPages<T: Decodable & Sendable>: AsyncSequence, Sendable {
    public typealias Element = LGPage<T>
    let client: LGClient
    let path: [String]
    let query: LGQuery
    public func makeAsyncIterator() -> AsyncIterator { AsyncIterator(client: client, path: path, query: query) }
    public struct AsyncIterator: AsyncIteratorProtocol {
        let client: LGClient
        let path: [String]
        let query: LGQuery
        var cursor: String?
        var finished = false
        var seen: Set<String> = []
        public mutating func next() async throws -> LGPage<T>? {
            try Task.checkCancellation()
            guard !finished else { return nil }
            let page = try await client.page(path, query: query, cursor: cursor, as: T.self)
            if let next = page.cursor, !next.isEmpty {
                guard seen.insert(next).inserted else { throw LGError.cursorLoop }
                cursor = next
            } else { finished = true }
            return page
        }
    }
}
