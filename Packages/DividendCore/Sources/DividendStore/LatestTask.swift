/// 앞선 작업을 취소하고 끝나기를 기다린 뒤 새 작업을 한다. 두 작업이 섞이지 않는다.
@MainActor
public final class LatestTask {
    private var task: Task<Void, Never>?

    public init() {}

    public func run(_ work: @escaping @MainActor () async -> Void) {
        let previous = task
        previous?.cancel()
        task = Task {
            await previous?.value
            if !Task.isCancelled { await work() }
        }
    }

    public func finish() async { await task?.value }
}
