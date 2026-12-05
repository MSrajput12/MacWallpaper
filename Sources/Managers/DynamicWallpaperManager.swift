import Foundation
import Combine

/// Pure schedule maths for time-of-day wallpapers (unit tested).
enum DynamicTimeline {
    struct Sun { var sunrise: Date?; var sunset: Date? }

    static func fireDates(entries: [DynamicEntry], on day: Date, calendar: Calendar, sun: Sun) -> [(entry: DynamicEntry, fireDate: Date)] {
        let start = calendar.startOfDay(for: day)
        let sunrise = sun.sunrise ?? start.addingTimeInterval(6 * 3600)
        let sunset = sun.sunset ?? start.addingTimeInterval(18 * 3600)
        let result: [(entry: DynamicEntry, fireDate: Date)] = entries.map { e in
            switch e.trigger {
            case .clock(let minute): return (e, start.addingTimeInterval(Double(minute) * 60))
            case .sunrise(let off): return (e, sunrise.addingTimeInterval(Double(off) * 60))
            case .sunset(let off): return (e, sunset.addingTimeInterval(Double(off) * 60))
            }
        }
        return result.sorted { $0.fireDate < $1.fireDate }
    }

    static func current(entries: [DynamicEntry], at date: Date, calendar: Calendar, sunProvider: (Date) -> Sun) -> DynamicEntry? {
        guard !entries.isEmpty else { return nil }
        let today = fireDates(entries: entries, on: date, calendar: calendar, sun: sunProvider(date))
        if let hit = today.last(where: { $0.fireDate <= date }) { return hit.entry }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        return fireDates(entries: entries, on: yesterday, calendar: calendar, sun: sunProvider(yesterday)).last?.entry
    }

    static func nextFire(entries: [DynamicEntry], after date: Date, calendar: Calendar, sunProvider: (Date) -> Sun) -> Date? {
        guard !entries.isEmpty else { return nil }
        let today = fireDates(entries: entries, on: date, calendar: calendar, sun: sunProvider(date))
        if let n = today.first(where: { $0.fireDate > date }) { return n.fireDate }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
        return fireDates(entries: entries, on: tomorrow, calendar: calendar, sun: sunProvider(tomorrow)).first?.fireDate
    }
}

@MainActor
final class DynamicWallpaperManager: ObservableObject {
    private let library: LibraryStore
    private let state: StateStore
    private let settings: SettingsManager
    private let coordinator: WallpaperCoordinator
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator) {
        self.library = library; self.state = state; self.settings = settings; self.coordinator = coordinator
        let nc = NotificationCenter.default
        for name in [Notification.Name.NSSystemTimeZoneDidChange, Notification.Name.NSSystemClockDidChange] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.reevaluate() }
            })
        }
    }

    deinit {
        for o in observers { NotificationCenter.default.removeObserver(o) }
        timer?.invalidate()
    }

    // MARK: CRUD

    @discardableResult
    func createSet(name: String) -> DynamicWallpaperSet {
        var s = DynamicWallpaperSet(name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Dynamic Wallpaper" : name)
        s.location = nil
        state.mutate { $0.dynamicSets.append(s) }
        return s
    }

    func updateSet(_ s: DynamicWallpaperSet) {
        state.mutate { d in if let i = d.dynamicSets.firstIndex(where: { $0.id == s.id }) { d.dynamicSets[i] = s } }
        if isActive(s.id) { reevaluate() }
    }

    func deleteSet(_ id: UUID) {
        if isActive(id) { deactivate() }
        state.mutate { $0.dynamicSets.removeAll { $0.id == id } }
    }

    // MARK: Activation

    func isActive(_ id: UUID) -> Bool { state.data.active.source == .dynamic(id) }

    func activate(_ id: UUID) {
        guard state.data.dynamicSets.contains(where: { $0.id == id }) else { return }
        state.mutate { $0.active.source = .dynamic(id) }
        reevaluate()
    }

    func deactivate() {
        timer?.invalidate(); timer = nil
        if case .dynamic = state.data.active.source {
            let cur = coordinator.currentItemID
            state.mutate { $0.active.source = cur.map { .item($0) } ?? .none }
        }
    }

    // MARK: Timeline

    private func location(for set: DynamicWallpaperSet) -> (GeoLocation, TimeZone)? {
        if let l = set.location { return (l, TimeZone.current) }
        if let c = CityDatabase.guess(for: .current) {
            return (GeoLocation(latitude: c.latitude, longitude: c.longitude, name: c.name), TimeZone(identifier: c.timeZoneID) ?? .current)
        }
        return nil
    }

    private func sun(for set: DynamicWallpaperSet, on date: Date) -> DynamicTimeline.Sun {
        guard let (loc, tz) = location(for: set) else { return .init(sunrise: nil, sunset: nil) }
        let t = SolarCalculator.sunTimes(on: date, latitude: loc.latitude, longitude: loc.longitude, timeZone: tz)
        return .init(sunrise: t.sunrise, sunset: t.sunset)
    }

    private func validEntries(_ set: DynamicWallpaperSet) -> [DynamicEntry] {
        set.entries.filter { library.item($0.itemID) != nil && !library.isMissing($0.itemID) }
    }

    func resolvedTimeline(for set: DynamicWallpaperSet, on date: Date) -> [(entry: DynamicEntry, fireDate: Date)] {
        DynamicTimeline.fireDates(entries: validEntries(set), on: date, calendar: .current, sun: sun(for: set, on: date))
    }

    func currentEntry(for set: DynamicWallpaperSet, at date: Date) -> DynamicEntry? {
        DynamicTimeline.current(entries: validEntries(set), at: date, calendar: .current) { self.sun(for: set, on: $0) }
    }

    // MARK: Driving

    func restoreAfterLaunch() { reevaluate() }

    func reevaluate() {
        timer?.invalidate(); timer = nil
        guard case .dynamic(let id) = state.data.active.source,
              let set = state.data.dynamicSets.first(where: { $0.id == id }) else { return }
        let now = Date()
        if let entry = currentEntry(for: set, at: now) {
            if coordinator.currentItemID != entry.itemID {
                coordinator.apply(itemID: entry.itemID, effects: nil, target: .all, source: .dynamic(id), transition: set.transitionSeconds)
            }
        }
        let entries = validEntries(set)
        if let next = DynamicTimeline.nextFire(entries: entries, after: now, calendar: .current, sunProvider: { self.sun(for: set, on: $0) }) {
            timer = SchedulerTimer.schedule(at: next.addingTimeInterval(1)) { [weak self] in self?.reevaluate() }
        }
    }
}
