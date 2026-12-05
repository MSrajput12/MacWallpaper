import Foundation
import AppKit
import UniformTypeIdentifiers

// MARK: - Types

enum DuplicateDecision: String, CaseIterable, Sendable { case skip, importAnyway, keepExisting }

struct ImportCandidate: Identifiable, Sendable {
    var id = UUID()
    var url: URL
    var probe: MediaProbeResult
    var hash: String
    var perceptual: UInt64?
    var duplicate: DuplicateMatch?
    var isSelected = true
    var decision: DuplicateDecision = .skip
    var relativeFolder: String?
}

struct ImportSession: Identifiable, Sendable {
    var id = UUID()
    var candidates: [ImportCandidate]
    var failures: [ImportFailure]
    var isFolder: Bool
    var folderName: String?
}

struct ImportSummary: Sendable {
    var imported: [UUID]
    var skippedDuplicates: Int
    var failures: [ImportFailure]
    var collectionID: UUID?
}

struct ImportProgress: Sendable {
    var completed: Int
    var total: Int
    var currentName: String
    var phase: String
}

// MARK: - Background worker (not main-actor isolated)

enum ImportWorker {
    struct ScanEntry: Sendable {
        var url: URL
        var relativeFolder: String?
        var fromDirectory: Bool
    }

    struct ScanResult: Sendable {
        var entries: [ScanEntry]
        var folderName: String?
        var sawDirectory: Bool
    }

    struct Analysis: Sendable {
        var entry: ScanEntry
        var probe: MediaProbeResult?
        var failure: ImportFailure?
        var hash: String
        var perceptual: UInt64?
    }

    private static let skippedDirectoryNames: Set<String> = ["__MACOSX", ".Trashes", "$RECYCLE.BIN", "System Volume Information", ".Spotlight-V100", ".fseventsd"]

