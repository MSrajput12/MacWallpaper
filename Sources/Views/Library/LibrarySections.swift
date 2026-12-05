import SwiftUI

struct LiveWallpapersView: View {
    var body: some View {
        var q = LibraryQuery(); q.kind = .liveOnly
        return LibraryScreen(title: "Live Wallpapers", base: q, categoryKind: .video, showsKindFilter: false,
                             emptyTitle: "No live wallpapers yet",
                             emptyMessage: "Import MP4, MOV or M4V videos. Only the wallpaper you apply is ever played.")
    }
}

struct YourPhotosView: View {
    @State private var reviewing = false
    var body: some View {
        var q = LibraryQuery(); q.kind = .staticOnly
        return LibraryScreen(title: "Your Photos", base: q, categoryKind: .image, showsKindFilter: false,
                             emptyTitle: "No photos yet",
                             emptyMessage: "Import images or whole folders. Everything is copied into your local MacWallpaper library.",
                             header: AnyView(HStack {
                                 Button("Review Duplicates…") { reviewing = true }
                                 Spacer()
                             }))
            .sheet(isPresented: $reviewing) { DuplicateReviewView() }
    }
}

struct RecentlyAddedView: View {
    var body: some View {
        var q = LibraryQuery(); q.addedWithinDays = 30; q.sort = .recentlyAdded
        return LibraryScreen(title: "Recently Added", subtitle: "Added in the last 30 days", base: q,
                             emptyTitle: "Nothing added recently", emptyMessage: "New imports from the last 30 days appear here.")
    }
}

struct FavoritesView: View {
    var body: some View {
        var q = LibraryQuery(); q.favoritesOnly = true
        return LibraryScreen(title: "Favorites", base: q, emptyTitle: "No favorites yet",
                             emptyMessage: "Right-click a wallpaper or press the heart in its preview to add it here.")
    }
}

struct DynamicWallpapersView: View {
    var body: some View {
        var q = LibraryQuery(); q.kind = .staticOnly
        return LibraryScreen(title: "Dynamic Wallpapers", subtitle: "Time-of-day wallpapers and your still-image categories",
                             base: q, categoryKind: .image, showsKindFilter: false,
                             emptyTitle: "No wallpapers yet", emptyMessage: "Import images, then build day/night sets below.",
                             header: AnyView(DynamicSetsSection()))
    }
}

struct DiscoverView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var importer: ImportManager

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                hero
                WallpaperOfTheDayCard()
                row("Recently Added", library.query(sorted(.recentlyAdded, limit: 12)))
                row("Favorites", library.items.filter { $0.isFavorite }.prefix(12).map { $0 })
                row("Most Used", library.query(sorted(.mostUsed, used: true)).prefix(12).map { $0 })
                row("Recently Used", library.query(sorted(.recentlyUsed, used: true)).prefix(12).map { $0 })
                if library.items.isEmpty {
                    EmptyStateView(symbol: "photo.on.rectangle.angled", title: "Your library is empty",
                                   message: "Import wallpapers to get started. Everything stays on this Mac.",
                                   actionTitle: "Import Wallpaper") { importer.presentOpenPanel(folder: false) }
                        .frame(minHeight: 220)
                }
            }
            .padding(Theme.contentPadding)
        }
        .wallpaperDropTarget(importer)
    }

    private func sorted(_ s: LibrarySort, limit: Int = 0, used: Bool = false) -> LibraryQuery {
        var q = LibraryQuery(); q.sort = s; q.onlyUsed = used; return q
    }

    @ViewBuilder
    private func row(_ title: String, _ items: [WallpaperItem]) -> some View {
        if !items.isEmpty {
            CategoryRow(title: title, items: Array(items.prefix(12))) {
                router.go(title == "Favorites" ? .favorites : title == "Recently Added" ? .recentlyAdded : .yourPhotos)
            }
        }
    }

    private var hero: some View {
        let item = coordinator.currentItemID.flatMap { library.item($0) }
        return ZStack(alignment: .bottomLeading) {
            if let item {
                ThumbnailView(item: item, cornerRadius: 18)
            } else {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.quaternary)
            }
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item == nil ? "No wallpaper applied yet" : "Current Wallpaper").font(.caption).foregroundStyle(.white.opacity(0.8))
                    Text(item?.name ?? "Choose one below").font(.title2.weight(.semibold)).foregroundStyle(.white)
                }
                Spacer()
                if let item { Button("Change…") { router.preview(item.id) }.buttonStyle(.borderedProminent) }
            }
            .padding(18)
        }
        .frame(height: 240)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}
