import SwiftUI
import AppKit

/// In-app preview of the real saver view, reading content from `contentDirectory`
/// (use `ScreenSaverManager.previewContentDirectory`). Change `reloadToken` to force a reload after a sync.
struct MacWallpaperSaverPreview: NSViewRepresentable {
    var contentDirectory: URL
    var reloadToken: Int = 0

    final class Coordinator {
        var lastToken: Int
        init(token: Int) { lastToken = token }
    }

    func makeCoordinator() -> Coordinator { Coordinator(token: reloadToken) }

    func makeNSView(context: Context) -> NSView {
        let frame = NSRect(x: 0, y: 0, width: 480, height: 300)
        guard let view = MacWallpaperSaverView.makePreview(frame: frame, contentDirectory: contentDirectory) else {
            return NSView(frame: frame)
        }
        view.autoresizingMask = [.width, .height]
        view.startAnimation()
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let saver = nsView as? MacWallpaperSaverView else { return }
        if saver.contentDirectory != contentDirectory || context.coordinator.lastToken != reloadToken {
            context.coordinator.lastToken = reloadToken
            saver.contentDirectory = contentDirectory
            saver.reloadContent()
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        (nsView as? MacWallpaperSaverView)?.stopAnimation()
    }
}
