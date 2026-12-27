import Foundation
import Testing
@testable import DividendCore

@Suite struct DividendForecasterTests {
    func forecast(_ records: [DividendRecord], quantity: Int = 10, bought: String = "20260105", asOf: String = "20261226") throws -> ForecastSummary {
        try DividendForecaster.forecast(
            records: records, trades: [trade(.buy, bought, quantity, 1000, code: records[0].code)],
            asOf: DayDate(parsing: asOf)!, taxRate: Decimal(string: "0.154")!, calendar: .bundled())
    }
    func day(_ s: String) -> DayDate { DayDate(parsing: s)! }

    @Test func ktngForecast() throws {
        let f = try forecast(Samples.ktng)
        #expect(f.payments.map(\.payDate) == [day("20270427"), day("20270907")])
        #expect(f.payments.map(\.gross) == [46000, 20000])
        #expect(f.payments.map(\.isEstimated) == [true, true])
        #expect(f.estimatedNet == 55836)
        #expect(f.confirmedNet == 0)
        #expect(f.net(year: 2027, month: 4).estimated == 38916)
        #expect(f.net(year: 2027, month: 5).estimated == 0)
    }
    @Test func announcedReplacesEstimate() throws {
        let f = try forecast(Samples.ktng + [Samples.record("033780", "20270226", "결산", 5000, "20270426")])
        let april = f.payments.filter { $0.payDate?.month == 4 }
        #expect(april.map(\.gross) == [50000])
        #expect(april.first?.isEstimated == false)
        #expect(f.payments.count == 2)
    }
    @Test func outlierUsesMedian() throws {
        let p = try #require(try forecast(Samples.samsungPref).payments.first { $0.payDate == day("20271127") })
        #expect(p.perShare == 371)
        #expect(p.isOutlierAdjusted)
    }
    @Test func pendingPayDateIsUndatedAndNotDuplicated() throws {
        let f = try forecast(Samples.macquarie)
        #expect(f.undatedNet == 2961)
        #expect(f.confirmedNet == 2961)
        #expect(!f.payments.contains { $0.payDate == day("20270227") })
    }
    @Test func boughtAfterLastBuyDateGetsNothing() throws {
        let f = try forecast(Samples.ktng, bought: "20260820", asOf: "20260825")
        #expect(!f.payments.contains { $0.payDate == day("20260907") })
    }
    @Test func boughtOnLastBuyDateIsPaid() throws {
        let f = try forecast(Samples.ktng, bought: "20260819", asOf: "20260825")
        #expect(f.payments.first { $0.payDate == day("20260907") }?.gross == 20000)
    }
    @Test func announcedQuarterDoesNotSwallowNextQuarter() throws { // 12-31과 3-31은 90일 차이
        let r = [Samples.record("1", "20251231", "분기", 100, "20260110"), Samples.record("1", "20260331", "분기", 100, "20260501"),
                 Samples.record("1", "20261231", "분기", 100, "20270220")]
        let f = try forecast(r, asOf: "20270115")
        #expect(f.payments.map(\.payDate) == [day("20270220"), day("20270501")])
    }
    @Test func unpaidDividendIsNotAlsoEstimated() throws {
        let f = try forecast(Samples.macquarie, asOf: "20270115")
        #expect(f.payments.filter(\.isEstimated).allSatisfy { $0.payDate != nil })
        #expect(f.undatedNet == 2961)
    }
    @Test func paymentStaysOnItsPayDateAndIsNotAlsoASource() throws {
        let r = [Samples.record("1", "20261130", "결산", 1000, "20270107")]
        let onDay = try forecast(r, asOf: "20270107")
        #expect(onDay.payments.map(\.payDate) == [day("20270107")] && onDay.payments.first?.isEstimated == false)
        let after = try forecast(r, asOf: "20270108")
        #expect(after.payments.map(\.payDate) == [day("20280107")] && after.payments.first?.isEstimated == true)
    }
    @Test func netRoundsDown() throws {
        let f = try forecast([Samples.record("1", "20261130", "결산", 333, "20270105")], quantity: 1)
        #expect(f.confirmedNet == 281)
    }
    @Test func forecastAfterSwitchKeepsTheYearlyTotal() throws {
        let f = try forecast(Samples.switched)
        #expect(f.payments.map(\.perShare) == [600, 600, 600, 600])
        #expect(f.payments.map(\.isSwitchAdjusted) == [true, false, false, false])
        #expect(!f.payments.contains { $0.isOutlierAdjusted })
    }
    /// 아직 지급되지 않은 분기배당이 있어도 예상 총액은 그대로다.
    @Test func forecastDuringSwitchKeepsTheYearlyTotal() throws {
        let f = try forecast(Samples.switched, asOf: "20261015")
        let total = f.payments.reduce(Decimal(0)) { $0 + $1.perShare }
        #expect(total == 2400)
    }
    @Test func announcedSettlementReplacesTheReducedEstimate() throws {
        let f = try forecast(Samples.switched.filter { $0.amount > 0 } + [Samples.record("037710", "20261231", "결산", 700, "20270420")], asOf: "20270215")
        #expect(f.payments.filter { $0.kind == .settlement }.map(\.perShare) == [700])
        #expect(!f.payments.contains { $0.isSwitchAdjusted })
    }
}
