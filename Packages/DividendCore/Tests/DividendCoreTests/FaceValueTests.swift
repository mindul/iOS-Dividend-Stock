import Foundation
import Testing
@testable import DividendCore

@Suite struct FaceValueTests {
    func record(_ date: String, _ amount: Decimal, face: Decimal?) -> DividendRecord {
        DividendRecord(code: "1", recordDate: DayDate(parsing: date)!, kind: .interim, amount: amount, payDate: nil, faceValue: face)
    }
    @Test func splitAndMergeKeepTheTotal() {
        #expect(record("20260331", 500, face: 5000).adjusted(to: 1000).amount == 100)
        #expect(record("20260331", 100, face: 500).adjusted(to: 5000).amount == 1000)
    }
    /// 무액면, 외국 회사, 액면가를 모르는 종목은 건드리지 않는다.
    @Test(arguments: [(nil, 1000), (5000, nil), (5000, 0), (15, 1000), (5000, 2), (1000, 1000)] as [(Decimal?, Decimal?)])
    func unknownFaceValuesChangeNothing(old: Decimal?, current: Decimal?) {
        let r = record("20260331", 500, face: old)
        #expect(r.adjusted(to: current) == r)
    }
    @Test func rateGivesTheFaceValue() {
        #expect(FaceValue.derived(amount: 1048, rate: Decimal(string: "20.96")) == 5000)
        #expect(FaceValue.derived(amount: 372, rate: 372) == 100)
        #expect(FaceValue.derived(amount: 372, rate: 100) == nil)
        #expect(FaceValue.derived(amount: 0, rate: 0) == nil)
    }
    @Test func changeIsExplained() throws {
        let records = [record("20260930", 100, face: 1000), record("20260630", 500, face: 5000), record("20260331", 500, face: 5000)]
        let change = try #require(FaceChange(records: records, current: 1000))
        #expect(change.lastOldDate == DayDate(parsing: "20260630"))
        #expect(change.title == "액면분할" && change.advice.contains("수량은 ×5, 단가는 ÷5"))
        #expect(change.affects([trade(.buy, "20260105", 1, 1000)]))
        #expect(!change.affects([trade(.buy, "20260701", 1, 1000)]))
        #expect(FaceChange(records: records, current: 5000)?.title == "액면병합")
        #expect(FaceChange(records: [records[0]], current: 1000) == nil)
    }
}
