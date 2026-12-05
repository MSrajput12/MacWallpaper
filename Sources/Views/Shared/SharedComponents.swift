import SwiftUI
import AppKit

// MARK: - Thumbnail

struct ThumbnailView: View {
    let item: WallpaperItem
    var cornerRadius: CGFloat = Theme.tileRadius

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var thumbnails: ThumbnailCache
    @State private var image: NSImage?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle().fill(Color.secondary.opacity(0.15))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    Image(systemName: item.kind == .video ? "play.rectangle" : "photo")
                        .font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: item.id) {
            image = await thumbnails.thumbnail(for: item, url: library.url(for: item), maxPixel: 480)
        }
    }
}

// MARK: - Tile

struct WallpaperTile: View {
    let item: WallpaperItem
    var isSelected = false
    var isActive = false
    var showsTitle = true

    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ThumbnailView(item: item)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .overlay(alignment: .topLeading) {
                    if item.kind == .video {
                        Label(item.durationLabel, systemImage: "play.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(6)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if item.isFavorite {
                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(.pink)
                            .padding(5).background(.ultraThinMaterial, in: Circle()).padding(6)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isActive {
                        Label("Active", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Color.green, in: Capsule()).padding(6)
                    }
                }
                .overlay {
                    if library.isMissing(item.id) {
                        ZStack {
                            Color.black.opacity(0.55)
                            Label("File missing", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption.weight(.semibold)).foregroundStyle(.white)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous))
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous)
                        .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isSelected ? 3 : 1)
                }
            if showsTitle {
                Text(item.name).font(.callout).lineLimit(1).truncationMode(.middle)
            }
        }
        .contentShape(Rectangle())
    }
}

// MARK: - Small building blocks

struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
        }
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 40, weight: .light)).foregroundStyle(.secondary)
            Text(title).font(.headline)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent).padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.contentPadding)
    }
}

struct ErrorBanner: View {
    let message: String
    var onDismiss: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button(action: onDismiss) { Image(systemName: "xmark") }.buttonStyle(.borderless)
            }
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format: (Double) -> String = { String(format: "%.2f", $0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.callout)
                Spacer()
                Text(format(value)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: $value, in: range)
        }
    }
}

// MARK: - Picker sheet

struct WallpaperPickerSheet: View {
    let title: String
    var kindFilter: LibraryKindFilter = .all
    var allowsMultiple = true
    var preselected: [UUID] = []
    let onDone: ([UUID]) -> Void

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var selection: [UUID] = []
    @State private var search = ""

    private var items: [WallpaperItem] {
        var q = LibraryQuery()
        q.text = search; q.kind = kindFilter; q.sort = .name; q.ascending = true
        return library.query(q)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                TextField("Search", text: $search).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            .padding()
            Divider()
            if items.isEmpty {
                EmptyStateView(symbol: "photo.on.rectangle", title: "No wallpapers",
                               message: "Import wallpapers first, then choose them here.")
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                        ForEach(items) { item in
                            WallpaperTile(item: item, isSelected: selection.contains(item.id))
                                .onTapGesture { toggle(item.id) }
                        }
                    }
                    .padding()
                }
            }
            Divider()
            HStack {
                Text("\(selection.count) selected").foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") { onDone(selection); dismiss() }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(selection.isEmpty)
            }
            .padding()
        }
        .frame(minWidth: 620, minHeight: 460)
        .onAppear { selection = preselected }
    }

    private func toggle(_ id: UUID) {
        if allowsMultiple {
            if let i = selection.firstIndex(of: id) { selection.remove(at: i) } else { selection.append(id) }
        } else {
            selection = [id]
        }
    }
}
