import Foundation
import Testing
@testable import DividendCore

@Suite struct DayDateTests {
    @Test func parsesBothKISFormats() {
        #expect(DayDate(parsing: "20260821") == DayDate(year: 2026, month: 8, day: 21))
        #expect(DayDate(parsing: "2026/09/07") == DayDate(year: 2026, month: 9, day: 7))
        #expect(DayDate(parsing: "2026-09-07") == DayDate(year: 2026, month: 9, day: 7))
        #expect(DayDate(parsing: "") == nil)
        #expect(DayDate(parsing: "20260231") == nil)
        #expect(DayDate(parsing: "00000000") == nil)
    }
    @Test func leapDayMovesToFeb28() {
        #expect(DayDate(year: 2028, month: 2, day: 29)!.addingYears(1) == DayDate(year: 2029, month: 2, day: 28))
    }
    @Test func todayUsesKoreanTime() { // 2026-12-26 15:30 UTC = 12-27 00:30 KST
        #expect(DayDate.today(now: Date(timeIntervalSince1970: 1_798_299_000)).day == 27)
    }
    @Test func arithmeticCrossesYearEnd() {
        let d = DayDate(parsing: "20261231")!
        #expect(d.adding(days: 1) == DayDate(parsing: "20270101"))
        #expect(d.days(to: DayDate(parsing: "20270110")!) == 10)
        #expect(d.compact == "20261231")
    }
    @Test func dateIsKoreanHour() { // 2027-02-24 09:00 KST = 00:00 UTC
        #expect(DayDate(parsing: "20270224")!.date(hour: 9).timeIntervalSince1970.truncatingRemainder(dividingBy: 86400) == 0)
    }
    @Test func codableRoundTrip() throws {
        let d = DayDate(parsing: "20260821")!
        #expect(try JSONDecoder().decode(DayDate.self, from: JSONEncoder().encode(d)) == d)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(DayDate.self, from: Data("\"2026-02-31\"".utf8)) }
    }
}
