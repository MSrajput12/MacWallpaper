import SwiftUI

struct SettingsView: View {
    @State private var tab = 0
    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("General").tag(0); Text("Appearance").tag(1); Text("Live Wallpaper").tag(2)
                Text("Performance").tag(3); Text("Storage").tag(4); Text("About").tag(5)
            }.pickerStyle(.segmented).labelsHidden().padding(16)
            Divider()
            Group {
                switch tab {
                case 0: GeneralSettings()
                case 1: AppearanceSettings()
                case 2: LiveSettings()
                case 3: PerformanceView()
                case 4: StorageSettings()
                default: AboutView()
                }
            }
        }
    }
}

private func binding<T>(_ sm: SettingsManager, _ kp: WritableKeyPath<AppSettings, T>) -> Binding<T> {
    Binding(get: { sm.settings[keyPath: kp] }, set: { v in sm.update { $0[keyPath: kp] = v } })
}

private struct GeneralSettings: View {
    @EnvironmentObject private var sm: SettingsManager
    @EnvironmentObject private var startup: StartupManager
    @State private var error: String?
    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Launch MacWallpaper at login", isOn: Binding(get: { startup.isEnabled }, set: { on in
                    do { try startup.setEnabled(on); error = nil } catch { self.error = error.localizedDescription }
                }))
                Text(startup.explanation).font(.caption).foregroundStyle(.secondary)
                if startup.requiresApproval { Button("Open Login Items Settings…") { startup.openLoginItemsSettings() } }
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
                Toggle("Restore the last wallpaper when the app starts", isOn: binding(sm, \.restoreLastWallpaper))
                Toggle("Start live wallpaper automatically", isOn: binding(sm, \.startLiveWallpaperAutomatically))
                Toggle("Show the window when launching manually", isOn: binding(sm, \.showWindowAtLaunch))
                Toggle("Keep still wallpaper on the desktop when quitting", isOn: binding(sm, \.commitStillWallpaperOnQuit))
            }
            Section("Defaults for new wallpapers") {
                Picker("Scaling", selection: binding(sm, \.defaultScaling)) { ForEach(ScalingMode.allCases) { Text($0.title).tag($0) } }
            }
            Section {
                Button("Reset All Settings to Defaults") { sm.resetToDefaults() }
            }
        }.formStyle(.grouped)
        .onAppear { startup.refresh() }
    }
}

private struct AppearanceSettings: View {
    @EnvironmentObject private var sm: SettingsManager
    var body: some View {
        Form {
            Picker("Appearance", selection: binding(sm, \.appearance)) { ForEach(AppearanceMode.allCases) { Text($0.title).tag($0) } }
            Picker("Accent colour", selection: binding(sm, \.accentChoice)) { ForEach(AccentChoice.allCases) { Text($0.title).tag($0) } }
            if sm.settings.accentChoice == .custom {
                ColorPicker("Custom accent", selection: Binding(
                    get: { ColorSwatch(hex: sm.settings.customAccentHex)?.color ?? .accentColor },
                    set: { c in sm.update { $0.customAccentHex = ColorSwatch(nsColor: NSColor(c)).hex } }))
            }
            Toggle("Use wallpaper colours in the app", isOn: binding(sm, \.useWallpaperColorsInApp))
        }.formStyle(.grouped)
    }
}

private struct LiveSettings: View {
    @EnvironmentObject private var sm: SettingsManager
    var body: some View {
        Form {
            Toggle("Loop video seamlessly", isOn: binding(sm, \.loopPlayback))
            LabeledSlider(title: "Default speed", value: binding(sm, \.defaultPlaybackSpeed), range: 0.25...2) { String(format: "%.2f×", $0) }
            LabeledSlider(title: "Default blur", value: binding(sm, \.defaultBlur), range: 0...1) { "\(Int($0 * 100))%" }
            Toggle("Enable gentle motion by default (Ken Burns)", isOn: binding(sm, \.defaultMotionEnabled))
            Picker("Playback quality", selection: binding(sm, \.playbackQuality)) { ForEach(PlaybackQuality.allCases) { Text($0.title).tag($0) } }
            Stepper("Visual duplicate sensitivity: \(sm.settings.visualDuplicateThreshold)", value: binding(sm, \.visualDuplicateThreshold), in: 0...16)
            Text("Lower = only very similar images are flagged as visual duplicates.").font(.caption).foregroundStyle(.secondary)
        }.formStyle(.grouped)
    }
}

private struct StorageSettings: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var thumbnails: ThumbnailCache
    @State private var used: Int64 = 0
    @State private var thumbs: Int64 = 0
    @State private var message: String?
    var body: some View {
        Form {
            Section("Local storage") {
                LabeledContent("Library folder", value: library.paths.root.path)
                LabeledContent("Total used", value: ByteCountFormatter.string(fromByteCount: used, countStyle: .file))
                LabeledContent("Thumbnail cache", value: ByteCountFormatter.string(fromByteCount: thumbs, countStyle: .file))
                HStack {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([library.paths.root]) }
                    Button("Clear Thumbnail Cache") {
                        do { try thumbnails.clearDiskCache(); message = "Thumbnail cache cleared." } catch { message = error.localizedDescription }
                        measure()
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                Text("Everything is stored on this Mac. MacWallpaper makes no network connections and collects no analytics.").font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).onAppear(perform: measure)
    }
    private func measure() {
        let p = library.paths
        Task.detached { let u = p.usedStorage(); await MainActor.run { used = u } }
        thumbs = thumbnails.diskUsage()
    }
}

struct AboutView: View {
    private var version: String {
        let i = Bundle.main.infoDictionary
        return "Version \(i?["CFBundleShortVersionString"] as? String ?? "1.0") (\(i?["CFBundleVersion"] as? String ?? "1"))"
    }
    var body: some View {
        VStack(spacing: 12) {
            Image("AppLogo").resizable().scaledToFit().frame(width: 128, height: 128)
            Text("MacWallpaper").font(.largeTitle.weight(.semibold))
            Text(version).foregroundStyle(.secondary)
            Text("Live, dynamic and still wallpapers for macOS.\nAll processing happens on your Mac. No accounts, no cloud, no analytics.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Text("Rebuilt from the earlier MaRKLiveWallpaper project.").font(.caption).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(32)
    }
}
