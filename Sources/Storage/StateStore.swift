import Foundation
import Combine

/// Persisted runtime state: active wallpaper per display, playlists, dynamic sets, profiles, WOTD.
@MainActor
final class StateStore: ObservableObject {
    @Published var data = StateData()
    let paths: AppPaths
    private let store: PersistentStore<StateData>
    private var saveWork: DispatchWorkItem?
    var loadWarning: String?

    init(paths: AppPaths) {
        self.paths = paths
        self.store = PersistentStore(url: paths.stateFile, backupDirectory: paths.backups)
    }

    func load() -> StateData {
        let d = store.load() ?? StateData()
        loadWarning = store.loadWarning
        return d
    }

    func adopt(_ d: StateData) { data = d }

    /// Mutate and persist.
    func mutate(_ change: (inout StateData) -> Void) {
        var copy = data
        change(&copy)
        data = copy
        scheduleSave()
    }

    func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.saveNow() }
        }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    func saveNow(backup: Bool = false) {
        saveWork?.cancel()
        store.save(data, makeBackup: backup)
    }

    func flush() { saveNow(); store.flush() }
}
