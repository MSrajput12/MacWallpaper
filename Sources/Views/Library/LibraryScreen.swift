import SwiftUI

/// Generic library browser: header (search / filters / sort / import), category rows or a full grid.
struct LibraryScreen: View {
    let title: String
    var subtitle: String?
    var base: LibraryQuery = LibraryQuery()
    var categoryKind: MediaKind?
    var showsKindFilter = true
    var emptyTitle = "No wallpapers yet"
    var emptyMessage = "Import images or videos, or drop files here."
    var header: AnyView?

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var importer: ImportManager
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator

    @State private var text = ""
    @State private var kind: LibraryKindFilter = .all
    @State private var favoritesOnly = false
    @State private var recentOnly = false
    @State private var fileType: String?
    @State private var minWidth: Int?
    @State private var sort: LibrarySort = .recentlyAdded
    @State private var expanded: String?
    @State private var addingCategory = false
    @State private var newCategoryName = ""

    private var query: LibraryQuery {
        var q = base
        q.text = text
        if showsKindFilter, kind != .all { q.kind = kind }
        if favoritesOnly { q.favoritesOnly = true }
        if recentOnly { q.addedWithinDays = 14 }
        q.fileExtension = fileType
        q.minWidth = minWidth
        q.sort = sort
        return q
    }

    private var filtersActive: Bool {
        !text.isEmpty || kind != .all || favoritesOnly || recentOnly || fileType != nil || minWidth != nil
    }

    var body: some View {
        let results = library.query(query)
        VStack(spacing: 0) {
            toolbar(count: results.count)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let header { header }
                    content(results)
                }
                .padding(Theme.contentPadding)
            }
        }
        .wallpaperDropTarget(importer)
        .alert("New Category", isPresented: $addingCategory) {
            TextField("Category name", text: $newCategoryName)
            Button("Add") { library.addCustomCategory(newCategoryName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    // MARK: Header

    private func toolbar(count: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle ?? "\(count) wallpaper\(count == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search name, format, category, collection", text: $text).textFieldStyle(.plain).frame(minWidth: 160, maxWidth: 260)
                if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless) }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Menu {
                if showsKindFilter {
                    Picker("Type", selection: $kind) { ForEach(LibraryKindFilter.allCases) { Text($0.title).tag($0) } }
                }
                Toggle("Favorites", isOn: $favoritesOnly)
                Toggle("Recently Added (14 days)", isOn: $recentOnly)
                Menu("File Type") {
                    Button("Any") { fileType = nil }
                    ForEach(["jpg", "png", "heic", "tiff", "mp4", "mov", "m4v"], id: \.self) { e in Button(e.uppercased()) { fileType = e } }
                }
                Menu("Resolution") {
                    Button("Any") { minWidth = nil }
                    Button("HD or larger (1280+)") { minWidth = 1280 }
                    Button("Full HD or larger (1920+)") { minWidth = 1920 }
                    Button("4K or larger (3840+)") { minWidth = 3840 }
                }
                if filtersActive { Divider(); Button("Clear Filters") { text = ""; kind = .all; favoritesOnly = false; recentOnly = false; fileType = nil; minWidth = nil } }
            } label: { Label("Filter", systemImage: filtersActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
            .menuStyle(.borderlessButton).fixedSize()
            Menu {
                Picker("Sort", selection: $sort) { ForEach(LibrarySort.allCases) { Text($0.title).tag($0) } }
            } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            .menuStyle(.borderlessButton).fixedSize()
            Button { importer.presentOpenPanel(folder: false) } label: { Label("Import Wallpaper", systemImage: "plus") }
                .buttonStyle(.borderedProminent)
            Button { importer.presentOpenPanel(folder: true) } label: { Label("Import Folder", systemImage: "folder.badge.plus") }
            if categoryKind != nil {
                Button { newCategoryName = ""; addingCategory = true } label: { Image(systemName: "tag") }.help("Add Category")
            }
        }
        .padding(.horizontal, Theme.contentPadding).padding(.vertical, 12)
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ results: [WallpaperItem]) -> some View {
        if results.isEmpty {
            EmptyStateView(symbol: filtersActive ? "magnifyingglass" : "photo.on.rectangle.angled",
                           title: filtersActive ? "No matches" : emptyTitle,
                           message: filtersActive ? "Try a different search or clear the filters." : emptyMessage,
                           actionTitle: filtersActive ? nil : "Import Wallpaper") { importer.presentOpenPanel(folder: false) }
                .frame(minHeight: 260)
        } else if let ck = categoryKind, !filtersActive {
            if let name = expanded {
                HStack {
                    Button { expanded = nil } label: { Label("All Categories", systemImage: "chevron.left") }.buttonStyle(.borderless)
                    Text(name).font(.title3.weight(.semibold))
                }
                WallpaperGrid(items: results.filter { ($0.category ?? "Uncategorized") == name })
            } else {
                categoryRows(results, kind: ck)
            }
        } else {
            WallpaperGrid(items: results)
        }
    }

    private func categoryRows(_ results: [WallpaperItem], kind: MediaKind) -> some View {
        let cats = library.categories(for: kind)
        let uncategorized = results.filter { $0.category == nil }
        return VStack(alignment: .leading, spacing: 26) {
            ForEach(cats, id: \.self) { cat in
                let items = results.filter { $0.category == cat }
                if !items.isEmpty { CategoryRow(title: cat, items: items) { expanded = cat } }
            }
            if !uncategorized.isEmpty { CategoryRow(title: "Uncategorized", items: uncategorized) { expanded = "Uncategorized" } }
        }
    }
}

struct CategoryRow: View {
    let title: String
    let items: [WallpaperItem]
    var onShowAll: () -> Void
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: title, subtitle: "\(items.count) wallpaper\(items.count == 1 ? "" : "s")")
                Spacer()
                Button("Show All", action: onShowAll).buttonStyle(.borderless)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(items) { item in
                        WallpaperTile(item: item, isActive: coordinator.isCurrent(item.id))
                            .frame(width: 200)
                            .onTapGesture { router.preview(item.id) }
                            .wallpaperContextMenu(item)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct WallpaperGrid: View {
    let items: [WallpaperItem]
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 260), spacing: 16)], spacing: 18) {
            ForEach(items) { item in
                WallpaperTile(item: item, isActive: coordinator.isCurrent(item.id))
                    .onTapGesture { router.preview(item.id) }
                    .wallpaperContextMenu(item)
            }
        }
    }
}
