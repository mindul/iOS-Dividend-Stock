import Foundation
@testable import DividendCore

/// 2026-12-26 한국투자증권 배당일정 조회에서 가져온 실제 값.
enum Samples {
    static let asOf = DayDate(parsing: "20261226")!

    static func record(_ code: String, _ date: String, _ kind: String, _ amount: Decimal, _ pay: String) -> DividendRecord {
        DividendRecord(code: code, recordDate: DayDate(parsing: date)!, kind: DividendKind(kisName: kind), amount: amount, payDate: DayDate(parsing: pay))
    }
    static let ktng = [
        record("033780", "20261231", "결산", 0, ""), record("033780", "20260821", "분기", 2000, "20260907"),
        record("033780", "20260227", "결산", 4600, "20260427"), record("033780", "20251231", "결산", 0, ""),
        record("033780", "20250822", "분기", 1400, "20250908"), record("033780", "20250228", "결산", 4200, "20250428"),
        record("033780", "20240630", "분기", 1200, "20240828"),
    ]
    static let samsungPref = [
        record("005935", "20260930", "분기", 4601, "20261127"), record("005935", "20260630", "분기", 374, "20260828"),
        record("005935", "20260331", "분기", 372, "20260529"), record("005935", "20251231", "결산", 567, "20260417"),
        record("005935", "20250930", "분기", 370, "20251119"), record("005935", "20250630", "분기", 367, "20250820"),
        record("005935", "20250331", "분기", 365, "20250520"), record("005935", "20241231", "결산", 364, "20250418"),
    ]
    static let macquarie = [
        record("088980", "20261231", "결산", 350, ""), record("088980", "20260630", "분기", 350, "20260828"),
        record("088980", "20251231", "결산", 380, "20260227"), record("088980", "20250630", "반기", 380, "20250829"),
    ]
}
