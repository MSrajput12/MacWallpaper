import SwiftUI

struct ProfilesView: View {
    @EnvironmentObject private var profiles: ProfileManager
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var library: LibraryStore
    @State private var newName = ""
    @State private var newSymbol = "person.crop.circle"
    @State private var renaming: WallpaperProfile?
    @State private var renameText = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Focus Profiles").font(.title2.weight(.semibold))
                Text(ProfileManager.focusIntegrationNote).font(.callout).foregroundStyle(.secondary)
                GroupBox("New Profile") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Name (e.g. Work)", text: $newName)
                            Picker("Icon", selection: $newSymbol) {
                                ForEach(WallpaperProfile.suggestedNames, id: \.1) { Label($0.0, systemImage: $0.1).tag($0.1) }
                            }.frame(width: 160)
                            Button("Create from Current Wallpaper") {
                                let p = profiles.createProfile(name: newName, symbol: newSymbol)
                                profiles.captureCurrent(into: p.id); newName = ""
                            }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        Text("A profile remembers the current wallpaper (or playlist / day-night set), per-display choices, effects and ambient sound.").font(.caption).foregroundStyle(.secondary)
                    }.padding(6)
                }
                ForEach(state.data.profiles) { p in
                    HStack {
                        Image(systemName: p.symbol).font(.title2).frame(width: 34)
                        VStack(alignment: .leading) {
                            Text(p.name).font(.headline)
                            Text(describe(p.source)).font(.caption).foregroundStyle(.secondary)
                            Text("URL: macwallpaper://profile/\(p.name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? p.name)")
                                .font(.caption2).foregroundStyle(.tertiary).textSelection(.enabled)
                        }
                        Spacer()
                        if profiles.activeProfileID == p.id { Label("Active", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                        Button("Activate") { profiles.activate(p.id) }.buttonStyle(.borderedProminent)
                        Menu {
                            Button("Update from Current Wallpaper") { profiles.captureCurrent(into: p.id) }
                            Button("Rename…") { renaming = p; renameText = p.name }
                            Divider()
                            Button("Delete", role: .destructive) { profiles.delete(p.id) }
                        } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).frame(width: 30)
                    }
                    .padding(12).background(RoundedRectangle(cornerRadius: 12).fill(.regularMaterial))
                }
                if state.data.profiles.isEmpty { Text("No profiles yet.").foregroundStyle(.secondary) }
            }
            .padding(Theme.contentPadding)
        }
        .alert("Rename Profile", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { if let r = renaming { profiles.rename(r.id, to: renameText, symbol: nil) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
    }

    private func describe(_ s: ActiveSource) -> String {
        switch s {
        case .none: return "Nothing captured yet"
        case .item(let id): return library.item(id)?.name ?? "Wallpaper"
        case .playlist(let id): return "Playlist: " + (state.data.playlists.first { $0.id == id }?.name ?? "—")
        case .dynamic(let id): return "Day/Night: " + (state.data.dynamicSets.first { $0.id == id }?.name ?? "—")
        case .wallpaperOfTheDay: return "Wallpaper of the Day"
        }
    }
}
