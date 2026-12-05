import Foundation
import AppKit
import CoreGraphics
import Combine

struct DisplayInfo: Identifiable, Hashable {
    var id: String
    var name: String
    var pointSize: CGSize
    var pixelSize: CGSize
    var scale: CGFloat
    var isMain: Bool
    var frame: CGRect

    var resolutionLabel: String {
        "\(Int(pixelSize.width.rounded())) × \(Int(pixelSize.height.rounded()))"
    }

    var aspectRatio: Double {
        pixelSize.height > 0 ? Double(pixelSize.width / pixelSize.height) : 16.0 / 9.0
    }
}

@MainActor
final class DisplayManager: ObservableObject {
    @Published private(set) var displays: [DisplayInfo] = []
    var onConfigurationChange: (() -> Void)?

    private let state: StateStore
    private var observer: NSObjectProtocol?
    private var debounceWork: DispatchWorkItem?

    init(state: StateStore) {
        self.state = state
        displays = Self.currentDisplays()
        recordKnownDisplays()
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.scheduleRefresh() }
        }
    }

    deinit {
        if let observer = observer { NotificationCenter.default.removeObserver(observer) }
        debounceWork?.cancel()
    }

    // MARK: Lookup

    func screen(for id: String) -> NSScreen? {
        NSScreen.screens.first { Self.id(for: $0) == id }
    }

    func info(for id: String) -> DisplayInfo? {
        displays.first { $0.id == id }
    }

    static func id(for screen: NSScreen) -> String {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return "screen-\(Int(screen.frame.origin.x))-\(Int(screen.frame.origin.y))"
        }
        return uuidString(for: CGDirectDisplayID(number.uint32Value))
    }

    private static func uuidString(for displayID: CGDirectDisplayID) -> String {
        if let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
           let str = CFUUIDCreateString(nil, uuid) {
            return str as String
        }
        return "display-\(displayID)"
    }

    // MARK: Refresh

    /// Re-reads the screen list immediately (no debounce) and notifies.
    func refresh() {
        debounceWork?.cancel()
        applyRefresh()
    }

    private func scheduleRefresh() {
        debounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.applyRefresh() }
        }
        debounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func applyRefresh() {
        let new = Self.currentDisplays()
        if new != displays { displays = new }
        recordKnownDisplays()
        onConfigurationChange?()
    }

    private func recordKnownDisplays() {
        let current = displays
        guard !current.isEmpty else { return }
        let now = Date()
        state.mutate { data in
            for d in current {
                data.knownDisplays[d.id] = DisplayRecord(id: d.id, name: d.name, lastSeen: now)
            }
        }
    }

    private static func currentDisplays() -> [DisplayInfo] {
        // The first screen is the one with the menu bar (the primary display).
        let mainID = NSScreen.screens.first.map { id(for: $0) }
        var result: [DisplayInfo] = []
        for screen in NSScreen.screens {
            let scale = screen.backingScaleFactor
            var pixel = CGSize(width: screen.frame.width * scale, height: screen.frame.height * scale)
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                let did = CGDirectDisplayID(number.uint32Value)
                let w = CGDisplayPixelsWide(did), h = CGDisplayPixelsHigh(did)
                if w > 0 && h > 0 {
                    // Pixels-wide reports the current mode size; use backing size when it is larger (HiDPI).
                    pixel = CGSize(width: max(CGFloat(w), pixel.width), height: max(CGFloat(h), pixel.height))
                }
            }
            let sid = id(for: screen)
            result.append(DisplayInfo(id: sid, name: screen.localizedName, pointSize: screen.frame.size,
                                      pixelSize: pixel, scale: scale,
                                      isMain: sid == mainID, frame: screen.frame))
        }
        // Main display first, others keep system order.
        let main = result.filter { $0.isMain }
        let rest = result.filter { !$0.isMain }
        return main + rest
    }
}
