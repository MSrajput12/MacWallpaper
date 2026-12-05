import SwiftUI

struct DynamicSetsSection: View {
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var dynamic: DynamicWallpaperManager
    @State private var creating = false
    @State private var name = ""
    @State private var quickPick = false
    @State private var expanded: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Day & Night Wallpapers",
                              subtitle: "Switch wallpapers automatically by time of day or by sunrise and sunset. Works offline.")
                Spacer()
                Button { quickPick = true } label: { Label("Quick Day/Night Set", systemImage: "wand.and.stars") }
                    .disabled(library.items.filter { $0.kind == .image }.count < 2)
                Button { name = ""; creating = true } label: { Label("New Set", systemImage: "plus") }
            }
            if state.data.dynamicSets.isEmpty {
                Text("No sets yet. Create one and assign wallpapers to times such as Morning, Afternoon, Evening and Night.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(state.data.dynamicSets) { s in
                DynamicSetCard(setID: s.id, expanded: Binding(get: { expanded == s.id }, set: { expanded = $0 ? s.id : nil }))
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .alert("New Dynamic Set", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Create") { expanded = dynamic.createSet(name: name).id }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $quickPick) {
            WallpaperPickerSheet(title: "Pick up to 4 wallpapers (morning, afternoon, evening, night)", kindFilter: .all, allowsMultiple: true) { ids in
                var set = dynamic.createSet(name: "Day & Night")
                let labels = ["Morning", "Afternoon", "Evening", "Night"]
                let triggers: [DynamicTrigger] = [.sunrise(offsetMinutes: 0), .clock(minute: 12 * 60), .sunset(offsetMinutes: -60), .sunset(offsetMinutes: 60)]
                for (i, id) in ids.prefix(4).enumerated() {
                    set.entries.append(DynamicEntry(itemID: id, label: labels[i], trigger: triggers[i]))
                }
                dynamic.updateSet(set); expanded = set.id
            }
        }
    }
}

private struct DynamicSetCard: View {
    let setID: UUID
    @Binding var expanded: Bool
    @EnvironmentObject private var state: StateStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var dynamic: DynamicWallpaperManager
    @State private var picking = false
    @State private var locError: String?
    @State private var locating = false
    @StateObject private var locator = LocationProvider()

    private var set: DynamicWallpaperSet? { state.data.dynamicSets.first { $0.id == setID } }

