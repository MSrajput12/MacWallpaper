import SwiftUI
import AppKit

enum Theme {
    static let spacing: CGFloat = 16
    static let cardRadius: CGFloat = 14
    static let tileRadius: CGFloat = 12
    static let sidebarMinWidth: CGFloat = 210
    static let contentPadding: CGFloat = 24

    static var cardBackground: some ShapeStyle { .regularMaterial }

    /// Accent colour for an item when "use wallpaper colours" is on.
    static func accent(for item: WallpaperItem?) -> Color? {
        item?.palette?.effectiveAccent.color
    }
}

extension ColorSwatch {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

extension Color {
    init(_ s: ColorSwatch) { self = s.color }
}

extension NSColor {
    convenience init(_ s: ColorSwatch) {
        self.init(srgbRed: s.r, green: s.g, blue: s.b, alpha: 1)
    }
}

extension ColorSwatch {
    init(nsColor: NSColor) {
        let c = nsColor.usingColorSpace(.sRGB) ?? nsColor
        self.init(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
    }
}

extension Date {
    /// yyyy-MM-dd in the current calendar/time zone.
    var dayKey: String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
