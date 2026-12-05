import SwiftUI

/// Library-wide duplicate review. Nothing is removed without an explicit click.
struct DuplicateReviewView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var settings: SettingsManager
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [DuplicateGroup] = []
    @State private var scanning = false
    @State private var removeIDs: [UUID]?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Review Duplicates").font(.title3.weight(.semibold))
                Spacer()
                Button("Rescan") { scan() }.disabled(scanning)
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            if scanning {
                ProgressView("Scanning library…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if groups.isEmpty {
                EmptyStateView(symbol: "checkmark.circle", title: "No duplicates found",
                               message: "Exact and visually similar wallpapers appear here when they exist.")
            } else {
                List(groups) { g in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(label(g.kind)).font(.subheadline.weight(.semibold))
                        ScrollView(.horizontal) {
                            HStack(spacing: 14) {
                                ForEach(g.itemIDs, id: \.self) { id in
                                    if let item = library.item(id) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            ThumbnailView(item: item).frame(width: 190, height: 118)
                                            Text(item.name).lineLimit(1).frame(width: 190, alignment: .leading)
                                            Text("\(item.resolutionLabel) · \(item.fileSizeLabel)").font(.caption).foregroundStyle(.secondary)
                                            Button("Keep This, Remove Others…") { removeIDs = g.itemIDs.filter { $0 != id } }
                                                .controlSize(.small)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .onAppear { scan() }
        .sheet(isPresented: Binding(get: { removeIDs != nil }, set: { if !$0 { removeIDs = nil; scan() } })) {
            if let ids = removeIDs { DeleteWallpaperSheet(ids: ids) }
        }
    }

    private func label(_ k: DuplicateKind) -> String {
        switch k {
        case .exact: return "Identical files"
        case .visual(let d): return "Visually similar (difference \(d))"
        case .sameMetadata: return "Same size, resolution and length"
        }
    }

    private func scan() {
        scanning = true
        let items = library.items
        let threshold = settings.settings.visualDuplicateThreshold
        Task {
            let result = await Task.detached(priority: .utility) { DuplicateDetector.groups(in: items, visualThreshold: threshold) }.value
            groups = result
            scanning = false
        }
    }
}
