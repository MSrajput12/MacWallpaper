import SwiftUI
import AppKit

struct WallpaperInfoPanel: View {
    let item: WallpaperItem
    @EnvironmentObject private var library: LibraryStore
    @State private var name = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            TextField("Name", text: $name, onCommit: {
                let t = name.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { library.update(item.id) { $0.name = t } }
            })
            .textFieldStyle(.roundedBorder).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                row("Type", item.kind == .video ? "Live wallpaper (video)" : "Static image")
                row("Format", item.formatLabel + (item.codec.map { " · \($0)" } ?? ""))
                row("Resolution", item.resolutionLabel)
                if item.kind == .video {
                    row("Duration", item.durationLabel)
                    if let f = item.frameRate { row("Frame rate", String(format: "%.0f fps", f)) }
                    row("Audio", item.hasAudio == true ? "Yes" : "None")
                }
                row("File size", item.fileSizeLabel)
                row("Added", item.addedAt.formatted(date: .abbreviated, time: .omitted))
                if let c = item.category { row("Category", c) }
                row("Used", "\(item.useCount) time\(item.useCount == 1 ? "" : "s")")
                let cols = library.collections(containing: item.id).map(\.name)
                if !cols.isEmpty { row("Collections", cols.joined(separator: ", ")) }
            }
            .font(.callout)
            if library.isMissing(item.id) {
                Label("The stored file is missing.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            PaletteSection(item: item)
        }
        .onAppear { name = item.name }
        .onChange(of: item.id) { _ in name = item.name }
    }

    private func row(_ k: String, _ v: String) -> some View {
        GridRow { Text(k).foregroundStyle(.secondary); Text(v).textSelection(.enabled) }
    }
}

struct PaletteSection: View {
    let item: WallpaperItem
    @EnvironmentObject private var library: LibraryStore
    @State private var manual = Color.accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Colors").font(.headline)
            if let p = item.palette {
                HStack(spacing: 8) {
                    swatch("Dominant", p.dominant); swatch("Secondary", p.secondary)
                    swatch("Accent", p.effectiveAccent); swatch("Background", p.background)
                }
                HStack(spacing: 4) { ForEach(Array(p.swatches.enumerated()), id: \.offset) { _, s in
                    RoundedRectangle(cornerRadius: 4).fill(s.color).frame(height: 14)
                } }
                HStack {
                    ColorPicker("Custom accent", selection: $manual, supportsOpacity: false)
                        .onChange(of: manual) { c in
                            library.update(item.id) { $0.palette?.manualAccent = ColorSwatch(nsColor: NSColor(c)) }
                        }
                    if p.manualAccent != nil {
                        Button("Reset") { library.update(item.id) { $0.palette?.manualAccent = nil } }
                    }
                }
                ForEach(ColorExtractor.suggestions(for: p)) { s in
                    HStack(spacing: 6) {
                        Text(s.name).font(.caption).frame(width: 92, alignment: .leading)
                        ForEach(Array(s.swatches.enumerated()), id: \.offset) { _, c in
                            Circle().fill(c.color).frame(width: 18, height: 18)
                                .onTapGesture { library.update(item.id) { $0.palette?.manualAccent = c } }
                        }
                    }
                }
                Text("Tap a suggested swatch to use it as this wallpaper’s accent color.").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Colors have not been analyzed yet.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .onAppear { if let a = item.palette?.effectiveAccent { manual = a.color } }
    }

    private func swatch(_ title: String, _ s: ColorSwatch) -> some View {
        VStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 8).fill(s.color).frame(height: 34)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
            Text(s.hex).font(.caption2.monospaced()).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
}
