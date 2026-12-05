import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var launchedAtLogin = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Launch-at-login arrives as an "open application" Apple event flagged as a login item.
        if let ev = NSAppleEventManager.shared().currentAppleEvent,
           ev.eventID == 0x6F617070,
           ev.paramDescriptor(forKeyword: 0x70726474)?.enumCodeValue == 0x6C676974 {
            launchedAtLogin = true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            guard let env = AppEnvironment.shared else { return }
            env.start()
            let hide = self.launchedAtLogin || !env.settings.settings.showWindowAtLaunch
            if hide { self.hideMainWindows() }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.updateActivationPolicy() }
        }
    }

    @MainActor
    private func hideMainWindows() {
        for w in NSApp.windows where w.styleMask.contains(.titled) { w.close() }
        NSApp.setActivationPolicy(.accessory)
    }

    @MainActor
    private func updateActivationPolicy() {
        let hasWindow = NSApp.windows.contains { $0.styleMask.contains(.titled) && $0.isVisible }
        NSApp.setActivationPolicy(hasWindow ? .regular : .accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        }
        return true
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in
            for u in urls { _ = AppEnvironment.shared?.profiles.handle(url: u) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let env = AppEnvironment.shared else { return .terminateNow }
        Task { @MainActor in
            await env.shutdown()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
