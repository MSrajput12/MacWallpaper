import SwiftUI

struct RootView: View {
    @EnvironmentObject private var env: AppEnvironment
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var importer: ImportManager
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var library: LibraryStore

    private static let sections: [(String, [SidebarItem])] = [
        ("Library", [.discover, .dynamicWallpapers, .liveWallpapers, .yourPhotos, .recentlyAdded]),
        ("Organize", [.playlists, .collections, .favorites]),
        ("Tools", [.editor, .desktopPreview, .displays, .profiles, .ambient, .screenSaver, .performance]),
        ("App", [.settings])
    ]

    var body: some View {
        NavigationSplitView {
            List {
                ForEach(Self.sections, id: \.0) { section in
                    Section(section.0) {
                        ForEach(section.1) { item in
                            Button { router.selection = item } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: item.symbol).frame(width: 22)
                                    Text(item.title)
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 3).padding(.horizontal, 6)
                                .foregroundStyle(router.selection == item ? Color.white : Color.primary)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(router.selection == item ? (accentColor ?? Color.accentColor) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                            .listRowSeparator(.hidden)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: Theme.sidebarMinWidth, ideal: 232, max: 300)
        } detail: {
            ZStack(alignment: .bottom) {
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.96))
                statusOverlay
            }
        }
        .tint(accentColor)
        .sheet(isPresented: previewPresented) {
            if let id = router.previewItemID { WallpaperPreviewSheet(itemID: id) }
        }
        .sheet(item: pendingSessionBinding) { session in
            ImportReviewSheet(session: session)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch router.selection {
        case .discover: DiscoverView()
        case .dynamicWallpapers: DynamicWallpapersView()
        case .liveWallpapers: LiveWallpapersView()
        case .yourPhotos: YourPhotosView()
        case .recentlyAdded: RecentlyAddedView()
        case .playlists: PlaylistsView()
        case .collections: CollectionsView()
        case .favorites: FavoritesView()
        case .editor: EditorView()
        case .desktopPreview: DesktopPreviewView()
        case .displays: DisplayManagerView()
        case .profiles: ProfilesView()
        case .ambient: AmbientSoundView()
        case .screenSaver: ScreenSaverSettingsView()
        case .performance: PerformanceView()
        case .settings: SettingsView()
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        VStack(spacing: 8) {
            if let p = importer.progress {
                HStack(spacing: 12) {
                    ProgressView(value: Double(p.completed), total: Double(max(p.total, 1))).frame(width: 180)
                    Text("\(p.phase) \(p.completed)/\(p.total)").font(.callout.monospacedDigit())
                }
                .padding(12).background(.regularMaterial, in: Capsule())
            }
            if let msg = coordinator.lastError {
                ErrorBanner(message: msg).frame(maxWidth: 520)
            }
            if let w = env.startupWarning {
                ErrorBanner(message: w, onDismiss: { env.startupWarning = nil }).frame(maxWidth: 520)
            }
            if let e = importer.lastError {
                ErrorBanner(message: e, onDismiss: { importer.lastError = nil }).frame(maxWidth: 520)
            }
        }
        .padding()
    }

    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(get: { router.selection }, set: { if let v = $0 { router.selection = v } })
    }

    private var previewPresented: Binding<Bool> {
        Binding(get: { router.previewItemID != nil }, set: { if !$0 { router.previewItemID = nil } })
    }

    private var pendingSessionBinding: Binding<ImportSession?> {
        Binding(get: { importer.pendingSession }, set: { if $0 == nil { importer.cancelPending() } })
    }

    private var accentColor: Color? {
        switch settings.settings.accentChoice {
        case .system: return nil
        case .custom: return ColorSwatch(hex: settings.settings.customAccentHex)?.color
        case .wallpaper: return settings.settings.useWallpaperColorsInApp ? Theme.accent(for: env.currentItem) : nil
        }
    }
}
