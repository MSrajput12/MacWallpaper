import SwiftUI

struct ScreenSaverSettingsView: View {
    @EnvironmentObject private var saver: ScreenSaverManager
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var library: LibraryStore
    @State private var picking = false

    var body: some View {
        let s = settings.settings.screenSaver
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Screen Saver").font(.title2.weight(.semibold))
                GroupBox("Status") {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(saver.isInstalled ? "Installed" + (saver.installedVersion.map { " (v\($0))" } ?? "") : "Not installed",
                              systemImage: saver.isInstalled ? "checkmark.circle.fill" : "circle.dashed")
                        HStack {
                            Button(saver.isInstalled ? "Reinstall" : "Install Screen Saver") { run { try saver.installSaver() } }
                            Button("Sync Content") { run { try saver.syncContent() } }.disabled(!saver.isInstalled)
                            Button("Uninstall") { run { try saver.uninstallSaver() } }.disabled(!saver.isInstalled)
                            Button("Open Screen Saver Settings") { saver.openScreenSaverSettings() }
                        }
                        if let m = saver.lastMessage { Text(m).font(.callout).foregroundStyle(.green) }
                        if let e = saver.lastError { ErrorBanner(message: e) { saver.lastError = nil } }
                    }.padding(6)
                }
                GroupBox("Wallpapers") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(s.itemIDs.isEmpty ? "None chosen – the screen saver will show a plain black screen." : "\(s.itemIDs.count) selected")
                        ScrollView(.horizontal) {
                            HStack { ForEach(library.items(ids: s.itemIDs)) { ThumbnailView(item: $0).frame(width: 120, height: 75) } }
                        }
                        Button("Choose Wallpapers…") { picking = true }
                    }.padding(6)
                }
                GroupBox("Playback") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Transition", selection: bind(\.transition)) { ForEach(SaverTransition.allCases) { Text($0.title).tag($0) } }
                        Picker("Scaling", selection: bind(\.scaling)) { ForEach(ScalingMode.allCases) { Text($0.title).tag($0) } }
                        LabeledSlider(title: "Change every", value: bind(\.intervalSeconds), range: 5...300) { "\(Int($0)) s" }
                        LabeledSlider(title: "Video speed", value: bind(\.playbackSpeed), range: 0.25...2) { String(format: "%.2f×", $0) }
                        Toggle("Shuffle", isOn: bind(\.shuffle))
                        Toggle("Mute video", isOn: bind(\.muted))
                        Toggle("Different wallpaper on each display", isOn: bind(\.differentOnEachDisplay))
                    }.padding(6)
                }
                ForEach(saver.compatibilityNotes, id: \.self) { Text("• " + $0).font(.caption).foregroundStyle(.secondary) }
            }
            .padding(Theme.contentPadding)
        }
        .onAppear { saver.refreshStatus() }
        .sheet(isPresented: $picking) {
            WallpaperPickerSheet(title: "Screen Saver Wallpapers", preselected: s.itemIDs) { ids in
                settings.update { $0.screenSaver.itemIDs = ids }
                if saver.isInstalled { run { try saver.syncContent() } }
            }
        }
    }

    private func bind<T>(_ kp: WritableKeyPath<ScreenSaverSettings, T>) -> Binding<T> {
        Binding(get: { settings.settings.screenSaver[keyPath: kp] }, set: { v in settings.update { $0.screenSaver[keyPath: kp] = v } })
    }

    private func run(_ work: () throws -> Void) {
        saver.lastError = nil
        do { try work() } catch { saver.lastError = error.localizedDescription }
    }
}
