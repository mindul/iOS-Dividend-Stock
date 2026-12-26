import DividendCore
import Foundation

public struct SyncProgress: Sendable, Equatable {
    public enum Phase: Sendable { case listings, dividends, perShare, done }
    public let phase: Phase
    public let completed, total: Int
}

/// 추천배당주 조회에 쓸 전체 시장 데이터를 받는다. 중단하면 다음 실행 때 남은 종목부터 받는다.
public actor ScreenerSync {
    private static let maximumAge: TimeInterval = 7 * 86_400
    private let store: MarketStore
    private let directory: any StockDirectory
    private let quotes: any QuoteProvider
    private let dividends: any DividendProvider
    private let batchSize: Int
    private let now: @Sendable () -> Date

    public init(
        store: MarketStore, directory: any StockDirectory, quotes: any QuoteProvider, dividends: any DividendProvider,
        batchSize: Int = 50, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.directory = directory
        self.quotes = quotes
        self.dividends = dividends
        self.batchSize = batchSize
        self.now = now
    }

    public func needsSync() async -> Bool {
        do {
            guard try await store.listingsDate() != nil else { return true }
            let cutoff = now().addingTimeInterval(-Self.maximumAge)
            if try await !store.codesNeedingDividends(before: cutoff).isEmpty { return true }
            return try await !store.codesNeedingPerShare(before: cutoff, asOf: .today(now: now())).isEmpty
        } catch {
            return true
        }
    }

    /// 받지 못한 종목코드를 돌려준다. 키나 네트워크 문제면 받은 데이터까지 저장하고 멈춘다.
    @discardableResult
    public func run(force: Bool, progress: @escaping @Sendable (SyncProgress) -> Void) async throws -> Set<String> {
        progress(SyncProgress(phase: .listings, completed: 0, total: 0))
        let listingAge = try await store.listingsDate().map { now().timeIntervalSince($0) } ?? .infinity
        if force || listingAge >= 86_400 {
            do {
                try await store.apply(listings: directory.listings(), at: now())
            } catch {
                // 이전 목록이 있으면 그대로 쓴다.
                try Task.checkCancellation()
                if listingAge == .infinity { throw error }
            }
        }

        let cutoff = force ? now().addingTimeInterval(1) : now().addingTimeInterval(-Self.maximumAge)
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
        progress(SyncProgress(phase: .done, completed: 1, total: 1))
        return failed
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
            let results = await withTaskGroup(of: (String, Result<Value, any Error>).self) { group in
                for code in batch {
                    group.addTask {
                        do { return (code, .success(try await fetch(code))) } catch { return (code, .failure(error)) }
                    }
                }
                var results: [(String, Result<Value, any Error>)] = []
                for await result in group { results.append(result) }
                return results
            }
            var values: [String: Value] = [:]
            var fatal: (any Error)?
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
