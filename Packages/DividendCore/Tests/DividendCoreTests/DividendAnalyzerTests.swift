import Testing
@testable import DividendCore

@Suite struct DividendAnalyzerTests {
    let d = Samples.asOf

    @Test func kisKindNames() {
        #expect(DividendKind(kisName: "결산") == .settlement)
        #expect(DividendKind(kisName: "분기") == .interim)
        #expect(DividendKind(kisName: "반기") == .interim)
    }
    @Test func statusSeparatesZeroFromMissingPayDate() {
        #expect(Samples.ktng[0].status == .undetermined)
        #expect(Samples.ktng[1].status == .confirmed)
        #expect(Samples.macquarie[0].status == .payDatePending)
    }
    @Test func ktngTrailingIgnoresUndetermined() {
        #expect(DividendAnalyzer.trailing(Samples.ktng, asOf: d) == TrailingDividend(reported: 6600, normalized: 6600, hasOutlier: false))
    }
    @Test func samsungSpecialDividendIsNormalized() { // 4601 > 2 × 중앙값 371
        #expect(DividendAnalyzer.trailing(Samples.samsungPref, asOf: d) == TrailingDividend(reported: 5914, normalized: 1684, hasOutlier: true))
    }
    @Test func futurePendingDividendIsNotTrailing() {
        #expect(DividendAnalyzer.trailing(Samples.macquarie, asOf: d).reported == 730)
    }
    @Test(arguments: ["20261231", "20270226"]) func announcedButUnpaidIsNotTrailing(asOf: String) {
        #expect(DividendAnalyzer.trailing(Samples.macquarie, asOf: DayDate(parsing: asOf)!).reported == 730)
    }
    @Test func missingPayDateCountsOnceItMustHaveBeenPaid() {
        let r = [Samples.record("1", "20251231", "결산", 500, "")]
        #expect(DividendAnalyzer.trailing(r, asOf: DayDate(parsing: "20260301")!).reported == 0)
        #expect(DividendAnalyzer.trailing(r, asOf: d).reported == 500)
    }
    @Test func earlierPayDateThanLastYearIsNotCountedTwice() {
        let r = [Samples.record("1", "20241231", "결산", 500, "20250425"), Samples.record("1", "20251231", "결산", 600, "20260410")]
        #expect(DividendAnalyzer.trailing(r, asOf: DayDate(parsing: "20260415")!).reported == 600)
    }
    @Test func monthlyDividendsAreAllCounted() {
        let r = (1...12).map { Samples.record("1", String(format: "2026%02d28", $0), "분기", 100, String(format: $0 < 12 ? "2026%02d10" : "2027%02d10", $0 % 12 + 1)) }
        #expect(DividendAnalyzer.trailing(r, asOf: DayDate(parsing: "20270115")!).reported == 1200)
    }
    @Test func januaryKeepsLastYearsSettlement() {
        #expect(DividendAnalyzer.trailing(Samples.samsungPref, asOf: DayDate(parsing: "20270115")!).reported == 5914)
    }
    @Test func shortHistoryIsNotAnOutlier() {
        let r = [Samples.record("1", "20260630", "분기", 1000, "20260801"), Samples.record("1", "20260331", "분기", 100, "20260501")]
        #expect(!DividendAnalyzer.trailing(r, asOf: d).hasOutlier)
    }

    // 분기배당 전환
    @Test func switchToQuarterlyIsNotCountedTwice() {
        #expect(DividendAnalyzer.trailing(Samples.switched, asOf: d) == TrailingDividend(reported: 4200, normalized: 2400, hasOutlier: false, hasQuarterlySwitch: true))
    }
    /// 분기배당이 하나씩 지급되는 동안에도 1년 총액은 그대로다.
    @Test(arguments: ["20260701", "20260901", "20261226"]) func totalStaysLevelDuringTheSwitch(asOf: String) {
        #expect(DividendAnalyzer.trailing(Samples.switched, asOf: DayDate(parsing: asOf)!).normalized == 2400)
    }
    @Test func missingPayDatesDoNotHideTheSwitch() {
        let r = Samples.switched.map { DividendRecord(code: $0.code, recordDate: $0.recordDate, kind: $0.kind, amount: $0.amount, payDate: nil) }
        #expect(DividendAnalyzer.trailing(r, asOf: d).normalized == 2400)
    }
    /// 결산배당이 여전히 큰 회사는 나눠 준 만큼만 뺀다.
    @Test func smallQuartersReduceTheSettlementOnlyByTheirSum() {
        let r = Samples.switched.map { DividendRecord(code: $0.code, recordDate: $0.recordDate, kind: $0.kind, amount: $0.kind == .interim ? 100 : $0.amount, payDate: $0.payDate) }
        #expect(DividendAnalyzer.trailing(r, asOf: d).normalized == 2400)
    }
    @Test func raisedQuartersKeepAtLeastOneQuarter() {
        let r = Samples.switched.map { DividendRecord(code: $0.code, recordDate: $0.recordDate, kind: $0.kind, amount: $0.kind == .interim ? 800 : $0.amount, payDate: $0.payDate) }
        #expect(DividendAnalyzer.trailing(r, asOf: d).normalized == 3200)
    }
    @Test func oneNewInterimIsNotASwitch() {
        let r = Samples.switched.filter { $0.kind == .settlement || $0.recordDate == DayDate(parsing: "20260630")! }
        #expect(DividendAnalyzer.trailing(r, asOf: d) == TrailingDividend(reported: 3000, normalized: 3000, hasOutlier: false))
    }
    @Test func usualQuarterlyPayerIsNotASwitch() {
        #expect(!DividendAnalyzer.trailing(Samples.samsungPref, asOf: d).hasQuarterlySwitch)
        #expect(!DividendAnalyzer.trailing(Samples.ktng, asOf: d).hasQuarterlySwitch)
    }
}
