import Foundation

public protocol Sleeper: Sendable {
    func sleep(seconds: Double) async throws
}

public struct TaskSleeper: Sleeper {
    public init() {}
    public func sleep(seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
}

/// 어느 1초 구간에도 시작이 `perSecond`건을 넘지 않도록 시작 시각을 정한다.
struct StartSchedule {
    let perSecond: Int
    private var recent: [Double] = []

    init(perSecond: Int) { self.perSecond = perSecond }

    mutating func reserve(at now: Double) -> Double {
        let start = recent.count < perSecond ? now : max(now, recent[0] + 1)
        recent.append(start)
        if recent.count > perSecond { recent.removeFirst() }
        return start
    }
}

public actor RateLimiter {
    private let maxConcurrent: Int
    private let sleeper: any Sleeper
    private var schedule: StartSchedule
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(perSecond: Int, maxConcurrent: Int, sleeper: any Sleeper = TaskSleeper()) {
        self.maxConcurrent = maxConcurrent
        self.sleeper = sleeper
        schedule = StartSchedule(perSecond: perSecond)
    }

    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        let now = ProcessInfo.processInfo.systemUptime
        let delay = schedule.reserve(at: now) - now
        if delay > 0 { try await sleeper.sleep(seconds: delay) }
        return try await operation()
    }

    private func acquire() async {
        if running < maxConcurrent {
            running += 1
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    /// 기다리는 작업이 있으면 자리를 그대로 넘긴다.
    private func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}
