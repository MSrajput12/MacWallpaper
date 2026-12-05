import SwiftUI
import AVKit

struct EditorView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: AppRouter
    @State private var itemID: UUID?
    @State private var picking = false

    var body: some View {
        Group {
            if let id = itemID ?? router.editorItemID, let item = library.item(id) {
                VStack(spacing: 0) {
                    HStack {
                        Text("Editor").font(.title2.weight(.semibold))
                        Text(item.name).foregroundStyle(.secondary)
                        Spacer()
                        Button("Choose Another…") { picking = true }
                    }
                    .padding(16)
                    Divider()
                    if item.kind == .image { ImageEditorPane(item: item).id(item.id) } else { VideoEditorPane(item: item).id(item.id) }
                }
            } else {
                EmptyStateView(symbol: "slider.horizontal.3", title: "Choose a wallpaper to edit",
                               message: "Edits are non-destructive. Your original is never changed – the result is saved as a new wallpaper.",
                               actionTitle: "Choose Wallpaper…") { picking = true }
            }
        }
        .sheet(isPresented: $picking) {
            WallpaperPickerSheet(title: "Edit which wallpaper?", allowsMultiple: false) { ids in itemID = ids.first; router.editorItemID = ids.first }
        }
        .onAppear { if itemID == nil { itemID = router.editorItemID } }
        .onChange(of: router.editorItemID) { v in if let v { itemID = v } }
    }
}

// MARK: - Image

private struct ImageEditorPane: View {
    let item: WallpaperItem
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var importer: ImportManager
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator

    @State private var recipe = EditRecipe()
    @State private var source: CGImage?
    @State private var preview: NSImage?
    @State private var aspect = "Original"
    @State private var zoom = 1.0
    @State private var cx = 0.5
    @State private var cy = 0.5
    @State private var insets = [0.0, 0.0, 0.0, 0.0]   // free crop: left, top, right, bottom
    @State private var format: ImageEditorEngine.ExportFormat = .jpeg
    @State private var exporting = false
    @State private var message: String?
    @State private var savedID: UUID?
    @State private var renderTask: Task<Void, Never>?

    private let aspects: [(String, Double?)] = [("Original", nil), ("Free", nil), ("16:9", 16.0 / 9), ("16:10", 1.6), ("21:9", 21.0 / 9), ("4:3", 4.0 / 3), ("1:1", 1)]

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                Color.black.opacity(0.85)
                if let preview { Image(nsImage: preview).resizable().aspectRatio(contentMode: .fit).padding(12) }
                else { ProgressView() }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Transform").font(.headline)
                    HStack {
                        Button { recipe.rotationQuarterTurns = (recipe.rotationQuarterTurns + 3) % 4 } label: { Label("Rotate Left", systemImage: "rotate.left") }
                        Button { recipe.rotationQuarterTurns = (recipe.rotationQuarterTurns + 1) % 4 } label: { Label("Rotate Right", systemImage: "rotate.right") }
                    }
                    HStack {
                        Toggle("Flip Horizontal", isOn: $recipe.flipHorizontal)
                        Toggle("Flip Vertical", isOn: $recipe.flipVertical)
                    }
                    Text("Crop & Aspect Ratio").font(.headline)
                    Picker("Aspect", selection: $aspect) { ForEach(aspects, id: \.0) { Text($0.0).tag($0.0) } }
                    if aspect == "Free" {
                        LabeledSlider(title: "Left", value: $insets[0], range: 0...0.45) { "\(Int($0 * 100))%" }
                        LabeledSlider(title: "Top", value: $insets[1], range: 0...0.45) { "\(Int($0 * 100))%" }
                        LabeledSlider(title: "Right", value: $insets[2], range: 0...0.45) { "\(Int($0 * 100))%" }
                        LabeledSlider(title: "Bottom", value: $insets[3], range: 0...0.45) { "\(Int($0 * 100))%" }
                    } else if aspect != "Original" {
                        LabeledSlider(title: "Zoom", value: $zoom, range: 1...4) { String(format: "%.1f×", $0) }
                        LabeledSlider(title: "Horizontal position", value: $cx, range: 0...1) { "\(Int($0 * 100))%" }
                        LabeledSlider(title: "Vertical position", value: $cy, range: 0...1) { "\(Int($0 * 100))%" }
                    }
                    Text("Adjustments").font(.headline)
                    LabeledSlider(title: "Brightness", value: $recipe.brightness, range: -0.5...0.5) { String(format: "%+.0f%%", $0 * 100) }
                    LabeledSlider(title: "Contrast", value: $recipe.contrast, range: 0.5...1.5) { String(format: "%.0f%%", $0 * 100) }
                    LabeledSlider(title: "Saturation", value: $recipe.saturation, range: 0...2) { String(format: "%.0f%%", $0 * 100) }
                    LabeledSlider(title: "Blur", value: $recipe.blur, range: 0...1) { "\(Int($0 * 100))%" }
                    Button("Reset All") { recipe = EditRecipe(); aspect = "Original"; zoom = 1; cx = 0.5; cy = 0.5; insets = [0, 0, 0, 0] }
                    Divider()
                    Text("Save").font(.headline)
                    Picker("Format", selection: $format) { ForEach(ImageEditorEngine.ExportFormat.allCases) { Text($0.rawValue.uppercased()).tag($0) } }.pickerStyle(.segmented)
                    Button { export() } label: { Label(exporting ? "Saving…" : "Save as New Wallpaper", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).controlSize(.large).disabled(exporting || source == nil)
                    if exporting { ProgressView().controlSize(.small) }
                    if let m = message { Text(m).font(.callout).foregroundStyle(savedID == nil ? .orange : .green) }
                    if let id = savedID {
                        HStack {
                            Button("Preview") { router.preview(id) }
                            Button("Apply") { coordinator.apply(itemID: id) }
                        }
                    }
                    Text("Your original file is never modified.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .frame(width: 330)
        }
        .task {
            let url = library.url(for: item)
            source = await Task.detached(priority: .userInitiated) { ImageLoader.cgImage(at: url) }.value
            if let r = item.editRecipe { recipe = r }
            refresh()
        }
        .onChange(of: recipe) { _ in refresh() }
        .onChange(of: aspect) { _ in refresh() }
        .onChange(of: zoom) { _ in refresh() }
        .onChange(of: cx) { _ in refresh() }
        .onChange(of: cy) { _ in refresh() }
        .onChange(of: insets) { _ in refresh() }
    }

