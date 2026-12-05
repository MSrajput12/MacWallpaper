import SwiftUI

struct WallpaperOfTheDayCard: View {
    @EnvironmentObject private var wotd: WallpaperOfTheDayManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var settings: SettingsManager
    @State private var configuring = false

    var body: some View {
        let item = wotd.todaysItemID.flatMap { library.item($0) }
        HStack(spacing: 16) {
            ZStack {
                if let item { ThumbnailView(item: item, cornerRadius: 12) }
                else { RoundedRectangle(cornerRadius: 12).fill(.quaternary) }
            }
            .aspectRatio(16.0 / 10.0, contentMode: .fit).frame(width: 260)
            .onTapGesture { if let item { router.preview(item.id) } }
            VStack(alignment: .leading, spacing: 8) {
                Label("Wallpaper of the Day", systemImage: "sun.max").font(.headline)
                if let item {
                    Text(item.name).font(.title3)
                    HStack {
                        Button("Set as Wallpaper") { wotd.applyToday() }.buttonStyle(.borderedProminent)
                        Button { library.toggleFavorite(item.id) } label: { Image(systemName: item.isFavorite ? "heart.fill" : "heart") }
                        Button { wotd.previous() } label: { Image(systemName: "chevron.left") }.disabled(!wotd.canGoPrevious)
                        Button { wotd.next() } label: { Image(systemName: "chevron.right") }
                    }
                } else {
                    Text(settings.settings.wotd.source == .favorites ? "Mark some wallpapers as favorites to use this source." : "Import wallpapers to get a daily pick.")
                        .foregroundStyle(.secondary)
                }
                Button("Daily Settings…") { configuring = true }.buttonStyle(.link)
            }
            Spacer()
        }
        .padding(14).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear { wotd.ensureToday() }
        .sheet(isPresented: $configuring) { WallpaperOfTheDayView() }
    }
}

struct WallpaperOfTheDayView: View {
    @EnvironmentObject private var settings: SettingsManager
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var wotd: WallpaperOfTheDayManager
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false

    private var sourceTag: Binding<String> {
        Binding(get: {
            switch settings.settings.wotd.source {
            case .library: return "library"; case .favorites: return "favorites"; case .manual: return "manual"
            case .collection(let id): return "c:" + id.uuidString
            }
        }, set: { v in
            settings.update { s in
                if v == "library" { s.wotd.source = .library } else if v == "favorites" { s.wotd.source = .favorites }
                else if v == "manual" { s.wotd.source = .manual }
                else if v.hasPrefix("c:"), let id = UUID(uuidString: String(v.dropFirst(2))) { s.wotd.source = .collection(id) }
            }
            wotd.reevaluate()
        })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Wallpaper of the Day").font(.title3.weight(.semibold))
            Toggle("Pick a wallpaper every day", isOn: Binding(get: { settings.settings.wotd.isEnabled }, set: { v in settings.update { $0.wotd.isEnabled = v }; wotd.reevaluate() }))
            Picker("Choose from", selection: sourceTag) {
                Text("Entire library").tag("library")
                Text("Favorites").tag("favorites")
                ForEach(library.collections) { Text("Collection: \($0.name)").tag("c:" + $0.id.uuidString) }
                Text("Manual selection").tag("manual")
            }
            if settings.settings.wotd.source == .manual {
                HStack {
                    Text(settings.settings.wotd.manualItemID.flatMap { library.item($0)?.name } ?? "No wallpaper chosen")
                    Button("Choose…") { picking = true }
                }
            }
            Toggle("Apply it to my desktop automatically each day", isOn: Binding(get: { settings.settings.wotd.applyAutomatically }, set: { v in settings.update { $0.wotd.applyAutomatically = v } }))
            Text("Works fully offline using your own library.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(22).frame(width: 460)
        .sheet(isPresented: $picking) {
            WallpaperPickerSheet(title: "Wallpaper of the Day", allowsMultiple: false) { ids in if let id = ids.first { wotd.setManual(id) } }
        }
    }
}
