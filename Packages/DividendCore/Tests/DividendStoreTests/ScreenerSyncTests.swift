import DividendCore
import Foundation
import Testing
@testable import DividendStore

@Suite struct ScreenerSyncTests {
    let codes = ["000010", "000020", "000030", "000040", "000050"]
    func sync(_ s: MarketStore, _ f: FakeProvider, batch: Int = 50, at date: Date = now) -> ScreenerSync {
        ScreenerSync(store: s, directory: f, quotes: f, dividends: f, batchSize: batch, now: { date })
    }
    @Test func fullRunThenNothingToDo() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: codes.map { listing($0) }, payers: ["000010", "000030"])
        #expect(await sync(s, f).needsSync())
        _ = try await sync(s, f).run(force: false) { _ in }
        #expect(await Set(f.dividendCalls) == Set(codes))
        #expect(await Set(f.quoteCalls) == ["000010", "000030"])
        #expect(await !sync(s, f).needsSync())
        await f.resetCalls()
        _ = try await sync(s, f).run(force: false) { _ in }
        #expect(await f.counts == [0, 0])
        #expect(await f.listingCalls == 0)
        #expect(await sync(s, f, at: now + 8 * 86400).needsSync())
    }
    @Test func syncResumesAfterCancel() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: codes.map { listing($0) }, payers: Set(codes))
        let box = TaskBox()
        await f.set(onDividend: { if $0 == 2 { box.cancel() } })
        let task = Task { _ = try await sync(s, f, batch: 1).run(force: false) { _ in } }
        box.set(task)
        await #expect(throws: CancellationError.self) { try await task.value }
        let done = await f.dividendCalls
        #expect(done.count == 2)
        await f.set(onDividend: nil)
        await f.resetCalls()
        _ = try await sync(s, f, batch: 1).run(force: false) { _ in }
        #expect(await Set(f.dividendCalls) == Set(codes).subtracting(done))
    }
    @Test func preferredSharesUseOneCommonQuote() async throws {
        let stocks = [listing("000010"), listing("000015", preferredOf: "000010"), listing("000017", preferredOf: "000010")]
        let s = try makeStore(), f = FakeProvider(stocks: stocks, payers: ["000015", "000017"])
        _ = try await sync(s, f).run(force: false) { _ in }
        #expect(await f.quoteCalls == ["000010"])
    }
    @Test func oneFailureIsSkippedAndRetriedLater() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: codes.map { listing($0) }, payers: Set(codes))
        await f.set(failures: ["000020": KISError.malformedResponse])
        let failed = try await sync(s, f).run(force: false) { _ in }
        #expect(failed == ["000020"])
        await f.set(failures: [:])
        await f.resetCalls()
        _ = try await sync(s, f).run(force: false) { _ in }
        #expect(await f.dividendCalls == ["000020"])
    }
    @Test func credentialErrorStopsEverything() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: codes.map { listing($0) }, payers: Set(codes))
        await f.set(failures: Dictionary(uniqueKeysWithValues: codes.map { ($0, KISError.invalidCredentials) }))
        await #expect(throws: KISError.invalidCredentials) { _ = try await sync(s, f, batch: 1).run(force: false) { _ in } }
        #expect(await f.dividendCalls.count == 1)
    }
    @Test func etfIsSkipped() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: [listing("000010", group: "EF")])
        _ = try await sync(s, f).run(force: false) { _ in }
        #expect(await f.dividendCalls.isEmpty)
    }
}

final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, any Error>?
    private var isCancelled = false
    func set(_ task: Task<Void, any Error>) { lock.withLock { self.task = task; if isCancelled { task.cancel() } } }
    func cancel() { lock.withLock { isCancelled = true; task?.cancel() } }
}