    /// Crop rect in the coordinate space of the transformed (rotated/flipped) image.
    private func currentCrop(size: CGSize) -> CGRect? {
        if aspect == "Original" { return nil }
        if aspect == "Free" { return CGRect(x: insets[0], y: insets[1], width: max(0.05, 1 - insets[0] - insets[2]), height: max(0.05, 1 - insets[1] - insets[3])) }
        guard let a = aspects.first(where: { $0.0 == aspect })?.1 else { return nil }
        let turns = ((recipe.rotationQuarterTurns % 4) + 4) % 4
        let w = turns % 2 == 0 ? size.width : size.height, h = turns % 2 == 0 ? size.height : size.width
        return ImageEditorEngine.cropRect(aspect: a, imageAspect: Double(w / h), zoom: zoom, centerX: cx, centerY: cy)
    }

    private func refresh() {
        guard let src = source else { return }
        var r = recipe
        r.cropRect = currentCrop(size: CGSize(width: src.width, height: src.height))
        r.aspectPreset = aspect
        renderTask?.cancel()
        renderTask = Task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            if Task.isCancelled { return }
            let ns: NSImage? = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                // Preview at reduced size for speed.
                let scale = 1600.0 / Double(max(src.width, src.height))
                var small = src
                if scale < 1, let ctx = CGContext(data: nil, width: Int(Double(src.width) * scale), height: Int(Double(src.height) * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                    ctx.interpolationQuality = .high
                    ctx.draw(src, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
                    if let d = ctx.makeImage() { small = d }
                }
                guard let out = ImageEditorEngine.render(source: small, recipe: r) else { return nil }
                return NSImage(cgImage: out, size: .zero)
            }.value
            if !Task.isCancelled { preview = ns }
        }
    }

    private func export() {
        guard let src = source else { return }
        exporting = true; message = nil; savedID = nil
        var r = recipe
        r.cropRect = currentCrop(size: CGSize(width: src.width, height: src.height))
        r.aspectPreset = aspect
        let recipeCopy = r, fmt = format
        let dir = library.paths.edits
        let name = item.name + " (edited)"
        Task {
            do {
                let url = dir.appendingPathComponent("\(UUID().uuidString).\(fmt.ext)")
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try await Task.detached(priority: .userInitiated) {
                    guard let out = ImageEditorEngine.render(source: src, recipe: recipeCopy) else {
                        throw NSError(domain: "MacWallpaper", code: 3, userInfo: [NSLocalizedDescriptionKey: "The edit could not be rendered."])
                    }
                    try ImageEditorEngine.write(out, to: url, format: fmt)
                }.value
                let newItem = try await importer.registerGeneratedFile(at: url, name: name, derivedFrom: item.id, recipe: recipeCopy)
                savedID = newItem.id
                message = "Saved as a new wallpaper: “\(newItem.name)”."
            } catch { message = error.localizedDescription }
            exporting = false
        }
    }
}

