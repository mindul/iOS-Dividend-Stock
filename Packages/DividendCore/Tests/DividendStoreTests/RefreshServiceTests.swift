import DividendCore
import Foundation
import Testing
@testable import DividendStore

@Suite struct RefreshServiceTests {
    func setUp(_ codes: [String] = ["033780"], stocks: [StockListing] = [ktng]) async throws -> (MarketStore, FakeProvider) {
        let s = try makeStore()
        try await s.apply(listings: stocks, at: now)
        for code in codes { try await s.saveWatch(WatchEntry(code: code, createdAt: now)) }
        return (s, FakeProvider(stocks: stocks, payers: Set(codes)))
    }
    func service(_ s: MarketStore, _ f: FakeProvider, at date: Date = now) -> RefreshService {
        RefreshService(store: s, directory: f, quotes: f, dividends: f, now: { date })
    }
    @Test func cacheWindows() async throws {
        let (s, f) = try await setUp()
        _ = await service(s, f).refresh(force: false)
        #expect(await f.counts == [1, 1])
        await f.resetCalls()
        _ = await service(s, f, at: now + 9 * 60).refresh(force: false)
        #expect(await f.counts == [0, 0])
        _ = await service(s, f, at: now + 11 * 60).refresh(force: false)
        #expect(await f.counts == [1, 0])
        await f.resetCalls()
        _ = await service(s, f).refresh(force: true)
        #expect(await f.counts == [1, 1])
    }
    @Test func partialFailure() async throws {
        let codes = ["000001", "000002", "000003"]
        let (s, f) = try await setUp(codes, stocks: codes.map { listing($0) })
        await f.set(failures: ["000002": KISError.malformedResponse])
        let report = await service(s, f).refresh(force: false)
        #expect(report.failedCodes == ["000002"])
        #expect(try await s.quote(code: "000001") != nil)
        #expect(try await s.quote(code: "000003") != nil)
    }
    @Test func quoteFailureDoesNotSkipDividends() async throws {
        let (s, f) = try await setUp()
        await f.set(quoteFailures: ["033780"])
        let report = await service(s, f).refresh(force: false)
        #expect(report.failedCodes == ["033780"])
        #expect(await f.dividendCalls == ["033780"])
    }
    @Test func delistedStockIsNotRequested() async throws {
        let (s, f) = try await setUp()
        try await s.apply(listings: [listing("000001")], at: now)
        let report = await service(s, f).refresh(force: true)
        #expect(report.failedCodes.isEmpty && report.message == nil)
        #expect(await f.counts == [0, 0])
    }
    @Test func credentialErrorIsReported() async throws {
        let (s, f) = try await setUp()
        await f.set(failures: ["033780": KISError.missingCredentials])
        let report = await service(s, f).refresh(force: false)
        #expect(report.needsCredentials && report.message != nil)
    }
    @Test func badMasterFileKeepsOldData() async throws {
        let (s, f) = try await setUp()
        await f.set(listingError: MasterFileError.unexpectedFormat)
        let report = await service(s, f, at: now + 2 * 86400).refresh(force: false)
        #expect(try await s.isListed(code: "033780") == true)
        #expect(report.message != nil)
        #expect(try await s.quote(code: "033780") != nil)
    }
    @Test func preferredStockAlsoLoadsCommonQuote() async throws {
        let (s, f) = try await setUp(["033785"], stocks: [ktng, listing("033785", preferredOf: "033780")])
        _ = await service(s, f).refresh(force: false)
        #expect(await Set(f.quoteCalls) == ["033780", "033785"])
        let row = try #require(try await s.watchRows(asOf: today).first)
        #expect(row.metrics.values[.per] == .value(159_500 / Decimal(8973)))
    }
    @Test func nothingTrackedMakesNoCalls() async throws {
        let (s, f) = try await setUp([])
        _ = await service(s, f).refresh(force: true)
        #expect(await f.counts == [0, 0])
    }
}
