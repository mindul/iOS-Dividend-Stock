import Foundation
import Testing
@testable import DividendCore

@Suite struct RateLimiterTests {
    @Test func noMoreThanLimitStartsInAnySecond() {
        var schedule = StartSchedule(perSecond: 10)
        let starts = (0..<25).map { _ in schedule.reserve(at: 100) }
        for start in starts { #expect(starts.filter { $0 >= start && $0 < start + 1 }.count <= 10) }
        #expect(starts.last == 102)
    }
    @Test func concurrencyIsCapped() async throws {
        actor Counter {
            var current = 0, peak = 0, total = 0
            func enter() { current += 1; total += 1; peak = max(peak, current) }
            func leave() { current -= 1 }
        }
        let limiter = RateLimiter(perSecond: 1000, maxConcurrent: 4, sleeper: TaskSleeper()), counter = Counter()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<25 {
                group.addTask {
                    try await limiter.run {
                        await counter.enter()
                        try await Task.sleep(for: .milliseconds(5))
                        await counter.leave()
                    }
                }
            }
            try await group.waitForAll()
        }
        #expect(await counter.peak == 4)
        #expect(await counter.total == 25)
    }
    @Test func failureReleasesItsPlace() async throws {
        let limiter = RateLimiter(perSecond: 1000, maxConcurrent: 1, sleeper: TaskSleeper())
        await #expect(throws: URLError.self) { try await limiter.run { throw URLError(.timedOut) } }
        #expect(try await limiter.run { 7 } == 7)
    }
}
