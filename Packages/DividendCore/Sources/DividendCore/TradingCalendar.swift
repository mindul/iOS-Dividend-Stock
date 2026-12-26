import Foundation

public struct TradingCalendar: Sendable {
    private let holidays: Set<DayDate>
    private let coveredYears: Set<Int>

    public init(holidays: Set<DayDate>, coveredYears: Set<Int>) {
        self.holidays = holidays
        self.coveredYears = coveredYears
    }

    public static func bundled() throws -> TradingCalendar {
        struct File: Decodable { let coveredYears: Set<Int>; let holidays: Set<DayDate> }
        guard let url = Bundle.module.url(forResource: "krx-holidays", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        return TradingCalendar(holidays: file.holidays, coveredYears: file.coveredYears)
    }

    public func isTradingDay(_ day: DayDate) -> Bool {
        !DayDate.calendar.isDateInWeekend(day.date(hour: 12)) && !holidays.contains(day)
    }

    /// 휴장일 목록이 없는 연도라 주말만 제외하고 계산했는지 여부.
    public func isApproximate(_ day: DayDate) -> Bool { !coveredYears.contains(day.year) }

    /// 이날까지 사야 결제(2거래일)가 끝나 배당을 받는다.
    public func lastBuyDate(recordDate: DayDate) -> DayDate { tradingDay(before: recordDate, count: 2) }

    public func exDate(recordDate: DayDate) -> DayDate { tradingDay(before: recordDate, count: 1) }

    private func tradingDay(before recordDate: DayDate, count: Int) -> DayDate {
        var day = recordDate
        while !isTradingDay(day) { day = day.adding(days: -1) }
        for _ in 0..<count {
            repeat { day = day.adding(days: -1) } while !isTradingDay(day)
        }
        return day
    }
}
