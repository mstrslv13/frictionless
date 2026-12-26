import AppKit
import FrictionlessCore

/// Owns the sampling loop, the history and the preferences. Everything on screen reads from here.
@MainActor
final class Monitor {
    private(set) var latest: Snapshot?
    private(set) var history = History()
    private(set) var prefs: Prefs
    let notifier = Notifier()

    private var observers: [() -> Void] = []
    private let sampler = Sampler()
    private var loop: Task<Void, Never>?
    private var alerts = AlertEngine()
    private let defaults = UserDefaults.standard
    private var stored: [String: Any] { defaults.dictionaryRepresentation() }

    init() {
        prefs = Prefs(stored: UserDefaults.standard.dictionaryRepresentation())
        save()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.start() }
        }
    }

    func observe(_ handler: @escaping () -> Void) { observers.append(handler) }
    private func publish() { observers.forEach { $0() } }

    /// Restarts from fresh counters, so time spent asleep or stopped never appears as a spike.
    func start() {
        loop?.cancel()
        let interval = prefs.sampleInterval
        loop = Task { [weak self, sampler] in
            await sampler.rebase()
            let clock = ContinuousClock()
            var next = clock.now
            // Rates need two readings, so take the second one soon instead of leaving the screen empty.
            var step = min(interval, 0.5)
            while !Task.isCancelled {
                let snapshot = await sampler.sample()
                guard !Task.isCancelled, let self else { return }
                self.ingest(snapshot)
                next += .seconds(step)
                step = interval
                // Fell behind (a busy Mac, a debugger): skip ahead instead of sampling in a burst.
                if next < clock.now { next = clock.now + .seconds(interval) }
                try? await clock.sleep(until: next, tolerance: .milliseconds(Int(interval * 50)))
            }
        }
    }

    func stop() { loop?.cancel(); loop = nil }

    private func ingest(_ snapshot: Snapshot) {
        latest = snapshot
        history.append(snapshot)
        for alert in alerts.evaluate(snapshot, prefs: prefs) { notifier.post(alert) }
        publish()
    }

    func edit(_ change: (inout Prefs) -> Void) {
        let old = prefs
        change(&prefs)
        guard prefs != old else { return }
        save()
        if prefs.sampleInterval != old.sampleInterval { start() }
        if prefs.alerts, !old.alerts { notifier.requestPermission { [weak self] in self?.publish() } }
        publish()
    }

    private func save() { for (key, value) in prefs.stored { defaults.set(value, forKey: key) } }
}
