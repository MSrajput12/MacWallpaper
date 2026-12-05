import Foundation
import AppKit
import Combine

enum FileDisposition {
    /// Remove the library entry; keep the stored copy in `RemovedFromLibrary` (recoverable, revealable).
    case keepCopyInRemovedFolder
    /// Remove the entry and move the stored copy to the macOS Trash. Original source files are never touched.
    case moveCopyToTrash
}

/// Single source of truth for wallpapers, collections, custom categories and ambient sounds.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var items: [WallpaperItem] = []
    @Published private(set) var collections: [WallpaperCollection] = []
    @Published private(set) var customCategories: [String] = []
    @Published private(set) var ambientSounds: [AmbientSound] = []
    @Published private(set) var missingItemIDs: Set<UUID> = []
    @Published private(set) var builtInsGenerated = false
    @Published var loadWarning: String?

    let paths: AppPaths
    private let store: PersistentStore<LibraryData>
    private var saveWork: DispatchWorkItem?
    private var index: [UUID: Int] = [:]

    init(paths: AppPaths) {
        self.paths = paths
        self.store = PersistentStore(url: paths.libraryFile, backupDirectory: paths.backups)
    }

    // MARK: Loading / saving

    /// Loads data and runs migrations. Returns migration outcome for back-fill services.
    func load(state: inout StateData) -> Migrator.Outcome {
        var data = store.load() ?? LibraryData()
        loadWarning = store.loadWarning
        if Migrator.isFromFuture(data.schemaVersion) {
            loadWarning = "Library was written by a newer MacWallpaper. Editing is allowed but some data may be ignored."
        }
        let outcome = Migrator.migrate(library: &data, state: &state)
        items = data.items; collections = data.collections
        customCategories = data.customCategories; ambientSounds = data.ambientSounds
        builtInsGenerated = data.builtInsGenerated
        rebuildIndex()
        refreshMissing()
        if outcome.libraryChanged { saveNow(backup: true) }
        return outcome
    }

    private func snapshot() -> LibraryData {
        var d = LibraryData()
        d.items = items; d.collections = collections; d.customCategories = customCategories
        d.ambientSounds = ambientSounds; d.builtInsGenerated = builtInsGenerated
        return d
    }

    func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.saveNow() }
        }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow(backup: Bool = false) {
        saveWork?.cancel()
        store.save(snapshot(), makeBackup: backup)
    }

    func flush() { saveNow(); store.flush() }

    private func rebuildIndex() {
        index = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($1.id, $0) })
    }

    // MARK: Items

    func item(_ id: UUID) -> WallpaperItem? {
        if let i = index[id], i < items.count { return items[i] }
        return nil
    }

    func items(ids: [UUID]) -> [WallpaperItem] { ids.compactMap { item($0) } }

    func url(for item: WallpaperItem) -> URL { paths.url(for: item) }

    func add(_ new: [WallpaperItem]) {
        guard !new.isEmpty else { return }
        items.append(contentsOf: new)
        rebuildIndex(); refreshMissing(); scheduleSave()
    }

    func update(_ item: WallpaperItem) {
        guard let i = index[item.id] else { return }
        items[i] = item
        scheduleSave()
    }

    func update(_ id: UUID, _ mutate: (inout WallpaperItem) -> Void) {
        guard let i = index[id] else { return }
        mutate(&items[i])
        scheduleSave()
    }

    func toggleFavorite(_ id: UUID) { update(id) { $0.isFavorite.toggle() } }

    func recordUse(_ id: UUID) {
        update(id) { $0.useCount += 1; $0.lastUsedAt = Date() }
    }

    func setCategory(_ category: String?, for ids: [UUID]) {
        for id in ids { update(id) { $0.category = category } }
    }

    func markBuiltInsGenerated() { builtInsGenerated = true; scheduleSave() }

    /// Removes entries. Never touches the user's original source files.
    func remove(ids: [UUID], disposition: FileDisposition) {
        let fm = FileManager.default
        let idSet = Set(ids)
        for item in items where idSet.contains(item.id) {
            let file = paths.url(for: item)
            guard fm.fileExists(atPath: file.path) else { continue }
            switch disposition {
            case .moveCopyToTrash:
                try? fm.trashItem(at: file, resultingItemURL: nil)
            case .keepCopyInRemovedFolder:
                var dest = paths.removed.appendingPathComponent(file.lastPathComponent)
                if fm.fileExists(atPath: dest.path) {
                    dest = paths.removed.appendingPathComponent("\(UUID().uuidString)-\(file.lastPathComponent)")
                }
                try? fm.createDirectory(at: paths.removed, withIntermediateDirectories: true)
                try? fm.moveItem(at: file, to: dest)
            }
        }
        items.removeAll { idSet.contains($0.id) }
        for i in collections.indices { collections[i].itemIDs.removeAll { idSet.contains($0) } }
        rebuildIndex(); refreshMissing(); scheduleSave()
    }

    /// Re-point an entry whose file went missing at a user-chosen file (copied into Media).
    func relink(_ id: UUID, to source: URL) throws {
        guard let item = item(id) else { return }
        let dest = paths.media.appendingPathComponent(item.storedFileName)
        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.copyItem(at: source, to: dest)
        refreshMissing()
    }

    func refreshMissing() {
        let fm = FileManager.default
        missingItemIDs = Set(items.filter { !fm.fileExists(atPath: paths.url(for: $0).path) }.map(\.id))
    }

    func isMissing(_ id: UUID) -> Bool { missingItemIDs.contains(id) }

    // MARK: Collections

    @discardableResult
    func createCollection(name: String, itemIDs: [UUID] = [], sourceFolder: String? = nil) -> WallpaperCollection {
        var c = WallpaperCollection(name: uniqueCollectionName(name))
        c.itemIDs = itemIDs; c.sourceFolder = sourceFolder
        collections.append(c); scheduleSave()
        return c
    }

    private func uniqueCollectionName(_ base: String) -> String {
        let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Untitled Collection" : trimmed
        var candidate = name, n = 2
        while collections.contains(where: { $0.name.caseInsensitiveCompare(candidate) == .orderedSame }) {
            candidate = "\(name) \(n)"; n += 1
        }
        return candidate
    }

    func renameCollection(_ id: UUID, to name: String) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        collections[i].name = trimmed; scheduleSave()
    }

    func deleteCollection(_ id: UUID) {
        collections.removeAll { $0.id == id }; scheduleSave()
    }

    func add(itemIDs: [UUID], toCollection id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        for itemID in itemIDs where !collections[i].itemIDs.contains(itemID) { collections[i].itemIDs.append(itemID) }
        scheduleSave()
    }

    func remove(itemIDs: [UUID], fromCollection id: UUID) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        let s = Set(itemIDs)
        collections[i].itemIDs.removeAll { s.contains($0) }; scheduleSave()
    }

    func moveItems(inCollection id: UUID, from: IndexSet, to: Int) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].itemIDs.move(fromOffsets: from, toOffset: to); scheduleSave()
    }

    func collections(containing itemID: UUID) -> [WallpaperCollection] {
        collections.filter { $0.itemIDs.contains(itemID) }
    }

    func setCollectionSymbol(_ id: UUID, symbol: String) {
        guard let i = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[i].symbol = symbol; scheduleSave()
    }

    // MARK: Categories

    /// Built-in suggestions + user-defined, de-duplicated, plus any category already in use.
    func categories(for kind: MediaKind) -> [String] {
        let base = kind == .image ? WallpaperCategories.staticCategories : WallpaperCategories.liveCategories
        let used = items.filter { $0.kind == kind }.compactMap(\.category)
        var seen = Set<String>(), out: [String] = []
        for c in base + customCategories + used where !seen.contains(c) { seen.insert(c); out.append(c) }
        return out
    }

    func addCustomCategory(_ name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !customCategories.contains(t) else { return }
        customCategories.append(t); scheduleSave()
    }

    func removeCustomCategory(_ name: String) {
        customCategories.removeAll { $0 == name }
        for i in items.indices where items[i].category == name { items[i].category = nil }
        scheduleSave()
    }

    // MARK: Ambient sounds

    func add(sound: AmbientSound) { ambientSounds.append(sound); scheduleSave() }

    func removeSound(_ id: UUID, trashFile: Bool) {
        guard let s = ambientSounds.first(where: { $0.id == id }) else { return }
        if trashFile { try? FileManager.default.trashItem(at: paths.url(for: s), resultingItemURL: nil) }
        ambientSounds.removeAll { $0.id == id }; scheduleSave()
    }

    func updateSound(_ sound: AmbientSound) {
        guard let i = ambientSounds.firstIndex(where: { $0.id == sound.id }) else { return }
        ambientSounds[i] = sound; scheduleSave()
    }

    // MARK: Queries

    func query(_ q: LibraryQuery) -> [WallpaperItem] {
        LibraryFilter.apply(q, to: items, collections: collections)
    }

    func count(_ q: LibraryQuery) -> Int { query(q).count }

    var staticCount: Int { items.filter { $0.kind == .image }.count }
    var liveCount: Int { items.filter { $0.kind == .video }.count }
}
