import Foundation
import Combine

/// Pure helpers for ordering and rule matching (unit tested).
enum PlaylistSequencer {
    /// Shuffles without letting the first element equal `avoidFirst` (no immediate repeat across reshuffles).
    static func shuffled(_ ids: [UUID], avoidFirst: UUID?) -> [UUID] {
        var out = ids.shuffled()
        if ids.count > 1, let a = avoidFirst, out.first == a, let swap = out.indices.dropFirst().first {
            out.swapAt(0, swap)
        }
        return out
    }

    /// nil = playlist ended (repeat off).
    static func nextIndex(current: Int, count: Int, step: Int, repeatMode: PlaylistRepeat) -> (index: Int, wrapped: Bool)? {
        guard count > 0 else { return nil }
        if repeatMode == .singleItem { return (min(max(current, 0), count - 1), false) }
        let n = current + step
        if n >= count { return repeatMode == .playlist ? (0, true) : nil }
        if n < 0 { return repeatMode == .off ? (0, false) : (count - 1, true) }
        return (n, false)
    }
}

enum PlaylistRuleMatcher {
    static func matches(_ rule: PlaylistScheduleRule, at date: Date, calendar: Calendar) -> Bool {
        guard rule.isEnabled else { return false }
        let c = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let weekday = c.weekday ?? 1
        let s = rule.startMinute, e = rule.endMinute
        if s <= e {
            return (rule.weekdays.isEmpty || rule.weekdays.contains(weekday)) && minute >= s && minute < e
        }
        // Overnight window: the part after midnight belongs to the previous day's rule.
        if minute >= s { return rule.weekdays.isEmpty || rule.weekdays.contains(weekday) }
        if minute < e {
            let prev = weekday == 1 ? 7 : weekday - 1
            return rule.weekdays.isEmpty || rule.weekdays.contains(prev)
        }
        return false
    }
}

@MainActor
final class PlaylistManager: ObservableObject {
    private let library: LibraryStore
    private let state: StateStore
    private let settings: SettingsManager
    private let coordinator: WallpaperCoordinator
    private var timer: Timer?
    private var ruleTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init(library: LibraryStore, state: StateStore, settings: SettingsManager, coordinator: WallpaperCoordinator) {
        self.library = library; self.state = state; self.settings = settings; self.coordinator = coordinator
        // Stop driving when something else takes the desktop.
        state.$data.map { $0.active.source }.removeDuplicates().sink { [weak self] src in
            guard let self else { return }
            if case .playlist = src { return }
            self.timer?.invalidate(); self.timer = nil
        }.store(in: &cancellables)
        state.$data.map { $0.playlistRules.contains { $0.isEnabled } }.removeDuplicates().sink { [weak self] any in
            self?.armRuleTimer(enabled: any)
        }.store(in: &cancellables)
    }

    deinit { timer?.invalidate(); ruleTimer?.invalidate() }

    var activePlaylistID: UUID? { if case .playlist(let id) = state.data.active.source { return id }; return nil }
    var isPaused: Bool { activePlaylistID.flatMap { state.data.playlistRuntime[$0]?.isPaused } ?? false }
    func isRunning(_ id: UUID) -> Bool { activePlaylistID == id }

    // MARK: CRUD

