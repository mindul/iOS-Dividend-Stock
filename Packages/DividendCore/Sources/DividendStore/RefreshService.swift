import DividendCore
import Foundation

public struct RefreshReport: Sendable {
    public let failedCodes: Set<String>
    public let message: String?
    public let needsCredentials: Bool
}

/// 보유·관심종목만 갱신한다.
public actor RefreshService {
    private let store: MarketStore
    private let directory: any StockDirectory
    private let quotes: any QuoteProvider
    private let dividends: any DividendProvider
    private let now: @Sendable () -> Date

    public init(
        store: MarketStore, directory: any StockDirectory, quotes: any QuoteProvider, dividends: any DividendProvider,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.directory = directory
        self.quotes = quotes
        self.dividends = dividends
        self.now = now
    }

    /// 종목 검색에 쓰는 목록을 하루에 한 번 받는다.
    public func refreshListings() async throws {
        if let date = try await store.listingsDate(), now().timeIntervalSince(date) < 86_400 { return }
        try await store.apply(listings: directory.listings(), at: now())
    }

    public func refresh(force: Bool) async -> RefreshReport {
        var failed: Set<String> = []
        var firstError: (any Error)?
        do {
            let codes = try await store.trackedCodes()
            guard !codes.isEmpty else { return RefreshReport(failedCodes: [], message: nil, needsCredentials: false) }
            do { try await refreshListings() } catch { firstError = error }

            var quoteCodes = codes
            for code in codes { if let common = try await store.listing(code: code)?.commonCode { quoteCodes.insert(common) } }

            let outcomes = await withTaskGroup(of: (String, (any Error)?).self) { group in
                for code in quoteCodes {
                    let includesDividends = codes.contains(code)
                    group.addTask { (code, await self.update(code, includesDividends: includesDividends, force: force)) }
                }
                var outcomes: [(String, (any Error)?)] = []
                for await outcome in group { outcomes.append(outcome) }
                return outcomes
            }
            for case (let code, let error?) in outcomes {
                failed.insert(code)
                if firstError == nil || stopsEverything(error) { firstError = error }
            }
        } catch {
            firstError = error
        }
        let needsCredentials = switch firstError {
        case KISError.missingCredentials?, KISError.invalidCredentials?: true
        default: false
        }
        return RefreshReport(failedCodes: failed, message: firstError.map(ErrorText.describe), needsCredentials: needsCredentials)
    }

    /// 종목 하나의 현재가를 받는다. 우선주는 보통주의 실적도 받는다.
    public func refreshQuote(code: String) async throws {
        guard try await store.isListed(code: code) else { return }
        try await updateQuote(code, force: false, maxAge: 60)
        if let common = try await store.listing(code: code)?.commonCode { try await updateQuote(common, force: false) }
    }

    /// 시세를 못 받아도 배당은 받는다. 상장폐지된 종목은 요청하지 않는다.
    private nonisolated func update(_ code: String, includesDividends: Bool, force: Bool) async -> (any Error)? {
        do {
            if try await store.listingsDate() != nil, try await !store.isListed(code: code) { return nil }
        } catch {
            return error
        }
        var firstError: (any Error)?
        do { try await updateQuote(code, force: force) } catch { firstError = error }
        guard includesDividends else { return firstError }
        do { try await updateDividends(code, force: force) } catch { firstError = firstError ?? error }
        return firstError
    }

    private nonisolated func updateQuote(_ code: String, force: Bool, maxAge: TimeInterval = 600) async throws {
        let age = try await store.quote(code: code).map { now().timeIntervalSince($0.fetchedAt) } ?? .infinity
        if force || age >= maxAge { try await store.apply(quote: quotes.quote(code: code)) }
    }

    private nonisolated func updateDividends(_ code: String, force: Bool) async throws {
        let age = try await store.dividendsDate(code: code).map { now().timeIntervalSince($0) } ?? .infinity
        guard force || age >= 86_400 else { return }
        let period = DividendPeriod(today: .today(now: now()))
        let records = try await dividends.dividends(code: code, from: period.from, to: period.to)
        try await store.apply(dividends: records, for: code, fetchedAt: now())
    }
}
