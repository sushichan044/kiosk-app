@MainActor
final class ReloadScheduler {
    private var task: Task<Void, Never>?
    private(set) var deadline: ContinuousClock.Instant?
    private(set) var isRetrying = false

    deinit { task?.cancel() }

    func cancel() {
        task?.cancel()
        task = nil
        deadline = nil
        isRetrying = false
    }

    func schedule(after seconds: Int, reload: @escaping @MainActor () -> Void) {
        schedule(at: .now + .seconds(seconds), reload: reload)
    }

    func retry(reload: @escaping @MainActor () -> Void) {
        let retryAt = ContinuousClock.now + .seconds(5)
        // Repeated failures must never push an earlier reload back.
        if let deadline, deadline <= retryAt { return }
        schedule(at: retryAt, reload: reload)
        isRetrying = true
    }

    private func schedule(at date: ContinuousClock.Instant, reload: @escaping @MainActor () -> Void) {
        cancel()
        deadline = date
        task = Task { [weak self] in
            do {
                try await Task.sleep(until: date, clock: .continuous)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            self.task = nil
            self.deadline = nil
            self.isRetrying = false
            reload()
        }
    }
}