    var body: some View {
        if let s = set {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button { expanded.toggle() } label: { Image(systemName: expanded ? "chevron.down" : "chevron.right") }.buttonStyle(.borderless)
                    Text(s.name).font(.headline)
                    Text("\(s.entries.count) times").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("Active", isOn: Binding(get: { dynamic.isActive(s.id) },
                                                    set: { $0 ? dynamic.activate(s.id) : dynamic.deactivate() }))
                        .toggleStyle(.switch).disabled(s.entries.isEmpty)
                }
                timeline(s)
                if expanded { editor(s) }
            }
            .padding(12).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    // 24-hour bar with markers and the current entry highlighted
    private func timeline(_ s: DynamicWallpaperSet) -> some View {
        let now = Date()
        let tl = dynamic.resolvedTimeline(for: s, on: now)
        let cur = dynamic.currentEntry(for: s, at: now)
        let start = Calendar.current.startOfDay(for: now)
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(LinearGradient(colors: [.indigo, .orange, .yellow, .orange, .indigo], startPoint: .leading, endPoint: .trailing).opacity(0.35))
                    ForEach(tl, id: \.entry.id) { e in
                        let x = geo.size.width * CGFloat(e.fireDate.timeIntervalSince(start) / 86400)
                        Rectangle().fill(e.entry.id == cur?.id ? Color.accentColor : Color.primary.opacity(0.6)).frame(width: 3)
                            .offset(x: min(max(x, 0), geo.size.width - 3))
                    }
                    let nx = geo.size.width * CGFloat(now.timeIntervalSince(start) / 86400)
                    Circle().fill(.white).frame(width: 8, height: 8).offset(x: nx - 4).shadow(radius: 1)
                }
            }
            .frame(height: 16)
            HStack(spacing: 10) {
                ForEach(tl, id: \.entry.id) { e in
                    Text("\(e.entry.label) \(e.fireDate.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2).foregroundStyle(e.entry.id == cur?.id ? Color.accentColor : .secondary)
                }
            }
        }
    }

    private func editor(_ s: DynamicWallpaperSet) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(s.entries) { e in entryRow(s, e) }
            HStack {
                Button("Add Time…") { picking = true }
                Spacer()
                Button("Delete Set", role: .destructive) { dynamic.deleteSet(s.id) }
            }
            Divider()
            LabeledSlider(title: "Transition", value: Binding(get: { s.transitionSeconds }, set: { v in var c = s; c.transitionSeconds = v; dynamic.updateSet(c) }), range: 0...15) { String(format: "%.0f s", $0) }
            locationEditor(s)
        }
        .sheet(isPresented: $picking) {
            WallpaperPickerSheet(title: "Choose wallpaper for a new time", allowsMultiple: false) { ids in
                guard let id = ids.first else { return }
                var c = s
                c.entries.append(DynamicEntry(itemID: id, label: "Time \(c.entries.count + 1)", trigger: .clock(minute: 9 * 60)))
                dynamic.updateSet(c)
            }
        }
    }

    private func entryRow(_ s: DynamicWallpaperSet, _ e: DynamicEntry) -> some View {
        HStack(spacing: 10) {
            if let item = library.item(e.itemID) { ThumbnailView(item: item, cornerRadius: 6).frame(width: 64, height: 40) }
            else { RoundedRectangle(cornerRadius: 6).fill(.quaternary).frame(width: 64, height: 40) }
            TextField("Label", text: Binding(get: { e.label }, set: { v in mutate(s, e) { $0.label = v } })).frame(width: 110)
            Picker("", selection: Binding(get: { kind(e.trigger) }, set: { k in mutate(s, e) { $0.trigger = make(k, minutes: minutes(e.trigger)) } })) {
                Text("Clock time").tag(0); Text("Sunrise ±").tag(1); Text("Sunset ±").tag(2)
            }.labelsHidden().frame(width: 120)
            if kind(e.trigger) == 0 {
                DatePicker("", selection: Binding(get: { dateFor(minutes(e.trigger)) }, set: { d in
                    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                    mutate(s, e) { $0.trigger = .clock(minute: (c.hour ?? 0) * 60 + (c.minute ?? 0)) } }), displayedComponents: .hourAndMinute).labelsHidden()
            } else {
                Stepper("\(minutes(e.trigger)) min", value: Binding(get: { minutes(e.trigger) }, set: { v in
                    mutate(s, e) { $0.trigger = make(kind(e.trigger), minutes: v) } }), in: -360...360, step: 15)
                    .frame(width: 150)
            }
            Spacer()
            Button { var c = s; c.entries.removeAll { $0.id == e.id }; dynamic.updateSet(c) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
        }
    }

    private func locationEditor(_ s: DynamicWallpaperSet) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Location for sunrise & sunset").font(.subheadline.weight(.semibold))
            HStack {
                Picker("City", selection: Binding(get: { s.location?.name ?? "" }, set: { n in
                    var c = s
                    if let city = CityDatabase.cities.first(where: { $0.name == n }) { c.location = GeoLocation(latitude: city.latitude, longitude: city.longitude, name: city.name) } else { c.location = nil }
                    dynamic.updateSet(c) })) {
                    Text("Automatic (time zone)").tag("")
                    ForEach(CityDatabase.cities) { Text($0.name + ", " + $0.country).tag($0.name) }
                }.frame(width: 300)
                Button(locating ? "Locating…" : "Use My Current Location") { locate(s) }.disabled(locating)
            }
            HStack {
                Text("Lat"); TextField("", value: Binding(get: { s.location?.latitude ?? 0 }, set: { v in var c = s; c.location = GeoLocation(latitude: v, longitude: c.location?.longitude ?? 0, name: "Custom"); dynamic.updateSet(c) }), format: .number).frame(width: 80)
                Text("Lon"); TextField("", value: Binding(get: { s.location?.longitude ?? 0 }, set: { v in var c = s; c.location = GeoLocation(latitude: c.location?.latitude ?? 0, longitude: v, name: "Custom"); dynamic.updateSet(c) }), format: .number).frame(width: 80)
            }
            Text("Sunrise/sunset are computed on this Mac from the coordinates – no internet. Your location is only requested if you press “Use My Current Location”, and is never uploaded.")
                .font(.caption).foregroundStyle(.secondary)
            if let e = locError { Text(e).font(.caption).foregroundStyle(.orange) }
        }
    }

    private func locate(_ s: DynamicWallpaperSet) {
        locating = true; locError = nil
        Task {
            do {
                var loc = try await locator.requestOnce()
                if loc.name == nil { loc.name = "Current location" }
                var c = s; c.location = loc; dynamic.updateSet(c)
            } catch { locError = error.localizedDescription }
            locating = false
        }
    }

    // helpers
    private func mutate(_ s: DynamicWallpaperSet, _ e: DynamicEntry, _ change: (inout DynamicEntry) -> Void) {
        var c = s
        if let i = c.entries.firstIndex(where: { $0.id == e.id }) { change(&c.entries[i]) }
        dynamic.updateSet(c)
    }
    private func kind(_ t: DynamicTrigger) -> Int { switch t { case .clock: return 0; case .sunrise: return 1; case .sunset: return 2 } }
    private func minutes(_ t: DynamicTrigger) -> Int { switch t { case .clock(let m): return m; case .sunrise(let o): return o; case .sunset(let o): return o } }
    private func make(_ k: Int, minutes: Int) -> DynamicTrigger {
        switch k { case 1: return .sunrise(offsetMinutes: minutes); case 2: return .sunset(offsetMinutes: minutes); default: return .clock(minute: max(0, min(minutes, 1439))) }
    }
    private func dateFor(_ m: Int) -> Date { Calendar.current.date(bySettingHour: min(m / 60, 23), minute: m % 60, second: 0, of: Date()) ?? Date() }
}
