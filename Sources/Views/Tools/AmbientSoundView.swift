import SwiftUI

struct AmbientSoundView: View {
    @EnvironmentObject private var ambient: AmbientSoundManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsManager
    @State private var category = AmbientSound.categories[0]

    var body: some View {
        let a = settings.settings.ambient
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Ambient Sound").font(.title2.weight(.semibold))
                Text("Optional background audio from sound files you add. Off by default. Nothing is downloaded or streamed; files stay on this Mac. Wallpaper video audio is separate.")
                    .font(.callout).foregroundStyle(.secondary)
                Toggle("Play ambient sound", isOn: Binding(get: { a.isEnabled }, set: { ambient.setEnabled($0) })).toggleStyle(.switch)
                LabeledSlider(title: "Volume", value: Binding(get: { a.volume }, set: { ambient.setVolume($0) }), range: 0...1) { "\(Int($0 * 100))%" }
                Toggle("Loop", isOn: Binding(get: { a.loop }, set: { v in settings.update { $0.ambient.loop = v }; ambient.applySettings() }))
                Toggle("Fade in and out", isOn: Binding(get: { a.fadeEnabled }, set: { v in settings.update { $0.ambient.fadeEnabled = v } }))
                HStack {
                    Picker("Add to category", selection: $category) { ForEach(AmbientSound.categories, id: \.self) { Text($0) } }.frame(width: 260)
                    Button { ambient.presentOpenPanel(category: category) } label: { Label("Add Sound Files…", systemImage: "plus") }
                }
                if let e = ambient.lastError { ErrorBanner(message: e) { ambient.lastError = nil } }
                if library.ambientSounds.isEmpty {
                    Text("No sounds yet. Supported: " + AmbientSoundManager.supportedExtensions.joined(separator: ", ")).foregroundStyle(.secondary)
                }
                ForEach(AmbientSound.categories, id: \.self) { cat in
                    let sounds = library.ambientSounds.filter { $0.category == cat }
                    if !sounds.isEmpty {
                        Text(cat).font(.headline)
                        ForEach(sounds) { s in
                            HStack {
                                Image(systemName: a.activeSoundID == s.id ? "speaker.wave.2.fill" : "speaker.wave.1")
                                Text(s.name)
                                if let d = s.duration { Text(String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)).font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                Button(ambient.previewingSoundID == s.id ? "Stop" : "Preview") {
                                    if ambient.previewingSoundID == s.id { ambient.stopPreview() } else { ambient.preview(s.id) }
                                }
                                Button(a.activeSoundID == s.id ? "Selected" : "Use") { ambient.setActive(s.id) }.disabled(a.activeSoundID == s.id)
                                Button(role: .destructive) { library.removeSound(s.id, trashFile: true) } label: { Image(systemName: "trash") }
                            }
                            .padding(8).background(RoundedRectangle(cornerRadius: 8).fill(.regularMaterial))
                        }
                    }
                }
            }
            .padding(Theme.contentPadding)
        }
    }
}
