import Testing
@testable import DividendCore

@Suite struct TradingCalendarTests {
    @Test func yearEndRecordDate() throws {
        let c = try TradingCalendar.bundled(), r = DayDate(parsing: "20261231")!
        #expect(c.lastBuyDate(recordDate: r) == DayDate(parsing: "20261228"))
        #expect(c.exDate(recordDate: r) == DayDate(parsing: "20261229"))
    }
    @Test func ordinaryRecordDate() throws {
        #expect(try TradingCalendar.bundled().lastBuyDate(recordDate: DayDate(parsing: "20260821")!) == DayDate(parsing: "20260819"))
    }
    @Test func weekendsAndHolidaysAreClosed() throws {
        let c = try TradingCalendar.bundled()
        #expect(!c.isTradingDay(DayDate(parsing: "20261226")!))
        #expect(!c.isTradingDay(DayDate(parsing: "20260717")!))
        #expect(c.isTradingDay(DayDate(parsing: "20261228")!))
    }
    @Test func uncoveredYearIsApproximate() throws {
        let c = try TradingCalendar.bundled()
        #expect(c.isApproximate(DayDate(parsing: "20350105")!))
        #expect(!c.isApproximate(DayDate(parsing: "20260821")!))
    }
}
