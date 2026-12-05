import Foundation
import Combine

/// User preferences (settings.json). Observers get `$settings` updates; saving is debounced.
@MainActor
final class SettingsManager: ObservableObject {
    @Published var settings = AppSettings() {
        didSet { if settings != oldValue { scheduleSave() } }
    }
    private let store: PersistentStore<AppSettings>
    private var saveWork: DispatchWorkItem?
    var loadWarning: String?

    init(paths: AppPaths) {
        store = PersistentStore(url: paths.settingsFile, backupDirectory: paths.backups)
        if let s = store.load() { settings = s }
        loadWarning = store.loadWarning
    }

    func update(_ change: (inout AppSettings) -> Void) {
        var copy = settings
        change(&copy)
        settings = copy
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.store.save(self.settings) }
        }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }

    func flush() { saveWork?.cancel(); store.save(settings); store.flush() }

    func resetToDefaults() { settings = AppSettings() }
}
