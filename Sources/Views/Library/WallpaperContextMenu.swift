import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension View {
    /// Accepts files/folders dropped from Finder and routes them through the import pipeline.
    func wallpaperDropTarget(_ importer: ImportManager) -> some View {
        self.onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            var urls: [URL] = []
            let group = DispatchGroup()
            for p in providers {
                group.enter()
                p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    if let data = item as? Data, let u = URL(dataRepresentation: data, relativeTo: nil) { urls.append(u) }
                    else if let u = item as? URL { urls.append(u) }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                guard !urls.isEmpty else { return }
                let isDir = urls.count == 1 && ((try? urls[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
                Task { await importer.beginImport(urls: urls, isFolder: isDir) }
            }
            return true
        }
    }

    func wallpaperContextMenu(_ item: WallpaperItem) -> some View {
        modifier(WallpaperContextMenuModifier(item: item))
    }
}

struct WallpaperContextMenuModifier: ViewModifier {
    let item: WallpaperItem
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @State private var deleting = false
    @State private var newCategory = false
    @State private var newCollection = false
    @State private var name = ""

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Preview…") { router.preview(item.id) }
                Button("Apply Wallpaper") { coordinator.apply(itemID: item.id) }
                Divider()
                Button(item.isFavorite ? "Remove from Favorites" : "Add to Favorites") { library.toggleFavorite(item.id) }
                Menu("Add to Collection") {
                    ForEach(library.collections) { c in
                        Button(c.name) { library.add(itemIDs: [item.id], toCollection: c.id) }
                    }
                    if !library.collections.isEmpty { Divider() }
                    Button("New Collection…") { name = ""; newCollection = true }
                }
                Menu("Set Category") {
                    ForEach(library.categories(for: item.kind), id: \.self) { c in
                        Button(c) { library.setCategory(c, for: [item.id]) }
                    }
                    Divider()
                    Button("New Category…") { name = ""; newCategory = true }
                    if item.category != nil { Button("Clear Category") { library.setCategory(nil, for: [item.id]) } }
                }
                Divider()
                Button("Edit…") { router.edit(item.id) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([library.url(for: item)]) }
                Divider()
                Button("Remove…", role: .destructive) { deleting = true }
            }
            .sheet(isPresented: $deleting) { DeleteWallpaperSheet(ids: [item.id]) }
            .alert("New Category", isPresented: $newCategory) {
                TextField("Name", text: $name)
                Button("Add") { library.addCustomCategory(name); library.setCategory(name.trimmingCharacters(in: .whitespaces), for: [item.id]) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New Collection", isPresented: $newCollection) {
                TextField("Name", text: $name)
                Button("Create") { library.createCollection(name: name, itemIDs: [item.id]) }
                Button("Cancel", role: .cancel) {}
            }
    }
}

struct DeleteWallpaperSheet: View {
    let ids: [UUID]
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(ids.count == 1 ? "Remove this wallpaper?" : "Remove \(ids.count) wallpapers?").font(.title3.weight(.semibold))
            Text("Your original files (where you imported them from) are never touched. Choose what happens to MacWallpaper’s own copy:")
                .foregroundStyle(.secondary)
            choice("Remove from Library", "Keep the copied file in the RemovedFromLibrary folder so you can recover it.", "tray") {
                library.remove(ids: ids, disposition: .keepCopyInRemovedFolder); dismiss()
            }
            choice("Remove and Move Copy to Trash", "The copied file goes to the macOS Trash (recoverable from there).", "trash") {
                library.remove(ids: ids, disposition: .moveCopyToTrash); dismiss()
            }
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(22).frame(width: 460)
    }

    private func choice(_ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
