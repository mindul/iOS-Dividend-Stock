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
}
