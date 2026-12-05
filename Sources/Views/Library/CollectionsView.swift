import SwiftUI
import UniformTypeIdentifiers

struct CollectionsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @State private var selected: UUID?
    @State private var creating = false
    @State private var renaming = false
    @State private var name = ""

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Collections").font(.title3.weight(.semibold))
                    Spacer()
                    Button { name = ""; creating = true } label: { Image(systemName: "plus") }.help("New Collection")
                }
                .padding(14)
                Divider()
                if library.collections.isEmpty {
                    EmptyStateView(symbol: "rectangle.stack", title: "No collections", message: "Group wallpapers without duplicating their files.",
                                   actionTitle: "New Collection") { name = ""; creating = true }
                } else {
                    List(selection: $selected) {
                        ForEach(library.collections) { c in
                            HStack(spacing: 10) {
                                RoundedRectangle(cornerRadius: 6).fill(gradient(for: c)).frame(width: 34, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.name)
                                    Text("\(c.itemIDs.count) wallpapers").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tag(c.id as UUID?)
                            .dropDestination(for: String.self) { ids, _ in
                                library.add(itemIDs: ids.compactMap(UUID.init(uuidString:)), toCollection: c.id); return true
                            }
                        }
                    }
                }
            }
            .frame(minWidth: 240, idealWidth: 270, maxWidth: 340)
            detail
                .frame(minWidth: 420, maxWidth: .infinity)
        }
        .alert("New Collection", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Create") { selected = library.createCollection(name: name).id }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Rename Collection", isPresented: $renaming) {
            TextField("Name", text: $name)
            Button("Rename") { if let s = selected { library.renameCollection(s, to: name) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let id = selected, let c = library.collections.first(where: { $0.id == id }) {
            let items = library.items(ids: c.itemIDs)
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading) {
                        Text(c.name).font(.title2.weight(.semibold))
                        Text("\(items.count) wallpapers").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Rename…") { name = c.name; renaming = true }
                    Button("Delete Collection", role: .destructive) { library.deleteCollection(c.id); selected = nil }
                }
                .padding(16)
                Divider()
                if items.isEmpty {
                    EmptyStateView(symbol: "tray", title: "Empty collection",
                                   message: "Right-click any wallpaper and choose Add to Collection.")
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 240), spacing: 16)], spacing: 18) {
                            ForEach(items) { item in
                                WallpaperTile(item: item, isActive: coordinator.isCurrent(item.id))
                                    .onTapGesture { router.preview(item.id) }
                                    .onDrag { NSItemProvider(object: item.id.uuidString as NSString) }
                                    .contextMenu {
                                        Button("Preview…") { router.preview(item.id) }
                                        Button("Remove from Collection") { library.remove(itemIDs: [item.id], fromCollection: c.id) }
                                    }
                            }
                        }
                        .padding(Theme.contentPadding)
                    }
                }
            }
        } else {
            EmptyStateView(symbol: "rectangle.stack", title: "Select a collection", message: "Collections are shown here.")
        }
    }

    private func gradient(for c: WallpaperCollection) -> LinearGradient {
        let colors = library.items(ids: Array(c.itemIDs.prefix(3))).compactMap { $0.palette?.dominant.color }
        return LinearGradient(colors: colors.count >= 2 ? colors : [.accentColor.opacity(0.7), .purple.opacity(0.6)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
