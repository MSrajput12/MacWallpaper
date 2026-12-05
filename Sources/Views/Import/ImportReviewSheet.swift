import SwiftUI
import ImageIO

/// Lets the user confirm an import: choose files, resolve duplicates, name the collection.
struct ImportReviewSheet: View {
    @State var session: ImportSession

    @EnvironmentObject private var importer: ImportManager
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var createCollection = true
    @State private var collectionName = ""
    @State private var category: String = ""
    @State private var working = false
    @State private var reviewing: ImportCandidate?

    init(session: ImportSession) { _session = State(initialValue: session) }

    private var selectedCount: Int {
        session.candidates.filter { c in c.duplicate == nil ? c.isSelected : c.decision == .importAnyway }.count
    }
    private var duplicates: Int { session.candidates.filter { $0.duplicate != nil }.count }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            List {
                if !session.candidates.isEmpty {
                    Section("Files (\(session.candidates.count))") {
                        ForEach($session.candidates) { $c in row($c) }
                    }
                }
                if !session.failures.isEmpty {
                    Section("Could not be imported (\(session.failures.count))") {
                        ForEach(session.failures) { f in
                            VStack(alignment: .leading, spacing: 2) {
                                Label(f.url.lastPathComponent, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                Text(f.message).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Divider()
            footer
        }
        .frame(minWidth: 700, minHeight: 540)
        .sheet(item: $reviewing) { c in DuplicateCompareSheet(candidate: c) }
        .onAppear {
            collectionName = session.folderName ?? ""
            createCollection = session.isFolder && !(session.folderName ?? "").isEmpty
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.isFolder ? "Import Folder" : "Import Wallpapers").font(.title3.weight(.semibold))
                Text("\(session.candidates.count) found · \(duplicates) possible duplicate\(duplicates == 1 ? "" : "s") · \(session.failures.count) problem\(session.failures.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Select All") { for i in session.candidates.indices where session.candidates[i].duplicate == nil { session.candidates[i].isSelected = true } }
            Button("Select None") { for i in session.candidates.indices { session.candidates[i].isSelected = false } }
        }
        .padding(16)
    }

    private func row(_ c: Binding<ImportCandidate>) -> some View {
        HStack(spacing: 12) {
            if c.wrappedValue.duplicate == nil {
                Toggle("", isOn: c.isSelected).labelsHidden()
            }
            ImportThumb(url: c.wrappedValue.url, isVideo: c.wrappedValue.probe.kind == .video)
                .frame(width: 64, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.wrappedValue.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                Text(detail(c.wrappedValue)).font(.caption).foregroundStyle(.secondary)
                if let f = c.wrappedValue.relativeFolder, !f.isEmpty { Text(f).font(.caption2).foregroundStyle(.tertiary) }
            }
            Spacer()
            if let d = c.wrappedValue.duplicate {
                VStack(alignment: .trailing, spacing: 4) {
                    Label(dupText(d), systemImage: "doc.on.doc").font(.caption).foregroundStyle(.orange)
                    HStack {
                        Picker("", selection: c.decision) {
                            Text("Skip Duplicate").tag(DuplicateDecision.skip)
                            Text("Import Anyway").tag(DuplicateDecision.importAnyway)
                            Text("Keep Existing Copy").tag(DuplicateDecision.keepExisting)
                        }
                        .labelsHidden().frame(width: 170)
                        Button("Review") { reviewing = c.wrappedValue }
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func detail(_ c: ImportCandidate) -> String {
        let p = c.probe
        var parts = ["\(p.width)×\(p.height)", ByteCountFormatter.string(fromByteCount: p.fileSize, countStyle: .file)]
        if p.kind == .video, let d = p.duration { parts.append(String(format: "%d:%02d", Int(d) / 60, Int(d) % 60)) }
        return parts.joined(separator: " · ")
    }

    private func dupText(_ d: DuplicateMatch) -> String {
        let name = library.item(d.existingID)?.name ?? "an imported file"
        switch d.kind {
        case .exact: return "Identical to “\(name)”"
        case .visual(let dist): return "Looks like “\(name)” (difference \(dist))"
        case .sameMetadata: return "Same size and length as “\(name)”"
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            if let p = importer.progress {
                ProgressView(value: Double(p.completed), total: Double(max(p.total, 1))) { Text("\(p.phase)… \(p.completed)/\(p.total)").font(.caption) }
            }
            HStack {
                Toggle("Create collection", isOn: $createCollection)
                TextField("Collection name", text: $collectionName).textFieldStyle(.roundedBorder).frame(width: 200).disabled(!createCollection)
                Picker("Category", selection: $category) {
                    Text("None").tag("")
                    ForEach(library.categories(for: .image) + library.categories(for: .video), id: \.self) { Text($0).tag($0) }
                }.frame(width: 190)
                Spacer()
            }
            HStack {
                Text("Your originals stay where they are; MacWallpaper keeps its own copy.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { importer.cancelPending(); dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                Button("Import \(selectedCount) Item\(selectedCount == 1 ? "" : "s")") { run() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(working || (selectedCount == 0 && !session.candidates.contains { $0.decision == .keepExisting }))
            }
        }
        .padding(16)
    }

    private func run() {
        working = true
        var s = session
        for i in s.candidates.indices where s.candidates[i].duplicate != nil {
            s.candidates[i].isSelected = s.candidates[i].decision == .importAnyway
        }
        let name = createCollection ? collectionName : nil
        let cat = category.isEmpty ? nil : category
        Task {
            _ = await importer.commit(s, newCollectionName: name, addTo: nil, category: cat)
            importer.pendingSession = nil
            working = false
            dismiss()
        }
    }
}

private struct ImportThumb: View {
    let url: URL
    let isVideo: Bool
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary)
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Image(systemName: isVideo ? "film" : "photo").foregroundStyle(.secondary) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task(id: url) {
            guard !isVideo else { return }
            let u = url
            image = await Task.detached(priority: .utility) { () -> NSImage? in
                guard let cg = ImageLoader.cgImage(at: u, maxPixel: 160) else { return nil }
                return NSImage(cgImage: cg, size: .zero)
            }.value
        }
    }
}

struct DuplicateCompareSheet: View {
    let candidate: ImportCandidate
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Text("Compare Duplicate").font(.headline)
            HStack(alignment: .top, spacing: 18) {
                side("New file", name: candidate.url.lastPathComponent, size: candidate.probe.fileSize,
                     res: "\(candidate.probe.width)×\(candidate.probe.height)") {
                    ImportThumb(url: candidate.url, isVideo: candidate.probe.kind == .video).frame(width: 260, height: 160)
                }
                if let id = candidate.duplicate?.existingID, let item = library.item(id) {
                    side("Already in library", name: item.name, size: item.fileSize, res: item.resolutionLabel) {
                        ThumbnailView(item: item).frame(width: 260, height: 160)
                    }
                }
            }
            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
        }
        .padding(20)
    }

    private func side<V: View>(_ title: String, name: String, size: Int64, res: String, @ViewBuilder _ thumb: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            thumb()
            Text(name).lineLimit(1)
            Text("\(res) · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))").font(.caption).foregroundStyle(.secondary)
        }
    }
}
