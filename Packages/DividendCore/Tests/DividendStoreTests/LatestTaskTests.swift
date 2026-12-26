import Testing
@testable import DividendStore

@MainActor @Suite struct LatestTaskTests {
    @Test func newerWorkWaitsForAndReplacesOlderWork() async throws {
        let runner = LatestTask()
        var pending: Set<String> = []
        func schedule(_ items: [String]) {
            runner.run {
                pending = []
                for item in items {
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .milliseconds(20))
                    pending.insert(item)
                }
            }
        }
        schedule(["a", "b", "c"])
        try await Task.sleep(for: .milliseconds(10))
        schedule([])
        await runner.finish()
        #expect(pending.isEmpty)
    }
}
