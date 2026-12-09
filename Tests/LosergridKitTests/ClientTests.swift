import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import LosergridKit

private final class Stub: URLProtocol, @unchecked Sendable {
    static let lock = NSLock()
    nonisolated(unsafe) static var responses: [(Int, String)] = []
    nonisolated(unsafe) static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let reply = Self.responses.isEmpty ? (500, "{}") : Self.responses.removeFirst()
        Self.lock.unlock()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: reply.0, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
    static func setup(_ replies: [(Int, String)]) -> URLSession {
        lock.lock(); responses = replies; requests = []; lock.unlock()
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        return URLSession(configuration: config)
    }
    static func captured() -> [URLRequest] { lock.lock(); defer { lock.unlock() }; return requests }
}
@Suite(.serialized) struct ClientTests {
    func client(_ replies: [(Int, String)]) throws -> LGClient {
        try LGClient(baseURL: URL(string: "https://example.test/api")!, organization: "acme", application: "demo", session: Stub.setup(replies))
    }
    @Test func pagingPreservesOpaqueCursorAndQuery() async throws {
        let c = try client([(200, "{\"entities\":[{\"name\":\"one\"}],\"cursor\":\"a+/=&\"}"), (200, "{\"entities\":[]}")])
        var count = 0
        for try await page in c.pages(["items"], query: LGQuery(ql: "name = 'a&b'"), as: LGEntity.self) { count += page.entities.count }
        #expect(count == 1)
        let r = Stub.captured()
        #expect(r.count == 2)
        let parts = URLComponents(url: r[1].url!, resolvingAgainstBaseURL: false)!
        #expect(parts.path == "/api/acme/demo/items")
        #expect(parts.queryItems?.first { $0.name == "cursor" }?.value == "a+/=&")
        #expect(parts.queryItems?.first { $0.name == "ql" }?.value == "name = 'a&b'")
    }
    @Test func refreshAndLogoutUseRotatedCredentials() async throws {
        let c = try client([(200, "{\"access_token\":\"old\",\"refresh_token\":\"r1\",\"expires_in\":0}"), (200, "{\"access_token\":\"new\",\"refresh_token\":\"r2\",\"expires_in\":3600}"), (200, "{\"entities\":[]}"), (200, "{}"), (200, "{}"), (200, "{\"entities\":[]}")])
        try await c.login(username: "u", password: "p")
        let _: [LGEntity] = try await c.query("items")
        try await c.logout()
        let _: [LGEntity] = try await c.query("items")
        let requests = Stub.captured()
        #expect(requests[2].value(forHTTPHeaderField: "Authorization") == "Bearer new")
        #expect(requests[5].value(forHTTPHeaderField: "Authorization") == nil)
        #expect(requests[3].url?.path.hasSuffix("/token/revoke") == true)
    }
    @Test func httpErrorPreservesServerCode() async throws {
        let c = try client([(403, "{\"error\":\"forbidden\",\"error_description\":\"Denied\"}")])
        do { let _: [LGEntity] = try await c.query("items"); Issue.record("Expected failure") }
        catch LGError.http(let status, let code, let message) {
            #expect(status == 403); #expect(code == "forbidden"); #expect(message == "Denied")
        }
    }
    @Test func rejectsPathTraversal() async throws {
        let c = try client([])
        await #expect(throws: LGError.self) { let _: [LGEntity] = try await c.query("../users") }
        #expect(Stub.captured().isEmpty)
    }
    @Test func detectsCursorLoop() async throws {
        let c = try client(Array(repeating: (200, "{\"entities\":[],\"cursor\":\"same\"}"), count: 2))
        await #expect(throws: LGError.self) {
            for try await _ in c.pages(["items"], as: LGEntity.self) {}
        }
    }
    @Test func concurrentRefreshSharesRotation() async throws {
        let c = try client([(200, "{\"access_token\":\"old\",\"refresh_token\":\"r1\",\"expires_in\":3600}"), (200, "{\"access_token\":\"new\",\"refresh_token\":\"r2\",\"expires_in\":3600}")])
        try await c.login(username: "u", password: "p")
        async let first = c.refresh()
        async let second = c.refresh()
        let tokens = try await [first, second]
        #expect(tokens.allSatisfy { $0.accessToken == "new" })
        #expect(Stub.captured().count == 2)
    }
    @Test func geoValidation() throws {
        #expect(try LGQuery.within(meters: 50, latitude: 35, longitude: -78).ql == "select * where location within 50.0 of 35.0, -78.0")
        #expect(throws: LGError.self) { try LGQuery.within(meters: .nan, latitude: 0, longitude: 0) }
    }
}
