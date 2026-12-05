import Foundation

@MainActor
final class ProfileManager: ObservableObject {
    private let library: LibraryStore
    private let state: StateStore
    private let settings: SettingsManager
    private let coordinator: WallpaperCoordinator
    private let ambient: AmbientSoundManager
    private let playlists: PlaylistManager
    private let dynamic: DynamicWallpaperManager

    static let focusIntegrationNote = "macOS does not expose a public API that tells third-party apps which Focus is active, so MacWallpaper cannot detect Focus changes by itself. To switch profiles with a Focus, create a Shortcuts personal automation (“When Work turns on”) that runs the “Switch MacWallpaper Profile” action, or opens the URL macwallpaper://profile/Work."

    init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator,
         ambient: AmbientSoundManager, playlists: PlaylistManager, dynamic: DynamicWallpaperManager) {
        self.library = library; self.state = state; self.settings = settings; self.coordinator = coordinator
        self.ambient = ambient; self.playlists = playlists; self.dynamic = dynamic
    }

    var activeProfileID: UUID? { state.data.activeProfileID }

    @discardableResult
    func createProfile(name: String, symbol: String) -> WallpaperProfile {
        var p = WallpaperProfile(name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Profile" : name)
        p.symbol = symbol
        state.mutate { $0.profiles.append(p) }
        captureCurrent(into: p.id)
        return state.data.profiles.first { $0.id == p.id } ?? p
    }

    func captureCurrent(into id: UUID) {
        let a = state.data.active
        let amb = settings.settings.ambient
        let mode = settings.settings.performanceMode
        state.mutate { d in
            guard let i = d.profiles.firstIndex(where: { $0.id == id }) else { return }
            d.profiles[i].source = a.source
            d.profiles[i].mirrorAllDisplays = a.mirrorAllDisplays
            d.profiles[i].defaultAssignment = a.defaultAssignment
            d.profiles[i].perDisplay = a.perDisplay
            d.profiles[i].ambientSoundID = amb.activeSoundID
            d.profiles[i].ambientEnabled = amb.isEnabled
            d.profiles[i].performanceMode = mode
        }
    }

    func rename(_ id: UUID, to name: String, symbol: String?) {
        let t = name.trimmingCharacters(in: .whitespaces)
        state.mutate { d in
            guard let i = d.profiles.firstIndex(where: { $0.id == id }) else { return }
            if !t.isEmpty { d.profiles[i].name = t }
            if let s = symbol { d.profiles[i].symbol = s }
        }
    }

    func delete(_ id: UUID) {
        state.mutate { d in
            d.profiles.removeAll { $0.id == id }
            if d.activeProfileID == id { d.activeProfileID = nil }
        }
    }

    func activate(_ id: UUID) {
        guard let p = state.data.profiles.first(where: { $0.id == id }) else { return }
        switch p.source {
        case .playlist(let pid): playlists.start(pid)
        case .dynamic(let did): dynamic.activate(did)
        case .item, .wallpaperOfTheDay, .none:
            if let base = p.defaultAssignment {
                coordinator.apply(itemID: base.itemID, effects: base.effects, target: .all, source: p.source == .none ? nil : p.source)
            }
            if !p.mirrorAllDisplays {
                for (displayID, a) in p.perDisplay {
                    coordinator.apply(itemID: a.itemID, effects: a.effects, target: .display(displayID), source: p.source == .none ? nil : p.source)
                }
                coordinator.setMirrorAll(false)
            }
        }
        settings.update { s in
            s.ambient.activeSoundID = p.ambientSoundID
            s.ambient.isEnabled = p.ambientEnabled
            if let m = p.performanceMode { s.performanceMode = m }
        }
        ambient.applySettings()
        state.mutate { $0.activeProfileID = id }
    }

    @discardableResult
    func activate(named name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let p = state.data.profiles.first(where: { $0.name.lowercased() == n }) else { return false }
        activate(p.id)
        return true
    }

    /// macwallpaper://profile/<name> or macwallpaper://profile?name=<name>
    func handle(url: URL) -> Bool {
        guard url.scheme?.lowercased() == "macwallpaper", url.host?.lowercased() == "profile" else { return false }
        var name = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).removingPercentEncoding ?? ""
        if name.isEmpty, let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            name = comps.queryItems?.first(where: { $0.name == "name" })?.value ?? ""
        }
        return !name.isEmpty && activate(named: name)
    }
}
