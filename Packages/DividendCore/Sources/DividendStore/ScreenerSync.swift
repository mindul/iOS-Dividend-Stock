import DividendCore
import Foundation

public struct SyncProgress: Sendable, Equatable {
    public enum Phase: Sendable { case listings, dividends, perShare, financials, done }
    public let phase: Phase
    public let completed, total: Int
}

public enum SyncStatus: Sendable, Equatable {
    /// 전체 데이터를 끝까지 받은 적이 없다.
    case firstDownload
    /// 조회는 할 수 있지만 새로 받아야 할 종목이 있다.
    case outdated(Int)
    case current
}

public struct SyncReport: Sendable {
    public let failedCodes: Set<String>
    /// 종목 목록을 갱신하지 못해 이전 목록을 썼을 때의 오류.
    public let listingError: (any Error)?
    /// DART 실적을 받다가 멈춘 이유. 이때도 증권사 값으로 조회할 수 있다.
    public let financialsError: (any Error)?
}

/// 추천배당주 조회에 쓸 전체 시장 데이터를 받는다. 중단하면 다음 실행 때 남은 종목부터 받는다.
public actor ScreenerSync {
    private static let maximumAge: TimeInterval = 7 * 86_400
    /// 한 묶음에서 하나도 받지 못한 채 이만큼 실패하면 서버 문제로 보고 멈춘다.
    private static let outageCount = 20
    private let store: MarketStore
    private let directory: any StockDirectory
    private let quotes: any QuoteProvider
    private let dividends: any DividendProvider
    private let financials: (any FinancialsProvider)?
    private let batchSize: Int
    private let now: @Sendable () -> Date

    public init(
        store: MarketStore, directory: any StockDirectory, quotes: any QuoteProvider, dividends: any DividendProvider,
        financials: (any FinancialsProvider)? = nil, batchSize: Int = 50, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.directory = directory
        self.quotes = quotes
        self.dividends = dividends
        self.financials = financials
        self.batchSize = batchSize
        self.now = now
    }

    public func status() async throws -> SyncStatus {
        guard try await store.syncDate(.completed) != nil else { return .firstDownload }
        let count = try await store.outdatedCount(before: try await cutoff(), asOf: .today(now: now()), financialsRetryBefore: financials?.isReady == true ? financialsRetry : nil)
        return count == 0 ? .current : .outdated(count)
    }

    /// 하루가 지난 종목 목록을 갱신한다. 실패하면 이전 목록을 두고 오류를 돌려준다.
    public func refreshListings(force: Bool = false) async throws -> (any Error)? {
        let age = try await store.listingsDate().map { now().timeIntervalSince($0) } ?? .infinity
        let isOldFormat = try await store.lacksSettlementMonths()
        guard force || age >= 86_400 || isOldFormat else { return nil }
        do {
            try await store.apply(listings: directory.listings(), at: now())
            return nil
        } catch {
            try Task.checkCancellation()
            if age == .infinity { throw error }
            return error
        }
    }

    private var financialsRetry: Date { now().addingTimeInterval(-Self.maximumAge) }

    /// 7일이 지났거나, 끝나지 않은 "새로 받기"보다 먼저 받은 데이터는 다시 받는다.
    private func cutoff() async throws -> Date {
        max(now().addingTimeInterval(-Self.maximumAge), try await store.syncDate(.forcedStart) ?? .distantPast)
    }

    /// 키나 네트워크 문제면 받은 데이터까지 저장하고 멈춘다. `force`로 시작한 수집도 멈춘 곳부터 이어받는다.
    @discardableResult
    public func run(force: Bool, progress: @escaping @Sendable (SyncProgress) -> Void) async throws -> SyncReport {
        progress(SyncProgress(phase: .listings, completed: 0, total: 0))
        if force, try await store.syncDate(.forcedStart) == nil { try await store.setSyncDate(now(), for: .forcedStart) }
        let listingError = try await refreshListings(force: force)
        let cutoff = try await cutoff()
        let today = DayDate.today(now: now()), period = DividendPeriod(today: today)
        let store = store, dividends = dividends, quotes = quotes, fetchedAt = now()

        var failed = try await collect(
            try await store.codesNeedingDividends(before: cutoff), phase: .dividends, progress: progress,
            fetch: { try await dividends.dividends(code: $0, from: period.from, to: period.to) },
            save: { try await store.apply(dividendBatch: $0, fetchedAt: fetchedAt) })
        failed.formUnion(try await collect(
            try await store.codesNeedingPerShare(before: cutoff, asOf: today), phase: .perShare, progress: progress,
            fetch: { try await quotes.quote(code: $0).perShare },
            save: { try await store.apply(perShareBatch: $0, fetchedAt: fetchedAt) }))
        // 일부 종목만 실패했다면 다음에 그 종목만 다시 받도록 시작 시각을 남겨 둔다.
        if failed.isEmpty { try await store.setSyncDate(nil, for: .forcedStart) }
        try await store.setSyncDate(now(), for: .completed)
        // 분기 보고서는 새로 나올 때만 바뀌므로 "새로 받기"에서도 이미 받은 실적은 그대로 쓴다.
        var financialsError: (any Error)?
        if let financials, financials.isReady {
            do {
                failed.formUnion(try await collect(
                    try await store.codesNeedingFinancials(retryBefore: financialsRetry, asOf: today), phase: .financials, progress: progress,
                    fetch: { try await financials.financials(code: $0, asOf: today) },
                    save: { try await store.apply(financialsBatch: $0, fetchedAt: fetchedAt) }))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                financialsError = error
            }
        }
        progress(SyncProgress(phase: .done, completed: 1, total: 1))
        return SyncReport(failedCodes: failed, listingError: listingError, financialsError: financialsError)
    }

    private func collect<Value: Sendable>(
        _ codes: [String], phase: SyncProgress.Phase, progress: @Sendable (SyncProgress) -> Void,
        fetch: @escaping @Sendable (String) async throws -> Value, save: @Sendable ([String: Value]) async throws -> Void
    ) async throws -> Set<String> {
        var failed: Set<String> = []
        progress(SyncProgress(phase: phase, completed: 0, total: codes.count))
        for start in stride(from: 0, to: codes.count, by: batchSize) {
            try Task.checkCancellation()
            let batch = codes[start..<min(start + batchSize, codes.count)]
            let (results, outage) = await withTaskGroup(of: (String, Result<Value, any Error>).self) { group in
                for code in batch {
                    group.addTask {
                        do { return (code, .success(try await fetch(code))) } catch { return (code, .failure(error)) }
                    }
                }
                var results: [(String, Result<Value, any Error>)] = []
                var outage: (any Error)?, hasSuccess = false
                for await result in group {
                    results.append(result)
                    switch result.1 {
                    case .success: hasSuccess = true
                    case .failure(let error):
                        if !hasSuccess, outage == nil, results.count >= Self.outageCount {
                            outage = error
                            group.cancelAll()
                        }
                    }
                }
                return (results, outage)
            }
            var values: [String: Value] = [:]
            var fatal = outage
            for (code, result) in results {
                switch result {
                case .success(let value): values[code] = value
                case .failure(let error):
                    failed.insert(code)
                    if stopsEverything(error) { fatal = error }
                }
            }
            // 멈추기 전에 받은 데이터부터 저장해야 이어받을 수 있다.
            try await save(values)
            try Task.checkCancellation()
            if let fatal { throw fatal }
            progress(SyncProgress(phase: phase, completed: batch.endIndex, total: codes.count))
        }
        return failed
    }
}