    static func scan(urls: [URL]) -> ScanResult {
        let fm = FileManager.default
        var entries: [ScanEntry] = []
        var folderName: String?
        var sawDirectory = false
        var seen = Set<String>()

        for url in urls {
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: url.path, isDirectory: &isDir)
            if exists && isDir.boolValue {
                sawDirectory = true
                if folderName == nil { folderName = url.lastPathComponent }
                let rootName = url.lastPathComponent
                let rootPath = url.resolvingSymlinksInPath().path
                guard let walker = fm.enumerator(at: url,
                                                 includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isPackageKey],
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
                var found: [ScanEntry] = []
                for case let file as URL in walker {
                    let name = file.lastPathComponent
                    let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isPackageKey])
                    if values?.isDirectory == true {
                        if skippedDirectoryNames.contains(name) || values?.isPackage == true { walker.skipDescendants() }
                        continue
                    }
                    guard values?.isRegularFile == true, name != ".DS_Store", MediaProbe.isSupported(url: file) else { continue }
                    let parent = file.deletingLastPathComponent().resolvingSymlinksInPath().path
                    var rel = ""
                    if parent.hasPrefix(rootPath) {
                        rel = String(parent.dropFirst(rootPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    }
                    let relative = rel.isEmpty ? rootName : rootName + "/" + rel
                    found.append(ScanEntry(url: file, relativeFolder: relative, fromDirectory: true))
                }
                found.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
                for e in found where seen.insert(e.url.path).inserted { entries.append(e) }
            } else {
                if seen.insert(url.path).inserted {
                    entries.append(ScanEntry(url: url, relativeFolder: nil, fromDirectory: false))
                }
            }
        }
        return ScanResult(entries: entries, folderName: folderName, sawDirectory: sawDirectory)
    }

    static func analyze(_ entry: ScanEntry) async -> Analysis {
        let probeResult = await MediaProbe.probe(url: entry.url)
        switch probeResult {
        case .failure(let failure):
            return Analysis(entry: entry, probe: nil, failure: failure, hash: "", perceptual: nil)
        case .success(let probe):
            let hash: String
            do { hash = try ContentHasher.sha256(of: entry.url) } catch {
                let f = ImportFailure(url: entry.url, reason: .unreadable,
                                      message: "\(entry.url.lastPathComponent) could not be read (\(error.localizedDescription)).")
                return Analysis(entry: entry, probe: nil, failure: f, hash: "", perceptual: nil)
            }
            let perceptual: UInt64?
            switch probe.kind {
            case .image: perceptual = PerceptualHasher.dHash(imageAt: entry.url)
            case .video: perceptual = await PerceptualHasher.dHash(videoAt: entry.url)
            }
            return Analysis(entry: entry, probe: probe, failure: nil, hash: hash, perceptual: perceptual)
        }
    }

    /// Copies the file into the library and gathers its metadata. The original is never moved or modified.
    static func importOne(_ c: ImportCandidate, paths: AppPaths, importFolder: String?, category: String?,
                          thumbnails: ThumbnailCache) async -> Result<WallpaperItem, ImportFailure> {
        let fm = FileManager.default
        var ext = c.url.pathExtension.lowercased()
        if ext.isEmpty { ext = c.probe.kind == .image ? "jpg" : "mov" }
        let itemID = UUID()
        let stored = "\(itemID.uuidString).\(ext)"
        let dest = paths.media.appendingPathComponent(stored)
        do {
            try fm.createDirectory(at: paths.media, withIntermediateDirectories: true)
            try fm.copyItem(at: c.url, to: dest)
        } catch {
            try? fm.removeItem(at: dest)
            let f = ImportFailure(url: c.url, reason: .unreadable,
                                  message: "\(c.url.lastPathComponent) could not be copied into the library (\(error.localizedDescription)).")
            return .failure(f)
        }
        let baseName = c.url.deletingPathExtension().lastPathComponent
        var item = WallpaperItem(id: itemID, name: baseName.isEmpty ? c.url.lastPathComponent : baseName,
                                 kind: c.probe.kind, storedFileName: stored, originalFileName: c.url.lastPathComponent)
        item.sourcePath = c.url.path
        item.fileSize = c.probe.fileSize
        item.pixelWidth = c.probe.width
        item.pixelHeight = c.probe.height
        item.duration = c.probe.duration
        item.codec = c.probe.codec
        item.frameRate = c.probe.frameRate
        item.hasAudio = c.probe.kind == .video ? c.probe.hasAudio : nil
        item.contentHash = c.hash
        item.perceptualHash = c.perceptual
        item.category = category
        item.importFolder = importFolder
        item.palette = await ColorExtractor.extract(from: dest, kind: c.probe.kind)
        _ = await thumbnails.thumbnail(for: item, url: dest, maxPixel: 480)
        return .success(item)
    }

    struct Missing: Sendable {
        var hash: String?
        var perceptual: UInt64?
        var palette: ColorPalette?
    }

    static func computeMissing(kind: MediaKind, url: URL, needHash: Bool, needPerceptual: Bool, needPalette: Bool) async -> Missing {
        var out = Missing()
        if needHash { out.hash = try? ContentHasher.sha256(of: url) }
        if needPerceptual {
            switch kind {
            case .image: out.perceptual = PerceptualHasher.dHash(imageAt: url)
            case .video: out.perceptual = await PerceptualHasher.dHash(videoAt: url)
            }
        }
        if needPalette { out.palette = await ColorExtractor.extract(from: url, kind: kind) }
        return out
    }
}

// MARK: - ImportManager

@MainActor
final class ImportManager: ObservableObject {
    @Published private(set) var progress: ImportProgress?
    @Published var pendingSession: ImportSession?
    @Published var lastSummary: ImportSummary?
    @Published var lastError: String?

    private let library: LibraryStore
    private let settings: SettingsManager
    private let thumbnails: ThumbnailCache
    private var pendingCategory: String?
    private var pendingCollectionID: UUID?
    private var isBackfilling = false
    private let maxConcurrent = 4

    init(library: LibraryStore, settings: SettingsManager, thumbnails: ThumbnailCache) {
        self.library = library
        self.settings = settings
        self.thumbnails = thumbnails
    }

    // MARK: Begin

