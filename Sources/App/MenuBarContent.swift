import SwiftUI

struct MenuBarContent: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var playlists: PlaylistManager
    @EnvironmentObject private var wotd: WallpaperOfTheDayManager
    @EnvironmentObject private var profiles: ProfileManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if let item = env.currentItem {
            Text("Now showing: \(item.name)")
        } else {
            Text("No wallpaper applied")
        }
        Button("Open MacWallpaper") {
            NSApp.setActivationPolicy(.regular)
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Divider()
        if env.currentItem?.kind == .video {
            Button(state.data.active.livePausedByUser ? "Resume Live Wallpaper" : "Pause Live Wallpaper") {
                coordinator.pauseLive(!state.data.active.livePausedByUser)
            }
        }
        if playlists.activePlaylistID != nil {
            Button("Next Wallpaper") { playlists.next() }
            Button("Previous Wallpaper") { playlists.previous() }
            Button(playlists.isPaused ? "Resume Playlist" : "Pause Playlist") {
                if playlists.isPaused { playlists.resume() } else { playlists.pause() }
            }
        }
        if env.settings.settings.wotd.isEnabled {
            Button("Apply Wallpaper of the Day") { wotd.applyToday() }
        }
        if !state.data.profiles.isEmpty {
            Menu("Profiles") {
                ForEach(state.data.profiles) { p in
                    Button(p.name) { profiles.activate(p.id) }
                }
            }
        }
        Divider()
        Button("Quit MacWallpaper") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
