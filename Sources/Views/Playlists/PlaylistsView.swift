import SwiftUI

struct PlaylistsView: View {
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var playlists: PlaylistManager
    @State private var selected: UUID?
    @State private var creating = false
    @State private var name = ""

    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Playlists").font(.title3.weight(.semibold))
                    Spacer()
                    Button { name = ""; creating = true } label: { Image(systemName: "plus") }.help("New Playlist")
                }
                .padding(14)
                Divider()
                if state.data.playlists.isEmpty {
                    EmptyStateView(symbol: "music.note.list", title: "No playlists",
                                   message: "A playlist changes your wallpaper automatically on a schedule.",
                                   actionTitle: "New Playlist") { name = ""; creating = true }
                } else {
                    List(selection: $selected) {
                        ForEach(state.data.playlists) { p in
                            HStack {
                                Image(systemName: playlists.isRunning(p.id) ? "play.circle.fill" : "music.note.list")
                                    .foregroundStyle(playlists.isRunning(p.id) ? Color.green : Color.secondary)
                                VStack(alignment: .leading) {
                                    Text(p.name)
                                    Text("\(p.itemIDs.count) wallpapers").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tag(p.id as UUID?)
                        }
                    }
                }
                Divider()
                ScheduleRulesView().frame(maxHeight: 240)
            }
            .frame(minWidth: 280, idealWidth: 320, maxWidth: 400)
            Group {
                if let id = selected, state.data.playlists.contains(where: { $0.id == id }) {
                    PlaylistDetail(playlistID: id, onDeleted: { selected = nil })
                } else {
                    EmptyStateView(symbol: "music.note.list", title: "Select a playlist", message: "Choose or create a playlist to edit it.")
                }
            }
            .frame(minWidth: 440, maxWidth: .infinity)
        }
        .alert("New Playlist", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Create") { selected = playlists.createPlaylist(name: name, itemIDs: []).id }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct PlaylistDetail: View {
    let playlistID: UUID
    var onDeleted: () -> Void

    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playlists: PlaylistManager
    @State private var picking = false
    @State private var customValue = 20.0
    @State private var customUnit = 60.0   // seconds per unit
    @State private var renaming = false
    @State private var name = ""

    private var playlist: Playlist? { state.data.playlists.first { $0.id == playlistID } }

    var body: some View {
        if let p = playlist {
            VStack(spacing: 0) {
                header(p)
                Divider()
                HStack(alignment: .top, spacing: 0) {
                    itemList(p)
                    Divider()
                    settingsColumn(p).frame(width: 290)
                }
            }
            .sheet(isPresented: $picking) {
                WallpaperPickerSheet(title: "Add to “\(p.name)”", preselected: []) { ids in playlists.add(itemIDs: ids, to: p.id) }
            }
            .alert("Rename Playlist", isPresented: $renaming) {
                TextField("Name", text: $name)
                Button("Rename") { playlists.rename(p.id, to: name) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func header(_ p: Playlist) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading) {
                Text(p.name).font(.title2.weight(.semibold))
                if playlists.isRunning(p.id) {
                    if playlists.isPaused { Text("Paused").font(.caption).foregroundStyle(.orange) }
                    else if let fire = state.data.playlistRuntime[p.id]?.nextFire {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            Text("Next change in \(countdown(fire.timeIntervalSince(ctx.date)))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else { Text("Not running").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if playlists.isRunning(p.id) {
                Button { playlists.previous() } label: { Image(systemName: "backward.fill") }
                Button { playlists.isPaused ? playlists.resume() : playlists.pause() } label: {
                    Image(systemName: playlists.isPaused ? "play.fill" : "pause.fill") }
                Button { playlists.next() } label: { Image(systemName: "forward.fill") }
                Button("Stop") { playlists.stop() }
            } else {
                Button { playlists.start(p.id) } label: { Label("Start", systemImage: "play.fill") }
                    .buttonStyle(.borderedProminent).disabled(p.itemIDs.isEmpty)
            }
            Menu {
                Button("Rename…") { name = p.name; renaming = true }
                Button("Delete Playlist", role: .destructive) { playlists.delete(p.id); onDeleted() }
            } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
        }
        .padding(16)
    }

    private func itemList(_ p: Playlist) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text("Wallpapers (\(p.itemIDs.count))").font(.headline)
                Spacer()
                Button { picking = true } label: { Label("Add", systemImage: "plus") }
            }
            .padding(12)
            if p.itemIDs.isEmpty {
                EmptyStateView(symbol: "photo.on.rectangle", title: "No wallpapers", message: "Add images or videos to this playlist.")
            } else {
                List {
                    ForEach(p.itemIDs, id: \.self) { id in
                        if let item = library.item(id) {
                            HStack {
                                ThumbnailView(item: item, cornerRadius: 6).frame(width: 64, height: 40)
                                Text(item.name).lineLimit(1)
                                Spacer()
                                if library.isMissing(id) { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
                                Button { playlists.remove(itemIDs: [id], from: p.id) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            }
                        } else {
                            Text("Removed wallpaper").foregroundStyle(.secondary)
                        }
                    }
                    .onMove { playlists.move(in: p.id, from: $0, to: $1) }
                }
            }
        }
    }

    private func settingsColumn(_ p: Playlist) -> some View {
        Form {
            Picker("Order", selection: bind(p, \.order)) { ForEach(PlaylistOrder.allCases) { Text($0.title).tag($0) } }
            Picker("When finished", selection: bind(p, \.repeatMode)) { ForEach(PlaylistRepeat.allCases) { Text($0.title).tag($0) } }
            Picker("Change", selection: Binding(
                get: { Playlist.intervalPresets.contains { $0.seconds == p.intervalSeconds } ? p.intervalSeconds : -1 },
                set: { v in var c = p; if v > 0 { c.intervalSeconds = v }; playlists.update(c) })) {
                ForEach(Playlist.intervalPresets, id: \.seconds) { Text($0.title).tag($0.seconds) }
                Text("Custom").tag(-1.0)
            }
            if !Playlist.intervalPresets.contains(where: { $0.seconds == p.intervalSeconds }) {
                HStack {
                    TextField("Every", value: Binding(get: { p.intervalSeconds / customUnit }, set: { v in
                        var c = p; c.intervalSeconds = max(60, v * customUnit); playlists.update(c) }), format: .number)
                        .frame(width: 70)
                    Picker("", selection: $customUnit) {
                        Text("minutes").tag(60.0); Text("hours").tag(3600.0); Text("days").tag(86400.0)
                    }.labelsHidden()
                }
            }
            LabeledSlider(title: "Transition", value: bind(p, \.transitionSeconds), range: 0...10) { String(format: "%.1f s", $0) }
        }
        .formStyle(.grouped)
    }

    private func bind<T>(_ p: Playlist, _ kp: WritableKeyPath<Playlist, T>) -> Binding<T> {
        Binding(get: { p[keyPath: kp] }, set: { v in var c = p; c[keyPath: kp] = v; playlists.update(c) })
    }

    private func countdown(_ s: TimeInterval) -> String {
        let t = max(0, Int(s)); let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
        return h > 0 ? String(format: "%dh %02dm", h, m) : String(format: "%dm %02ds", m, sec)
    }
}

struct ScheduleRulesView: View {
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var playlists: PlaylistManager

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Schedule").font(.headline)
                Spacer()
                Button { if let first = state.data.playlists.first { playlists.addRule(PlaylistScheduleRule(playlistID: first.id)) } } label: { Image(systemName: "plus") }
                    .disabled(state.data.playlists.isEmpty).help("Add a schedule rule")
            }
            if state.data.playlistRules.isEmpty {
                Text("Optionally start different playlists on certain days or times.").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                ForEach(state.data.playlistRules) { r in RuleRow(rule: r) }
            }
        }
        .padding(12)
    }
}

