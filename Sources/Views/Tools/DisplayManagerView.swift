import SwiftUI

struct DisplayManagerView: View {
    @EnvironmentObject private var displays: DisplayManager
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var settings: SettingsManager
    @State private var pickingFor: DisplayTarget?
    @State private var selected: String?

    private var mirror: Bool { state.data.active.mirrorAllDisplays }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Displays").font(.title2.weight(.semibold))
                Toggle("Use the same wallpaper on all displays", isOn: Binding(get: { mirror }, set: { coordinator.setMirrorAll($0) }))
                    .toggleStyle(.switch)
                Text(mirror ? "One wallpaper is shown on every connected display. Turn this off to choose a different wallpaper and effects for each display."
                            : "Each display can have its own wallpaper and effects. Displays without their own choice use the default wallpaper.")
                    .font(.callout).foregroundStyle(.secondary)

                // Arrangement (relative layout from NSScreen frames)
                ArrangementView(displays: displays.displays, selected: $selected, itemFor: { id in
                    coordinator.assignment(for: id).flatMap { library.item($0.itemID) }
                })
                .frame(height: 200)

                ForEach(displays.displays, id: \.id) { d in
                    DisplayCard(display: d, isSelected: selected == d.id, pick: { pickingFor = .display(d.id) })
                        .onTapGesture { selected = d.id }
                }
                if displays.displays.isEmpty { Text("No displays detected.").foregroundStyle(.secondary) }
                if mirror {
                    Button("Choose Wallpaper for All Displays…") { pickingFor = .all }
                }
                Text("Displays are remembered by their system identifier, so assignments return when a monitor is reconnected. Per-display behaviour with several physical monitors needs testing on your hardware.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(Theme.contentPadding)
        }
        .sheet(item: Binding(get: { pickingFor.map { TargetBox(target: $0) } }, set: { pickingFor = $0?.target })) { box in
            WallpaperPickerSheet(title: "Choose Wallpaper", allowsMultiple: false) { ids in
                if let id = ids.first { coordinator.apply(itemID: id, effects: settings.settings.defaultEffects, target: box.target) }
            }
        }
    }
}

private struct TargetBox: Identifiable { let target: DisplayTarget; var id: String { "\(target)" } }

private struct DisplayCard: View {
    let display: DisplayInfo
    let isSelected: Bool
    let pick: () -> Void
    @EnvironmentObject private var coordinator: WallpaperCoordinator
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var state: StateStore

    var body: some View {
        let a = coordinator.assignment(for: display.id)
        let item = a.flatMap { library.item($0.itemID) }
        HStack(spacing: 14) {
            ZStack { if let item { ThumbnailView(item: item, cornerRadius: 8) } else { RoundedRectangle(cornerRadius: 8).fill(.quaternary) } }
                .aspectRatio(display.aspectRatio, contentMode: .fit).frame(width: 140, height: 90)
            VStack(alignment: .leading, spacing: 4) {
                Text(display.name + (display.isMain ? " (Main)" : "")).font(.headline)
                Text("\(display.resolutionLabel) · scale \(String(format: "%.0f", display.scale))×").font(.caption).foregroundStyle(.secondary)
                Text(item?.name ?? "No wallpaper set by MacWallpaper").font(.callout)
            }
            Spacer()
            if !state.data.active.mirrorAllDisplays {
                Button("Choose…", action: pick)
                if state.data.active.perDisplay[display.id] != nil {
                    Button("Use Default") { coordinator.clear(target: .display(display.id)) }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2))
    }
}

private struct ArrangementView: View {
    let displays: [DisplayInfo]
    @Binding var selected: String?
    let itemFor: (String) -> WallpaperItem?

    var body: some View {
        GeometryReader { geo in
            let union = displays.reduce(CGRect.null) { $0.union($1.frame) }
            let scale = union.isNull || union.width == 0 ? 1 : min(geo.size.width / union.width, geo.size.height / union.height) * 0.9
            ZStack {
                ForEach(displays, id: \.id) { d in
                    let w = d.frame.width * scale, h = d.frame.height * scale
                    RoundedRectangle(cornerRadius: 4)
                        .fill(selected == d.id ? Color.accentColor.opacity(0.35) : Color.secondary.opacity(0.25))
                        .overlay(Text(d.name).font(.caption2).padding(2), alignment: .center)
                        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary))
                        .frame(width: w, height: h)
                        .position(x: geo.size.width / 2 + (d.frame.midX - union.midX) * scale,
                                  y: geo.size.height / 2 - (d.frame.midY - union.midY) * scale)
                        .onTapGesture { selected = d.id }
                }
            }
        }
    }
}