    func beginImport(urls: [URL], isFolder: Bool = false, category: String? = nil, collectionID: UUID? = nil) async {
        guard !urls.isEmpty else { return }
        guard progress == nil else {
            lastError = "Another import is still running. Please wait for it to finish."
            return
        }
        lastError = nil
        progress = ImportProgress(completed: 0, total: 0, currentName: "", phase: "Scanning")

        let scan = await Task.detached(priority: .userInitiated) { ImportWorker.scan(urls: urls) }.value
        var failures: [ImportFailure] = []
        var analyses: [ImportWorker.Analysis?] = Array(repeating: nil, count: scan.entries.count)
        let total = scan.entries.count
        progress = ImportProgress(completed: 0, total: total, currentName: "", phase: "Checking files")

        if total > 0 {
            let entries = scan.entries
            await withTaskGroup(of: (Int, ImportWorker.Analysis).self) { group in
                var next = 0
                var done = 0
                while next < min(maxConcurrent, total) {
                    let i = next
                    group.addTask { (i, await ImportWorker.analyze(entries[i])) }
                    next += 1
                }
                while let (i, result) = await group.next() {
                    analyses[i] = result
                    done += 1
                    self.progress = ImportProgress(completed: done, total: total,
                                                   currentName: result.entry.url.lastPathComponent, phase: "Checking files")
                    if next < total {
                        let j = next
                        group.addTask { (j, await ImportWorker.analyze(entries[j])) }
                        next += 1
                    }
                }
            }
        }

        // Duplicate detection against the library and earlier files of the same batch.
        var known = library.items
        let threshold = settings.settings.visualDuplicateThreshold
        var candidates: [ImportCandidate] = []
        for maybe in analyses {
            guard let a = maybe else { continue }
            if let f = a.failure { failures.append(f); continue }
            guard let probe = a.probe else { continue }
            var cand = ImportCandidate(url: a.entry.url, probe: probe, hash: a.hash, perceptual: a.perceptual)
            cand.relativeFolder = a.entry.relativeFolder
            cand.duplicate = DuplicateDetector.findMatch(hash: a.hash, perceptual: a.perceptual, probe: probe,
                                                         in: known, visualThreshold: threshold)
            cand.decision = .skip
            var stand = WallpaperItem(id: cand.id, name: a.entry.url.lastPathComponent, kind: probe.kind,
                                      storedFileName: a.entry.url.lastPathComponent, originalFileName: a.entry.url.lastPathComponent)
            stand.contentHash = a.hash
            stand.perceptualHash = a.perceptual
            stand.duration = probe.duration
            stand.pixelWidth = probe.width
            stand.pixelHeight = probe.height
            stand.fileSize = probe.fileSize
            known.append(stand)
            candidates.append(cand)
        }
        progress = nil

        let folder = isFolder || scan.sawDirectory
        if candidates.isEmpty && failures.isEmpty {
            lastError = folder ? "No supported images or videos were found in that folder."
                               : "Nothing to import."
            return
        }
        let session = ImportSession(candidates: candidates, failures: failures, isFolder: folder, folderName: scan.folderName)
        let needsReview = folder || !failures.isEmpty || candidates.contains { $0.duplicate != nil }
        if needsReview {
            pendingCategory = category
            pendingCollectionID = collectionID
            pendingSession = session
            return
        }
        _ = await commit(session, newCollectionName: nil, addTo: collectionID, category: category)
    }

    func cancelPending() {
        pendingSession = nil
        pendingCategory = nil
        pendingCollectionID = nil
    }

    // MARK: Commit

