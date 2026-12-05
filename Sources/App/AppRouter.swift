import Foundation
import Combine

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case discover, dynamicWallpapers, liveWallpapers, yourPhotos, recentlyAdded
    case playlists, collections, favorites
    case editor, desktopPreview, displays, profiles, ambient, screenSaver, performance
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .discover: return "Discover"
        case .dynamicWallpapers: return "Dynamic Wallpapers"
        case .liveWallpapers: return "Live Wallpapers"
        case .yourPhotos: return "Your Photos"
        case .recentlyAdded: return "Recently Added"
        case .playlists: return "Playlists"
        case .collections: return "Collections"
        case .favorites: return "Favorites"
        case .editor: return "Editor"
        case .desktopPreview: return "Desktop Preview"
        case .displays: return "Display Manager"
        case .profiles: return "Profiles"
        case .ambient: return "Ambient Sound"
        case .screenSaver: return "Screen Saver"
        case .performance: return "Performance"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .discover: return "sparkles"
        case .dynamicWallpapers: return "sun.and.horizon"
        case .liveWallpapers: return "play.rectangle"
        case .yourPhotos: return "photo.on.rectangle"
        case .recentlyAdded: return "clock"
        case .playlists: return "music.note.list"
        case .collections: return "rectangle.stack"
        case .favorites: return "heart"
        case .editor: return "slider.horizontal.3"
        case .desktopPreview: return "menubar.dock.rectangle"
        case .displays: return "display.2"
        case .profiles: return "person.crop.circle"
        case .ambient: return "waveform"
        case .screenSaver: return "moon.stars"
        case .performance: return "gauge.with.dots.needle.50percent"
        case .settings: return "gearshape"
        }
    }
}

/// Navigation state shared by every screen.
@MainActor
final class AppRouter: ObservableObject {
    @Published var selection: SidebarItem = .discover
    @Published var previewItemID: UUID?
    @Published var desktopPreviewItemID: UUID?
    @Published var editorItemID: UUID?

    func go(_ item: SidebarItem) { selection = item }
    func preview(_ id: UUID) { previewItemID = id }
    func edit(_ id: UUID) { editorItemID = id; selection = .editor }
    func showDesktopPreview(_ id: UUID?) { desktopPreviewItemID = id; selection = .desktopPreview }
}
