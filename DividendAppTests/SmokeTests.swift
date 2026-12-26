import DividendCore
import Testing

@Test func bundledCalendarLoadsInsideApp() throws {
    #expect(try !TradingCalendar.bundled().isApproximate(DayDate(parsing: "20270105")!))
}
