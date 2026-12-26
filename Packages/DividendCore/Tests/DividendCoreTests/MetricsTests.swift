import Foundation
import Testing
@testable import DividendCore

@Suite struct MetricsTests {
    func metrics(price: Decimal = 100, roe: Decimal? = 10, eps: Decimal = 5, bps: Decimal = 200, cap: Decimal? = 1000,
                 dividend: Decimal = 5, reported: Decimal? = nil) -> StockMetrics {
        MetricsBuilder.make(price: price, roe: roe, perShare: PerShare(eps: eps, bps: bps), marketCap: cap,
                            trailing: TrailingDividend(reported: reported ?? dividend, normalized: dividend, hasOutlier: reported != nil),
                            usesCommonStock: false)
    }
    @Test func ktng() {
        let m = metrics(price: 159500, roe: Decimal(string: "12.13"), eps: 8973, bps: 89409, dividend: 6600)
        let r = ScreenCriteria(limits: [.roe: 10, .per: 20, .dividendYield: 5]).evaluate(m)
        #expect(r.verdicts == [.roe: .pass, .per: .pass, .dividendYield: .fail])
        #expect(r.overall == .fail)
        #expect(r.passCount == 2)
    }
    @Test func boundaries() { // ROE 10, PER 20, PBR 0.5, 수익률 5, 시가총액 1000
        let r = ScreenCriteria(limits: [.roe: 10, .per: 20, .pbr: Decimal(string: "0.5")!, .dividendYield: 5, .marketCap: 1000]).evaluate(metrics())
        #expect(r.verdicts == [.roe: .pass, .per: .fail, .pbr: .fail, .dividendYield: .pass, .marketCap: .pass])
    }
    @Test func unroundedValue() {
        #expect(ScreenCriteria(limits: [.roe: 10]).evaluate(metrics(roe: Decimal(string: "9.99"))).overall == .fail)
    }
    @Test func emptyCriteria() {
        let r = ScreenCriteria().evaluate(metrics())
        #expect(r.overall == .pass && r.verdicts.isEmpty && r.passCount == 0)
    }
    @Test func lossMaker() {
        let m = metrics(eps: -100)
        #expect(m.values[.per] == .negative)
        #expect(ScreenCriteria(limits: [.per: 20]).evaluate(m).overall == .fail)
    }
    @Test func infraFund() {
        let m = metrics(roe: nil, eps: 0, bps: 0)
        #expect(m.values[.per] == .unavailable && m.values[.pbr] == .unavailable && m.values[.roe] == .unavailable)
        #expect(ScreenCriteria(limits: [.per: 20]).evaluate(m).overall == .unavailable)
    }
    @Test func missingPerShareIsUnavailable() {
        let m = MetricsBuilder.make(price: 100, roe: 1, perShare: nil, marketCap: nil,
                                    trailing: TrailingDividend(reported: 0, normalized: 0, hasOutlier: false), usesCommonStock: false)
        #expect(m.values[.per] == .unavailable && m.values[.marketCap] == .unavailable && m.values[.dividendYield] == .unavailable)
        #expect(m.reportedYield == nil)
    }
    @Test func failBeatsUnavailable() {
        #expect(ScreenCriteria(limits: [.per: 20, .dividendYield: 50]).evaluate(metrics(eps: 0)).overall == .fail)
    }
    @Test func outlierYield() throws {
        let m = metrics(price: 157300, dividend: 1684, reported: 5914)
        #expect(ScreenCriteria(limits: [.dividendYield: 3]).evaluate(m).overall == .fail)
        #expect(try #require(m.reportedYield) > 3)
    }
}
