import Foundation

/// One-shot main run loop timer (common modes, so it also fires while menus are open).
enum SchedulerTimer {
    @MainActor
    static func schedule(at date: Date, _ action: @escaping @MainActor () -> Void) -> Timer {
        let t = Timer(fire: date, interval: 0, repeats: false) { _ in
            Task { @MainActor in action() }
        }
        RunLoop.main.add(t, forMode: .common)
        return t
    }
}