// MARK: - Video

private struct VideoEditorPane: View {
    let item: WallpaperItem
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var importer: ImportManager
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator

    @StateObject private var job = VideoExportJob()
    @State private var player: AVPlayer?
    @State private var recipe = EditRecipe()
    @State private var duration = 1.0
    @State private var start = 0.0
    @State private var end = 1.0
    @State private var preset: VideoExportPreset = .hevc1080
    @State private var message: String?
    @State private var savedID: UUID?

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if let player { VideoPlayer(player: player) } else { ProgressView() }
            }
            .background(Color.black)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Trim").font(.headline)
                    LabeledSlider(title: "Start", value: $start, range: 0...max(duration, 0.2)) { time($0) }
                        .onChange(of: start) { v in if v > end - 0.2 { start = max(0, end - 0.2) }; seek(start) }
                    LabeledSlider(title: "End", value: $end, range: 0...max(duration, 0.2)) { time($0) }
                        .onChange(of: end) { v in if v < start + 0.2 { end = min(duration, start + 0.2) }; seek(end) }
                    Text("Length after trim: \(time((end - start) / recipe.speed))").font(.caption).foregroundStyle(.secondary)
                    Text("Speed").font(.headline)
                    LabeledSlider(title: "Playback speed", value: $recipe.speed, range: 0.25...2) { String(format: "%.2f×", $0) }
                        .onChange(of: recipe.speed) { v in if player?.rate ?? 0 > 0 { player?.rate = Float(v) } }
                    Toggle("Mute audio", isOn: $recipe.muted)
                    Button("Preview Trimmed Range") { playRange() }
                    Divider()
                    Text("File").font(.headline)
                    Text("\(item.formatLabel) · \(item.codec ?? "—") · \(item.resolutionLabel) · \(item.frameRate.map { String(format: "%.0f fps", $0) } ?? "— fps") · \(item.fileSizeLabel)")
                        .font(.caption).foregroundStyle(.secondary)
                    Picker("Export", selection: $preset) { ForEach(VideoExportPreset.allCases) { Text($0.title).tag($0) } }
                    if job.isRunning {
                        ProgressView(value: job.progress) { Text("Exporting… \(Int(job.progress * 100))%") }
                        Button("Cancel Export") { job.cancel() }
                    } else {
                        Button { export() } label: { Label("Export Optimized Copy", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).controlSize(.large)
                    }
                    if let m = message { Text(m).font(.callout).foregroundStyle(savedID == nil ? .orange : .green) }
                    if let id = savedID { HStack { Button("Preview") { router.preview(id) }; Button("Apply") { coordinator.apply(itemID: id) } } }
                    Text("Your original video is never modified.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .frame(width: 340)
        }
        .task {
            let p = AVPlayer(url: library.url(for: item))
            p.isMuted = recipe.muted
            player = p
            if let d = try? await p.currentItem?.asset.load(.duration), d.isNumeric { duration = d.seconds; end = d.seconds }
        }
        .onChange(of: recipe.muted) { v in player?.isMuted = v }
        .onDisappear { player?.pause(); player = nil }
    }

    private func seek(_ t: Double) { player?.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }

    private func playRange() {
        guard let p = player else { return }
        seek(start)
        p.currentItem?.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 600)
        p.defaultRate = Float(recipe.speed); p.rate = Float(recipe.speed)
    }

    private func export() {
        var r = recipe
        r.trimStart = start; r.trimEnd = end
        let src = library.url(for: item)
        let out = library.paths.edits.appendingPathComponent("\(UUID().uuidString).\(preset.ext)")
        let name = item.name + " (edited)"
        let recipeCopy = r
        message = nil; savedID = nil
        Task {
            do {
                try FileManager.default.createDirectory(at: library.paths.edits, withIntermediateDirectories: true)
                try await job.run(source: src, recipe: recipeCopy, preset: preset, output: out)
                let newItem = try await importer.registerGeneratedFile(at: out, name: name, derivedFrom: item.id, recipe: recipeCopy)
                savedID = newItem.id
                message = "Saved as a new wallpaper: “\(newItem.name)”."
            } catch { message = error.localizedDescription; try? FileManager.default.removeItem(at: out) }
        }
    }

    private func time(_ s: Double) -> String { let i = Int(max(0, s)); return String(format: "%d:%02d", i / 60, i % 60) }
}