    func commit(_ session: ImportSession, newCollectionName: String?, addTo collectionID: UUID?, category: String?) async -> ImportSummary {
        let effectiveCategory = category ?? pendingCategory
        let effectiveCollection = collectionID ?? pendingCollectionID
        pendingSession = nil
        pendingCategory = nil
        pendingCollectionID = nil

        var toImport: [ImportCandidate] = []
        var keepExisting: [(candidate: UUID, existing: UUID)] = []
        var skipped = 0
        for c in session.candidates {
            if let dup = c.duplicate {
                guard c.isSelected else { skipped += 1; continue }
                switch c.decision {
                case .importAnyway: toImport.append(c)
                case .keepExisting: keepExisting.append((c.id, dup.existingID)); skipped += 1
                case .skip: skipped += 1
                }
            } else if c.isSelected {
                toImport.append(c)
            }
        }

        var failures = session.failures
        var importedItems: [UUID: WallpaperItem] = [:]
        let total = toImport.count
        if total > 0 {
            progress = ImportProgress(completed: 0, total: total, currentName: "", phase: "Importing")
            let paths = library.paths
            let thumbs = thumbnails
            let folderName = session.folderName
            let isFolderSession = session.isFolder
            let cat = effectiveCategory
            var results: [Result<WallpaperItem, ImportFailure>?] = Array(repeating: nil, count: total)
            let jobs = toImport
            let folderValues: [String?] = jobs.map { c in c.relativeFolder ?? (isFolderSession ? folderName : nil) }
            let limit = min(maxConcurrent, total)
            var next = 0
            var done = 0
            var group = ImportTaskGroupRunner()
            let outcomes: [(Int, Result<WallpaperItem, ImportFailure>)] = await group.run(
                count: total, limit: limit
            ) { i in
                await ImportWorker.importOne(jobs[i], paths: paths, importFolder: folderValues[i], category: cat, thumbnails: thumbs)
            } onProgress: { finishedIndex, completed in
                self.progress = ImportProgress(completed: completed, total: total,
                                               currentName: jobs[finishedIndex].url.lastPathComponent, phase: "Importing")
            }
            next = total; done = outcomes.count
            _ = next; _ = done
            for (i, r) in outcomes { results[i] = r }
            var newItems: [WallpaperItem] = []
            for (i, r) in results.enumerated() {
                guard let r = r else { continue }
                switch r {
                case .success(let item):
                    newItems.append(item)
                    importedItems[jobs[i].id] = item
                case .failure(let f):
                    failures.append(f)
                }
            }
            library.add(newItems)
        }
        progress = nil

        let importedIDs: [UUID] = toImport.compactMap { importedItems[$0.id]?.id }
        var collectionItemIDs = importedIDs
        for k in keepExisting {
            // The "existing" item may be an earlier file of this same batch.
            let target: UUID? = library.item(k.existing) != nil ? k.existing : importedItems[k.existing]?.id
            if let t = target, !collectionItemIDs.contains(t) { collectionItemIDs.append(t) }
        }

        var resultingCollection: UUID?
        let trimmedName = (newCollectionName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            let col = library.createCollection(name: trimmedName, itemIDs: collectionItemIDs, sourceFolder: session.folderName)
            resultingCollection = col.id
        } else if let cid = effectiveCollection, !collectionItemIDs.isEmpty {
            library.add(itemIDs: collectionItemIDs, toCollection: cid)
            resultingCollection = cid
        }

        let summary = ImportSummary(imported: importedIDs, skippedDuplicates: skipped, failures: failures, collectionID: resultingCollection)
        lastSummary = summary
        if importedIDs.isEmpty && !toImport.isEmpty {
            lastError = "None of the selected files could be imported."
        }
        return summary
    }

    // MARK: Generated files

