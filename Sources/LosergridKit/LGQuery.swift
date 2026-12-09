import Foundation

public struct LGQuery: Sendable {
    public var ql: String?
    public var limit: Int
    public init(ql: String? = nil, limit: Int = 10) { self.ql = ql; self.limit = limit }
    var items: [URLQueryItem] {
        var result = [URLQueryItem(name: "limit", value: String(max(1, min(limit, 1000))))]
        if let ql { result.append(.init(name: "ql", value: ql)) }
        return result
    }
    /// Distances use meters. Coordinates must be finite and in geographic range.
    public static func within(meters: Double, latitude: Double, longitude: Double, limit: Int = 10) throws -> LGQuery {
        guard meters.isFinite, meters >= 0, latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude) else { throw LGError.invalidConfiguration }
        return LGQuery(ql: "select * where location within \(meters) of \(latitude), \(longitude)", limit: limit)
    }
}
