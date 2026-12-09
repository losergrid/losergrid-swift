import Foundation

public enum LGJSON: Codable, Sendable, Equatable {
    case null, bool(Bool), number(Double), string(String), array([LGJSON]), object([String: LGJSON])
    public init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([LGJSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: LGJSON].self)) }
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}
public typealias LGEntity = [String: LGJSON]
public struct LGPage<T: Decodable & Sendable>: Decodable, Sendable {
    public let entities: [T]
    public let cursor: String?
}
public struct LGToken: Codable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let expiresIn: Double
    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token", refreshToken = "refresh_token", expiresIn = "expires_in"
    }
}
public enum LGError: Error, Sendable {
    case invalidConfiguration, invalidPath, invalidResponse
    case http(status: Int, code: String?, message: String?)
    case missingRefreshToken, sessionChanged, cursorLoop
}