    /// For editor exports and built-ins: the file already lives in `paths.media` or `paths.edits`.
    @discardableResult
    func registerGeneratedFile(at url: URL, name: String, derivedFrom: UUID?, recipe: EditRecipe?,
                               category: String? = nil, isBuiltIn: Bool = false) async throws -> WallpaperItem {
        let paths = library.paths
        let fm = FileManager.default
        var fileURL = url
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().path
        let editsPath = paths.edits.resolvingSymlinksInPath().path
        // AppPaths only resolves edits for derived items; keep other files resolvable by placing them in Media.
        if parent == editsPath && derivedFrom == nil {
            let target = paths.media.appendingPathComponent(url.lastPathComponent)
            try fm.createDirectory(at: paths.media, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: url, to: target) }
            fileURL = target
        }
        let probe: MediaProbeResult
        switch await MediaProbe.probe(url: fileURL) {
        case .success(let p): probe = p
        case .failure(let f): throw NSError(domain: "MacWallpaper.Import", code: 1, userInfo: [NSLocalizedDescriptionKey: f.message])
        }
        let hash = try await Task.detached(priority: .utility) { try ContentHasher.sha256(of: fileURL) }.value
        let perceptual: UInt64?
        switch probe.kind {
        case .image: perceptual = PerceptualHasher.dHash(imageAt: fileURL)
        case .video: perceptual = await PerceptualHasher.dHash(videoAt: fileURL)
        }
        var item = WallpaperItem(name: name, kind: probe.kind, storedFileName: fileURL.lastPathComponent,
                                 originalFileName: fileURL.lastPathComponent)
        item.fileSize = probe.fileSize
        item.pixelWidth = probe.width
        item.pixelHeight = probe.height
        item.duration = probe.duration
        item.codec = probe.codec
        item.frameRate = probe.frameRate
        item.hasAudio = probe.kind == .video ? probe.hasAudio : nil
        item.contentHash = hash
        item.perceptualHash = perceptual
        item.derivedFrom = derivedFrom
        item.editRecipe = recipe
        item.category = category
        item.isBuiltIn = isBuiltIn
        if let src = derivedFrom, let original = library.item(src) {
            if item.category == nil { item.category = original.category }
        }
        item.palette = await ColorExtractor.extract(from: fileURL, kind: probe.kind)
        _ = await thumbnails.thumbnail(for: item, url: fileURL, maxPixel: 480)
        library.add([item])
        return item
    }

    // MARK: Backfill

    func backfillMetadata() async {
        guard !isBackfilling else { return }
        isBackfilling = true
        defer { isBackfilling = false }
        let paths = library.paths
        let fm = FileManager.default
        let todo = library.items.filter { $0.contentHash == nil || $0.perceptualHash == nil || $0.palette == nil }
        for item in todo {
            if Task.isCancelled { return }
            let url = paths.url(for: item)
            guard fm.fileExists(atPath: url.path) else { continue }
            let kind = item.kind
            let needHash = item.contentHash == nil
            let needPerceptual = item.perceptualHash == nil
            let needPalette = item.palette == nil
            let found = await Task.detached(priority: .background) {
                await ImportWorker.computeMissing(kind: kind, url: url, needHash: needHash,
                                                  needPerceptual: needPerceptual, needPalette: needPalette)
            }.value
            library.update(item.id) { current in
                if current.contentHash == nil, let h = found.hash { current.contentHash = h }
                if current.perceptualHash == nil, let p = found.perceptual { current.perceptualHash = p }
                if current.palette == nil, let pal = found.palette { current.palette = pal }
            }
            try? await Task.sleep(nanoseconds: 60_000_000)
        }
    }

    // MARK: Open panel

    func presentOpenPanel(folder: Bool) {
        openPanelAndImport(folder: folder)
    }

    func openPanelAndImport(folder: Bool = false, category: String? = nil, collectionID: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true
        if folder {
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.prompt = "Import Folder"
            panel.message = "Choose a folder of images and videos to add to your library."
        } else {
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowedContentTypes = [.image, .movie]
            panel.prompt = "Import"
            panel.message = "Choose images or videos to add to your library. Originals are copied, never moved."
        }
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        let urls = panel.urls
        Task { await self.beginImport(urls: urls, isFolder: folder, category: category, collectionID: collectionID) }
    }
}


/// Runs `count` async jobs with bounded concurrency and reports progress on the main actor.
typealias ImportOutcome = (Int, Result<WallpaperItem, ImportFailure>)

struct ImportTaskGroupRunner {
    @MainActor
    mutating func run(count: Int, limit: Int,
                      job: @escaping @Sendable (Int) async -> Result<WallpaperItem, ImportFailure>,
                      onProgress: @MainActor (Int, Int) -> Void) async -> [(Int, Result<WallpaperItem, ImportFailure>)] {
        var out: [(Int, Result<WallpaperItem, ImportFailure>)] = []
        guard count > 0 else { return out }
        await withTaskGroup(of: ImportOutcome.self) { group in
            var next = 0
            while next < min(limit, count) {
                let i = next
                group.addTask { let r = await job(i); return (i, r) }
                next += 1
            }
            while let finished = await group.next() {
                out.append(finished)
                onProgress(finished.0, out.count)
                if next < count {
                    let j = next
                    group.addTask { let r = await job(j); return (j, r) }
                    next += 1
                }
            }
        }
        return out
    }
}