private struct RuleRow: View {
    let rule: PlaylistScheduleRule
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var playlists: PlaylistManager
    private let days = Array(zip([2, 3, 4, 5, 6, 7, 1], ["M", "T", "W", "T", "F", "S", "S"]))

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("", isOn: bind(\.isEnabled)).labelsHidden()
                Picker("", selection: bind(\.playlistID)) {
                    ForEach(state.data.playlists) { Text($0.name).tag($0.id) }
                }.labelsHidden()
                Button { playlists.deleteRule(rule.id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
            }
            HStack(spacing: 3) {
                ForEach(days, id: \.0) { d in
                    Button(d.1) {
                        var r = rule
                        if r.weekdays.contains(d.0) { r.weekdays.remove(d.0) } else { r.weekdays.insert(d.0) }
                        playlists.updateRule(r)
                    }
                    .buttonStyle(.bordered).controlSize(.mini)
                    .tint(rule.weekdays.contains(d.0) ? .accentColor : .secondary)
                }
                Text(rule.weekdays.isEmpty ? "every day" : "").font(.caption2).foregroundStyle(.secondary)
            }
            HStack {
                DatePicker("", selection: timeBinding(\.startMinute), displayedComponents: .hourAndMinute).labelsHidden()
                Text("to")
                DatePicker("", selection: timeBinding(\.endMinute), displayedComponents: .hourAndMinute).labelsHidden()
            }
        }
        .padding(8).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
    }

    private func bind<T>(_ kp: WritableKeyPath<PlaylistScheduleRule, T>) -> Binding<T> {
        Binding(get: { rule[keyPath: kp] }, set: { v in var r = rule; r[keyPath: kp] = v; playlists.updateRule(r) })
    }

    private func timeBinding(_ kp: WritableKeyPath<PlaylistScheduleRule, Int>) -> Binding<Date> {
        Binding(get: {
            let m = rule[keyPath: kp]
            return Calendar.current.date(bySettingHour: min(m / 60, 23), minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            var r = rule; r[keyPath: kp] = (c.hour ?? 0) * 60 + (c.minute ?? 0); playlists.updateRule(r)
        })
    }
}
