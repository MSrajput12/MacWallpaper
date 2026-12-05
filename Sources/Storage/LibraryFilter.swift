import Foundation

enum LibraryKindFilter: String, CaseIterable, Identifiable {
    case all, staticOnly, liveOnly
    var id: String { rawValue }
    var title: String {
        switch self { case .all: return "All"; case .staticOnly: return "Static"; case .liveOnly: return "Live" }
    }
}

enum LibrarySort: String, CaseIterable, Identifiable {
    case recentlyAdded, recentlyUsed, mostUsed, name, size, resolution
    var id: String { rawValue }
    var title: String {
        switch self {
        case .recentlyAdded: return "Recently Added"
        case .recentlyUsed: return "Recently Used"
        case .mostUsed: return "Most Used"
        case .name: return "Name"
        case .size: return "File Size"
        case .resolution: return "Resolution"
        }
    }
}

struct LibraryQuery: Equatable {
    var text = ""
    var kind: LibraryKindFilter = .all
    var favoritesOnly = false
    var addedWithinDays: Int?
    var collectionID: UUID?
    var category: String?
    var fileExtension: String?
    var minWidth: Int?
    var sort: LibrarySort = .recentlyAdded
    var ascending = false
    var onlyUsed = false
}

/// Pure filtering/sorting – unit tested.
enum LibraryFilter {
    static func apply(_ q: LibraryQuery, to items: [WallpaperItem], collections: [WallpaperCollection], now: Date = Date()) -> [WallpaperItem] {
        var result = items
        switch q.kind {
        case .all: break
        case .staticOnly: result = result.filter { $0.kind == .image }
        case .liveOnly: result = result.filter { $0.kind == .video }
        }
        if q.favoritesOnly { result = result.filter { $0.isFavorite } }
        if q.onlyUsed { result = result.filter { $0.useCount > 0 } }
        if let days = q.addedWithinDays {
            let cutoff = now.addingTimeInterval(-Double(days) * 86400)
            result = result.filter { $0.addedAt >= cutoff }
        }
        if let cid = q.collectionID, let col = collections.first(where: { $0.id == cid }) {
            let set = Set(col.itemIDs)
            result = result.filter { set.contains($0.id) }
        }
        if let cat = q.category { result = result.filter { $0.category == cat } }
        if let ext = q.fileExtension?.lowercased() { result = result.filter { $0.fileExtension == ext } }
        if let w = q.minWidth { result = result.filter { $0.pixelWidth >= w } }

        let needle = q.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !needle.isEmpty {
            let terms = needle.split(separator: " ").map(String.init)
            result = result.filter { item in
                let names = collections.filter { $0.itemIDs.contains(item.id) }.map { $0.name.lowercased() }
                let hay = ([item.name, item.originalFileName, item.category ?? "", item.formatLabel, item.kind.title,
                            item.kind == .video ? "live video" : "static image"] + names).joined(separator: " ").lowercased()
                return terms.allSatisfy { hay.contains($0) }
            }
        }

        func ordered<T: Comparable>(_ key: (WallpaperItem) -> T) -> [WallpaperItem] {
            result.sorted { q.ascending ? key($0) < key($1) : key($0) > key($1) }
        }
        switch q.sort {
        case .recentlyAdded: return ordered { $0.addedAt }
        case .recentlyUsed: return ordered { $0.lastUsedAt ?? .distantPast }
        case .mostUsed: return ordered { $0.useCount }
        case .name:
            return result.sorted {
                let c = $0.name.localizedCaseInsensitiveCompare($1.name)
                return q.ascending ? c == .orderedDescending : c == .orderedAscending
            }
        case .size: return ordered { $0.fileSize }
        case .resolution: return ordered { $0.pixelWidth * $0.pixelHeight }
        }
    }
}
