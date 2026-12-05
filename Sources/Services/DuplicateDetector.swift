import Foundation

enum DuplicateKind: Hashable, Sendable {
    case exact
    case visual(distance: Int)
    case sameMetadata
}

struct DuplicateMatch: Hashable, Sendable {
    var existingID: UUID
    var kind: DuplicateKind
}

struct DuplicateGroup: Identifiable {
    var id: UUID
    var itemIDs: [UUID]
    var kind: DuplicateKind
}

enum DuplicateDetector {
    /// Order of strength: exact content, same video metadata, closest visual match.
    static func findMatch(hash: String, perceptual: UInt64?, probe: MediaProbeResult,
                          in items: [WallpaperItem], visualThreshold: Int) -> DuplicateMatch? {
        for item in items where item.contentHash == hash {
            return DuplicateMatch(existingID: item.id, kind: .exact)
        }
        if probe.kind == .video {
            for item in items where item.kind == .video && sameMetadata(item, probe) {
                return DuplicateMatch(existingID: item.id, kind: .sameMetadata)
            }
        }
        if let p = perceptual {
            var best: (UUID, Int)?
            for item in items where item.kind == probe.kind {
                guard let other = item.perceptualHash else { continue }
                let d = PerceptualHasher.hammingDistance(p, other)
                if d <= visualThreshold, best == nil || d < best!.1 { best = (item.id, d) }
            }
            if let b = best { return DuplicateMatch(existingID: b.0, kind: .visual(distance: b.1)) }
        }
        return nil
    }

    private static func sameMetadata(_ item: WallpaperItem, _ probe: MediaProbeResult) -> Bool {
        guard let d1 = item.duration, let d2 = probe.duration else { return false }
        return abs(d1 - d2) <= 0.05 && item.pixelWidth == probe.width && item.pixelHeight == probe.height
            && item.fileSize == probe.fileSize
    }

    /// Library-wide duplicate clusters (connected components over exact / visual / metadata links).
    static func groups(in items: [WallpaperItem], visualThreshold: Int) -> [DuplicateGroup] {
        let n = items.count
        guard n > 1 else { return [] }
        var parent = Array(0..<n)
        func find(_ x: Int) -> Int {
            var r = x
            while parent[r] != r { r = parent[r] }
            var c = x
            while parent[c] != r { let next = parent[c]; parent[c] = r; c = next }
            return r
        }
        func union(_ a: Int, _ b: Int) {
            let ra = find(a), rb = find(b)
            if ra != rb { parent[rb] = ra }
        }

        enum Link { case exact, visual(Int), metadata }
        var links: [(Int, Int, Link)] = []

        var byHash: [String: Int] = [:]
        for i in 0..<n {
            guard let h = items[i].contentHash else { continue }
            if let first = byHash[h] { links.append((first, i, .exact)) } else { byHash[h] = i }
        }
        for i in 0..<n {
            for j in (i + 1)..<n {
                let a = items[i], b = items[j]
                guard a.kind == b.kind else { continue }
                if let ha = a.contentHash, let hb = b.contentHash, ha == hb { continue }
                if a.kind == .video, let d1 = a.duration, let d2 = b.duration, abs(d1 - d2) <= 0.05,
                   a.pixelWidth == b.pixelWidth, a.pixelHeight == b.pixelHeight, a.fileSize == b.fileSize {
                    links.append((i, j, .metadata)); continue
                }
                if let pa = a.perceptualHash, let pb = b.perceptualHash {
                    let d = PerceptualHasher.hammingDistance(pa, pb)
                    if d <= visualThreshold { links.append((i, j, .visual(d))) }
                }
            }
        }
        for l in links { union(l.0, l.1) }

        var members: [Int: [Int]] = [:]
        for i in 0..<n { members[find(i), default: []].append(i) }
        var minVisual: [Int: Int] = [:]
        var hasMetadata: Set<Int> = []
        for l in links {
            let root = find(l.0)
            switch l.2 {
            case .exact: break
            case .metadata: hasMetadata.insert(root)
            case .visual(let d): minVisual[root] = min(minVisual[root] ?? Int.max, d)
            }
        }
        var result: [DuplicateGroup] = []
        for (root, idxs) in members where idxs.count > 1 {
            let sorted = idxs.map { items[$0] }.sorted { $0.addedAt < $1.addedAt }
            let kind: DuplicateKind
            if let d = minVisual[root] { kind = .visual(distance: d) }
            else if hasMetadata.contains(root) { kind = .sameMetadata }
            else { kind = .exact }
            result.append(DuplicateGroup(id: sorted[0].id, itemIDs: sorted.map { $0.id }, kind: kind))
        }
        return result.sorted { $0.id.uuidString < $1.id.uuidString }
    }
}
