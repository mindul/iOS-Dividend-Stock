import Foundation

/// 한국 시간 기준의 날짜. 시각과 시간대 때문에 하루가 밀리는 문제를 막는다.
public struct DayDate: Hashable, Comparable, Sendable {
    public let year, month, day: Int

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return calendar
    }()

    public init?(year: Int, month: Int, day: Int) {
        guard year >= 1900,
              DateComponents(calendar: Self.calendar, year: year, month: month, day: day).isValidDate
        else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    /// `20260821`, `2026/09/07`, `2026-09-07`을 읽는다.
    public init?(parsing text: String) {
        let digits = text.trimmingCharacters(in: .whitespaces).filter { $0 != "/" && $0 != "-" }
        guard digits.utf8.count == 8, let number = Int(digits), number > 0 else { return nil }
        self.init(year: number / 10_000, month: number / 100 % 100, day: number % 100)
    }

    private init(_ date: Date) {
        let parts = Self.calendar.dateComponents([.year, .month, .day], from: date)
        year = parts.year!
        month = parts.month!
        day = parts.day!
    }

    public static func today(now: Date = Date()) -> DayDate { DayDate(now) }

    public func date(hour: Int) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    public func adding(days: Int) -> DayDate {
        DayDate(Self.calendar.date(byAdding: .day, value: days, to: date(hour: 12))!)
    }

    /// 2월 29일은 평년의 2월 28일로 옮긴다.
    public func addingYears(_ years: Int) -> DayDate {
        DayDate(Self.calendar.date(byAdding: .year, value: years, to: date(hour: 12))!)
    }

    public func days(to other: DayDate) -> Int {
        Self.calendar.dateComponents([.day], from: date(hour: 12), to: other.date(hour: 12)).day!
    }

    public var compact: String { String(format: "%04d%02d%02d", year, month, day) }

    public static func < (lhs: DayDate, rhs: DayDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

extension DayDate: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = DayDate(parsing: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "잘못된 날짜: \(text)")
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(String(format: "%04d-%02d-%02d", year, month, day))
    }
}
