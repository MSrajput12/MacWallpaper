import Foundation
import AppKit

/// Forwards NSWorkspace sleep/wake/session notifications to closures. Callbacks run on the main queue.
final class SleepWakeManager {
    var onWillSleep: (() -> Void)?
    var onDidWake: (() -> Void)?
    var onScreensDidSleep: (() -> Void)?
    var onScreensDidWake: (() -> Void)?
    var onSessionResignActive: (() -> Void)?
    var onSessionBecomeActive: (() -> Void)?

    private var tokens: [NSObjectProtocol] = []

    init() {}

    deinit { stop() }

    var isRunning: Bool { !tokens.isEmpty }

    func start() {
        guard tokens.isEmpty else { return }
        let nc = NSWorkspace.shared.notificationCenter
        func add(_ name: Notification.Name, _ handler: @escaping (SleepWakeManager) -> (() -> Void)?) {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self = self else { return }
                handler(self)?()
            }
            tokens.append(token)
        }
        add(NSWorkspace.willSleepNotification) { $0.onWillSleep }
        add(NSWorkspace.didWakeNotification) { $0.onDidWake }
        add(NSWorkspace.screensDidSleepNotification) { $0.onScreensDidSleep }
        add(NSWorkspace.screensDidWakeNotification) { $0.onScreensDidWake }
        add(NSWorkspace.sessionDidResignActiveNotification) { $0.onSessionResignActive }
        add(NSWorkspace.sessionDidBecomeActiveNotification) { $0.onSessionBecomeActive }
    }

    func stop() {
        guard !tokens.isEmpty else { return }
        let nc = NSWorkspace.shared.notificationCenter
        for t in tokens { nc.removeObserver(t) }
        tokens.removeAll()
    }
}
