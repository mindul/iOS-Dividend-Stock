import Foundation

public enum TradeSide: String, Codable, Sendable { case buy, sell }

public struct TradeEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let code: String
    public let side: TradeSide
    public let date: DayDate
    public let quantity: Int
    public let price: Decimal
    public let memo: String?

    public init(id: UUID = UUID(), code: String, side: TradeSide, date: DayDate, quantity: Int, price: Decimal, memo: String? = nil) {
        self.id = id
        self.code = code
        self.side = side
        self.date = date
        self.quantity = quantity
        self.price = price
        self.memo = memo
    }
}

public struct Position: Equatable, Sendable {
    public let quantity: Int
    public let averagePrice: Decimal

    public init(quantity: Int, averagePrice: Decimal) {
        self.quantity = quantity
        self.averagePrice = averagePrice
    }
}

public enum PositionError: Error, Equatable {
    case oversold(on: DayDate), invalidQuantity, invalidPrice
}

public enum PositionCalculator {
    /// 한 종목의 거래를 날짜순으로 적용한다. 같은 날은 매수를 먼저 적용한다.
    public static func position(_ trades: [TradeEntry], asOf: DayDate? = nil) throws -> Position {
        let ordered = trades
            .filter { trade in asOf.map { trade.date <= $0 } ?? true }
            .sorted { ($0.date, $0.side == .buy ? 0 : 1) < ($1.date, $1.side == .buy ? 0 : 1) }
        var quantity = 0
        var average: Decimal = 0
        for trade in ordered {
            guard trade.quantity > 0 else { throw PositionError.invalidQuantity }
            guard trade.price >= 0 else { throw PositionError.invalidPrice }
            switch trade.side {
            case .buy:
                let cost = average * Decimal(quantity) + trade.price * Decimal(trade.quantity)
                quantity += trade.quantity
                average = cost / Decimal(quantity)
            case .sell:
                guard trade.quantity <= quantity else { throw PositionError.oversold(on: trade.date) }
                quantity -= trade.quantity
                if quantity == 0 { average = 0 }
            }
        }
        return Position(quantity: quantity, averagePrice: average)
    }
}
