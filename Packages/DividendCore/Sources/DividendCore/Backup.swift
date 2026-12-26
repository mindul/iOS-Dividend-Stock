import Foundation

public struct WatchEntry: Hashable, Codable, Sendable {
    public let code: String
    public var memo: String
    public var targetPrice: Decimal?
    public let createdAt: Date

    public init(code: String, memo: String = "", targetPrice: Decimal? = nil, createdAt: Date = Date()) {
        self.code = code
        self.memo = memo
        self.targetPrice = targetPrice
        self.createdAt = createdAt
    }
}
