import Foundation
import Testing
@testable import DividendCore

func trade(_ side: TradeSide, _ date: String, _ quantity: Int, _ price: Decimal, code: String = "033780") -> TradeEntry {
    TradeEntry(id: UUID(), code: code, side: side, date: DayDate(parsing: date)!, quantity: quantity, price: price, memo: nil)
}
func buy(_ date: String, _ quantity: Int, _ price: Decimal) -> TradeEntry { trade(.buy, date, quantity, price) }
func sell(_ date: String, _ quantity: Int, _ price: Decimal) -> TradeEntry { trade(.sell, date, quantity, price) }

@Suite struct PositionTests {
    @Test func movingAverageSurvivesSell() throws {
        let p = try PositionCalculator.position([buy("20260105", 10, 1000), buy("20260106", 10, 2000), sell("20260107", 5, 3000)], asOf: nil)
        #expect(p == Position(quantity: 15, averagePrice: 1500))
    }
    @Test func quantityAsOfDate() throws {
        let t = [buy("20260105", 10, 1000), buy("20260301", 5, 1000)]
        #expect(try PositionCalculator.position(t, asOf: DayDate(parsing: "20260225")).quantity == 10)
        #expect(try PositionCalculator.position(t, asOf: DayDate(parsing: "20260301")).quantity == 15)
    }
    @Test func sameDayBuyIsAppliedBeforeSell() throws {
        #expect(try PositionCalculator.position([sell("20260105", 5, 1000), buy("20260105", 5, 1000)], asOf: nil).quantity == 0)
    }
    @Test func removingBuyThatCoversSellIsRejected() {
        #expect(throws: PositionError.oversold(on: DayDate(parsing: "20260107")!)) {
            try PositionCalculator.position([sell("20260107", 5, 1000)], asOf: nil)
        }
    }
    @Test func rebuyAfterFullSellResetsAverage() throws {
        let t = [buy("20260105", 1, 1000), sell("20260106", 1, 1100), buy("20260107", 1, 3000)]
        #expect(try PositionCalculator.position(t, asOf: nil).averagePrice == 3000)
    }
    @Test func nonPositiveQuantityIsRejected() {
        #expect(throws: PositionError.invalidQuantity) { try PositionCalculator.position([buy("20260105", 0, 1000)], asOf: nil) }
    }
    @Test func negativePriceIsRejected() {
        #expect(throws: PositionError.invalidPrice) { try PositionCalculator.position([buy("20260105", 1, -1)], asOf: nil) }
    }
}
