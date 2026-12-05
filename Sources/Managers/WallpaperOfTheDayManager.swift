import Foundation

@MainActor
final class WallpaperOfTheDayManager: ObservableObject {
    @Published private(set) var todaysItemID: UUID?

    private let library: LibraryStore
    private let state: StateStore
    private let settings: SettingsManager
    private let coordinator: WallpaperCoordinator
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator) {
        self.library = library; self.state = state; self.settings = settings; self.coordinator = coordinator
        observer = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reevaluate() }
        }
        syncPublished()
    }

    deinit {
        if let o = observer { NotificationCenter.default.removeObserver(o) }
        timer?.invalidate()
    }

    var canGoPrevious: Bool { state.data.wotd.index > 0 }

    private func candidates() -> [WallpaperItem] {
        let w = settings.settings.wotd
        let all = library.items.filter { !library.isMissing($0.id) }
        switch w.source {
        case .library: return all
        case .favorites: return all.filter { $0.isFavorite }
        case .collection(let cid):
            guard let c = library.collections.first(where: { $0.id == cid }) else { return [] }
            let set = Set(c.itemIDs); return all.filter { set.contains($0.id) }
        case .manual:
            if let m = w.manualItemID, let item = library.item(m) { return [item] }
            return []
        }
    }

    private func syncPublished() {
        let d = state.data.wotd
        todaysItemID = d.history.indices.contains(d.index) ? d.history[d.index] : nil
    }

    private func draw(avoiding: UUID?) -> UUID? {
        let c = candidates()
        guard !c.isEmpty else { return nil }
        if settings.settings.wotd.source == .manual { return c.first?.id }
        let pool = c.count > 1 ? c.filter { $0.id != avoiding } : c
        return pool.randomElement()?.id
    }

    /// Picks today's wallpaper once per day (stable for the whole day).
    func ensureToday() {
        let key = Date().dayKey
        var d = state.data.wotd
        if d.dayKey == key, d.history.indices.contains(d.index), library.item(d.history[d.index]) != nil {
            syncPublished(); return
        }
        let prev = d.history.last
        guard let pick = draw(avoiding: prev) else { todaysItemID = nil; return }
        d.dayKey = key
        d.history.append(pick)
        if d.history.count > 60 { d.history.removeFirst(d.history.count - 60) }
        d.index = d.history.count - 1
        state.mutate { $0.wotd = d }
        syncPublished()
    }

    func next() {
        var d = state.data.wotd
        if d.index + 1 < d.history.count { d.index += 1 }
        else if let pick = draw(avoiding: d.history.last) { d.history.append(pick); d.index = d.history.count - 1 }
        state.mutate { $0.wotd = d }
        syncPublished()
    }

    func previous() {
        var d = state.data.wotd
        guard d.index > 0 else { return }
        d.index -= 1
        state.mutate { $0.wotd = d }
        syncPublished()
    }

    func setManual(_ id: UUID) {
        settings.update { $0.wotd.manualItemID = id; $0.wotd.source = .manual }
        var d = state.data.wotd
        d.dayKey = Date().dayKey
        d.history.append(id); d.index = d.history.count - 1
        state.mutate { $0.wotd = d }
        syncPublished()
    }

    func applyToday() {
        ensureToday()
        guard let id = todaysItemID else { return }
        coordinator.apply(itemID: id, effects: nil, target: .all, source: .wallpaperOfTheDay, transition: 2)
    }

    /// Day rollover: pick a new wallpaper; apply it when the user enabled automatic daily application.
    func reevaluate() {
        timer?.invalidate(); timer = nil
        guard settings.settings.wotd.isEnabled else { syncPublished(); return }
        let before = state.data.wotd.dayKey
        ensureToday()
        if settings.settings.wotd.applyAutomatically, before != state.data.wotd.dayKey { applyToday() }
        let cal = Calendar.current
        if let midnight = cal.nextDate(after: Date(), matching: DateComponents(hour: 0, minute: 0, second: 5), matchingPolicy: .nextTime) {
            timer = SchedulerTimer.schedule(at: midnight) { [weak self] in self?.reevaluate() }
        }
    }
}
