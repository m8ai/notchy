import Foundation

/// Fasst schnell aufeinanderfolgende Anlässe zusammen: Der erste wirkt sofort, alle weiteren
/// innerhalb von `interval` lösen zusammen nur noch einen Lauf am Ende aus.
/// Beim iCloud-Abgleich meldet EventKit oft viele Änderungen kurz nacheinander.
@MainActor
final class ReloadThrottle {
    private let interval: TimeInterval
    private let action: () -> Void
    private var lastRun = Date.distantPast
    private var pending: Timer?

    init(interval: TimeInterval = 0.5, action: @escaping () -> Void) {
        self.interval = interval
        self.action = action
    }

    func trigger() {
        guard pending == nil else { return }
        let wait = interval - Date().timeIntervalSince(lastRun)
        guard wait > 0 else {
            run()
            return
        }
        let timer = Timer(timeInterval: min(wait, interval), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.run() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pending = timer
    }

    private func run() {
        pending = nil
        lastRun = Date()
        action()
    }
}