    @discardableResult
    func createPlaylist(name: String, itemIDs: [UUID]) -> Playlist {
        var p = Playlist(name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Playlist" : name)
        p.itemIDs = itemIDs
        state.mutate { $0.playlists.append(p) }
        return p
    }

    func update(_ p: Playlist) {
        state.mutate { d in if let i = d.playlists.firstIndex(where: { $0.id == p.id }) { d.playlists[i] = p } }
        if isRunning(p.id) { armTimer(for: p.id) }
    }

    func rename(_ id: UUID, to name: String) {
        let t = name.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        state.mutate { d in if let i = d.playlists.firstIndex(where: { $0.id == id }) { d.playlists[i].name = t } }
    }

    func delete(_ id: UUID) {
        if isRunning(id) { stop() }
        state.mutate { d in
            d.playlists.removeAll { $0.id == id }
            d.playlistRuntime[id] = nil
            d.playlistRules.removeAll { $0.playlistID == id }
        }
    }

    func add(itemIDs: [UUID], to id: UUID) {
        state.mutate { d in
            guard let i = d.playlists.firstIndex(where: { $0.id == id }) else { return }
            for x in itemIDs where !d.playlists[i].itemIDs.contains(x) { d.playlists[i].itemIDs.append(x) }
            d.playlistRuntime[id]?.shuffleOrder = []
        }
    }

    func remove(itemIDs: [UUID], from id: UUID) {
        let s = Set(itemIDs)
        state.mutate { d in
            guard let i = d.playlists.firstIndex(where: { $0.id == id }) else { return }
            d.playlists[i].itemIDs.removeAll { s.contains($0) }
            d.playlistRuntime[id]?.shuffleOrder = []
        }
    }

    func move(in id: UUID, from: IndexSet, to: Int) {
        state.mutate { d in
            guard let i = d.playlists.firstIndex(where: { $0.id == id }) else { return }
            d.playlists[i].itemIDs.move(fromOffsets: from, toOffset: to)
        }
    }

    // MARK: Playback

    private func playlist(_ id: UUID) -> Playlist? { state.data.playlists.first { $0.id == id } }

    private func validIDs(_ p: Playlist) -> [UUID] {
        p.itemIDs.filter { library.item($0) != nil && !library.isMissing($0) }
    }

    private func order(for p: Playlist, avoidFirst: UUID? = nil, forceReshuffle: Bool = false) -> [UUID] {
        let valid = validIDs(p)
        guard p.order == .shuffle else { return valid }
        let cur = state.data.playlistRuntime[p.id]?.shuffleOrder ?? []
        if !forceReshuffle, Set(cur) == Set(valid), !cur.isEmpty { return cur }
        let o = PlaylistSequencer.shuffled(valid, avoidFirst: avoidFirst)
        state.mutate { $0.playlistRuntime[p.id, default: PlaylistRuntime()].shuffleOrder = o }
        return o
    }

    func start(_ id: UUID) {
        guard let p = playlist(id) else { return }
        let o = order(for: p, avoidFirst: coordinator.currentItemID, forceReshuffle: p.order == .shuffle)
        guard !o.isEmpty else { return }
        state.mutate { $0.playlistRuntime[id] = PlaylistRuntime(currentIndex: 0, shuffleOrder: p.order == .shuffle ? o : [], nextFire: nil, isPaused: false, remainingWhenPaused: nil) }
        show(index: 0, in: p, order: o)
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if case .playlist = state.data.active.source {
            let cur = coordinator.currentItemID
            state.mutate { $0.active.source = cur.map { .item($0) } ?? .none }
        }
    }

    func pause() {
        guard let id = activePlaylistID, var rt = state.data.playlistRuntime[id], !rt.isPaused else { return }
        rt.remainingWhenPaused = max(1, (rt.nextFire ?? Date()).timeIntervalSinceNow)
        rt.isPaused = true; rt.nextFire = nil
        timer?.invalidate(); timer = nil
        state.mutate { $0.playlistRuntime[id] = rt }
    }

    func resume() {
        guard let id = activePlaylistID, var rt = state.data.playlistRuntime[id], rt.isPaused, let p = playlist(id) else { return }
        rt.isPaused = false
        rt.nextFire = Date().addingTimeInterval(rt.remainingWhenPaused ?? p.intervalSeconds)
        rt.remainingWhenPaused = nil
        state.mutate { $0.playlistRuntime[id] = rt }
        armTimer(for: id)
    }

    func next() { advance(step: 1) }
    func previous() { advance(step: -1) }

    private func advance(step: Int) {
        guard let id = activePlaylistID, let p = playlist(id) else { return }
        var rt = state.data.playlistRuntime[id] ?? PlaylistRuntime()
        var o = order(for: p)
        guard !o.isEmpty else { stop(); return }
        let cur = min(rt.currentIndex, o.count - 1)
        guard let n = PlaylistSequencer.nextIndex(current: cur, count: o.count, step: step, repeatMode: p.repeatMode) else {
            stop(); return   // "play once": leave the last wallpaper in place
        }
        if n.wrapped && p.order == .shuffle && step > 0 {
            o = order(for: p, avoidFirst: o.last, forceReshuffle: true)
        }
        rt = state.data.playlistRuntime[id] ?? rt
        show(index: n.index, in: p, order: o)
    }

    private func show(index: Int, in p: Playlist, order o: [UUID]) {
        let itemID = o[index]
        if coordinator.currentItemID != itemID || state.data.active.source != .playlist(p.id) {
            if coordinator.currentItemID == itemID {
                state.mutate { $0.active.source = .playlist(p.id) }   // same wallpaper: don't reload it
            } else {
                coordinator.apply(itemID: itemID, effects: nil, target: .all, source: .playlist(p.id), transition: p.transitionSeconds)
            }
        }
        state.mutate { d in
            var rt = d.playlistRuntime[p.id] ?? PlaylistRuntime()
            rt.currentIndex = index
            rt.isPaused = false
            rt.nextFire = Date().addingTimeInterval(p.intervalSeconds)
            d.playlistRuntime[p.id] = rt
        }
        armTimer(for: p.id)
    }

    private func armTimer(for id: UUID) {
        timer?.invalidate(); timer = nil
        guard let rt = state.data.playlistRuntime[id], !rt.isPaused, let fire = rt.nextFire else { return }
        timer = SchedulerTimer.schedule(at: max(fire, Date().addingTimeInterval(0.5))) { [weak self] in
            guard let self, self.activePlaylistID == id else { return }
            self.advance(step: 1)
        }
    }

    func restoreAfterLaunch() { reevaluate() }

    /// After launch/wake: continue where we were. If the interval elapsed while asleep, advance exactly once.
    func reevaluate() {
        evaluateRules(now: Date())
        guard let id = activePlaylistID, let rt = state.data.playlistRuntime[id], !rt.isPaused else { return }
        if let fire = rt.nextFire, fire <= Date() { advance(step: 1) } else { armTimer(for: id) }
    }

    // MARK: Rules

    func addRule(_ r: PlaylistScheduleRule) { state.mutate { $0.playlistRules.append(r) } }
    func updateRule(_ r: PlaylistScheduleRule) {
        state.mutate { d in if let i = d.playlistRules.firstIndex(where: { $0.id == r.id }) { d.playlistRules[i] = r } }
    }
    func deleteRule(_ id: UUID) { state.mutate { $0.playlistRules.removeAll { $0.id == id } } }

    func evaluateRules(now: Date) {
        guard let rule = state.data.playlistRules.first(where: { PlaylistRuleMatcher.matches($0, at: now, calendar: .current) }),
              playlist(rule.playlistID) != nil else { return }
        if activePlaylistID != rule.playlistID { start(rule.playlistID) }
    }

    private func armRuleTimer(enabled: Bool) {
        ruleTimer?.invalidate(); ruleTimer = nil
        guard enabled else { return }
        let now = Date()
        let nextMinute = Date(timeIntervalSince1970: (floor(now.timeIntervalSince1970 / 60) + 1) * 60)
        ruleTimer = SchedulerTimer.schedule(at: nextMinute) { [weak self] in
            guard let self else { return }
            self.evaluateRules(now: Date())
            self.armRuleTimer(enabled: self.state.data.playlistRules.contains { $0.isEnabled })
        }
    }
}
