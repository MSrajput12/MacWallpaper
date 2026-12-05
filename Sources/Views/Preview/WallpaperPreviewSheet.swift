import SwiftUI
import AppKit

struct WallpaperPreviewSheet: View {
    let itemID: UUID

    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var displays: DisplayManager
    @EnvironmentObject private var router: AppRouter
    @Environment(\.dismiss) private var dismiss

    @StateObject private var controller = SurfaceController()
    @State private var effects = EffectSettings()
    @State private var loaded = false
    @State private var target: DisplayTarget = .all
    @State private var zoom: Double = 1
    @State private var removing = false
    @State private var applied = false

    var body: some View {
        Group {
            if let item = library.item(itemID) {
                content(item)
            } else {
                EmptyStateView(symbol: "questionmark.square.dashed", title: "Wallpaper not found", message: "It may have been removed.")
                    .frame(width: 480, height: 320)
            }
        }
        .onAppear {
            guard !loaded, let item = library.item(itemID) else { return }
            effects = item.savedEffects ?? settings.settings.defaultEffects
            loaded = true
        }
    }

    private func content(_ item: WallpaperItem) -> some View {
        let accent = settings.settings.useWallpaperColorsInApp ? Theme.accent(for: item) : nil
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).help("Close (Esc)").keyboardShortcut(.cancelAction)
                Text(item.name).font(.headline).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            HStack(spacing: 0) {
                VStack(spacing: 10) {
                    previewArea(item)
                    controls(item)
                }
                .padding(16)
                .frame(minWidth: 500, maxWidth: .infinity)
                .background(item.palette.map { $0.background.color.opacity(0.18) } ?? Color.clear)
                Divider()
                sidebar(item)
                    .frame(width: 340)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(minWidth: 940, idealWidth: 1060, minHeight: 640, idealHeight: 720)
        .tint(accent)
        .sheet(isPresented: $removing) { DeleteWallpaperSheet(ids: [item.id]) }
        .onChange(of: library.item(itemID) == nil) { gone in if gone { dismiss() } }
    }

    // MARK: Preview

    private func previewArea(_ item: WallpaperItem) -> some View {
        ZStack {
            Color.black.opacity(0.9)
            if library.isMissing(item.id) {
                EmptyStateView(symbol: "exclamationmark.triangle", title: "File missing",
                               message: "The stored copy of this wallpaper cannot be found. Locate it or remove it from the library.",
                               actionTitle: "Locate File…") { locate(item) }
            } else {
                WallpaperSurface(item: item, effects: effects, controller: controller, autoplay: true, pointerParallax: true)
                    .scaleEffect(item.kind == .image ? zoom : 1)
            }
        }
        .aspectRatio(16.0 / 10.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func controls(_ item: WallpaperItem) -> some View {
        if item.kind == .video {
            HStack(spacing: 12) {
                Button { controller.toggle() } label: { Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill").frame(width: 22) }
                    .buttonStyle(.borderedProminent)
                Text(time(controller.currentTime)).font(.caption.monospacedDigit())
                Slider(value: Binding(get: { controller.currentTime }, set: { controller.seek(to: $0) }),
                       in: 0...max(controller.duration, 0.1))
                Text(time(controller.duration)).font(.caption.monospacedDigit())
                Button { fullScreen(item) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Full-Screen Preview")
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "minus.magnifyingglass")
                Slider(value: $zoom, in: 1...3)
                Image(systemName: "plus.magnifyingglass")
                Button("Fit") { zoom = 1; effects.scaling = .fit }
                Button("Fill") { zoom = 1; effects.scaling = .fill }
                Button { fullScreen(item) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Full-Screen Preview")
            }
        }
    }

    // MARK: Sidebar

    private func sidebar(_ item: WallpaperItem) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    WallpaperInfoPanel(item: item)
                    Divider()
                    EffectsPanel(effects: $effects, item: item)
                }
                .padding(16)
                .frame(width: 340, alignment: .leading)
            }
            .frame(width: 340)
            .clipped()
            Divider()
            VStack(spacing: 10) {
                if displays.displays.count > 1 {
                    Picker("Apply to", selection: $target) {
                        Text("All Displays").tag(DisplayTarget.all)
                        ForEach(displays.displays) { d in Text(d.name).tag(DisplayTarget.display(d.id)) }
                    }
                }
                Button { apply(item) } label: {
                    Label(applied ? "Applied" : "Apply Wallpaper", systemImage: applied ? "checkmark.circle.fill" : "sparkles.tv")
                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                .disabled(library.isMissing(item.id))
                .keyboardShortcut(.defaultAction)
                HStack {
                    Button { library.toggleFavorite(item.id) } label: {
                        Image(systemName: item.isFavorite ? "heart.fill" : "heart").foregroundStyle(item.isFavorite ? .pink : .primary)
                    }.help("Favorite")
                    Menu {
                        ForEach(library.collections) { c in Button(c.name) { library.add(itemIDs: [item.id], toCollection: c.id) } }
                        Button("New Collection") { library.createCollection(name: item.name, itemIDs: [item.id]) }
                    } label: { Image(systemName: "rectangle.stack.badge.plus") }.menuStyle(.borderlessButton).fixedSize().help("Add to Collection")
                    Button { dismiss(); router.edit(item.id) } label: { Image(systemName: "slider.horizontal.3") }.help("Edit")
                    Button { dismiss(); router.showDesktopPreview(item.id) } label: { Image(systemName: "menubar.dock.rectangle") }.help("Desktop Preview")
                    Button { NSWorkspace.shared.activateFileViewerSelecting([library.url(for: item)]) } label: { Image(systemName: "folder") }.help("Show in Finder")
                    Button { removing = true } label: { Image(systemName: "trash") }.help("Remove…")
                    Spacer()
                    Button("Done") { dismiss() }
                }
                .buttonStyle(.borderless)
            }
            .padding(16)
        }
    }

    // MARK: Actions

    private func apply(_ item: WallpaperItem) {
        library.update(item.id) { $0.savedEffects = effects }
        coordinator.apply(itemID: item.id, effects: effects, target: target)
        applied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { applied = false }
    }

    private func locate(_ item: WallpaperItem) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.message = "Choose the file for “\(item.name)”"
        if panel.runModal() == .OK, let u = panel.url { try? library.relink(item.id, to: u) }
    }

    private func fullScreen(_ item: WallpaperItem) {
        FullScreenPreview.show(item: item, effects: effects, env: env)
    }

    private func time(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let i = Int(s); return String(format: "%d:%02d", i / 60, i % 60)
    }
}

// MARK: - Full-screen preview window

final class FullScreenPreviewWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }
    override func keyDown(with event: NSEvent) { if event.keyCode == 53 { close() } else { super.keyDown(with: event) } }
}

@MainActor
enum FullScreenPreview {
    private static var window: FullScreenPreviewWindow?

    static func show(item: WallpaperItem, effects: EffectSettings, env: AppEnvironment) {
        window?.close()
        guard let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { return }
        let w = FullScreenPreviewWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false, screen: screen)
        w.level = .screenSaver
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        let root = ZStack(alignment: .topTrailing) {
            WallpaperSurface(item: item, effects: effects, controller: nil, autoplay: true, pointerParallax: true)
            Text("Press Esc to close").font(.caption).padding(8).background(.ultraThinMaterial, in: Capsule()).padding(16)
        }
        .withAppEnvironment(env)
        w.contentView = NSHostingView(rootView: root)
        w.makeKeyAndOrderFront(nil)
        window = w
    }
}
