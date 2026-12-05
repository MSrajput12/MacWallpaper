import Foundation
import AppKit
import ServiceManagement

@MainActor
final class StartupManager: ObservableObject {
    @Published private(set) var statusText: String = "Unknown"
    @Published private(set) var requiresApproval: Bool = false

    init() {
        refresh()
    }

    var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    var explanation: String {
        "MacWallpaper can open automatically when you log in so your wallpaper is restored. "
        + "macOS lists it under Login Items and may ask for your approval the first time. "
        + "You can approve or remove it any time in System Settings > General > Login Items & Extensions."
    }

    func setEnabled(_ on: Bool) throws {
        defer { refresh() }
        let service = SMAppService.mainApp
        if on {
            if service.status != .enabled { try service.register() }
        } else {
            if service.status == .enabled || service.status == .requiresApproval { try service.unregister() }
        }
    }

    func refresh() {
        let status = SMAppService.mainApp.status
        requiresApproval = (status == .requiresApproval)
        switch status {
        case .enabled: statusText = "Opens at login"
        case .notRegistered: statusText = "Does not open at login"
        case .requiresApproval: statusText = "Waiting for approval in System Settings > General > Login Items"
        case .notFound: statusText = "Unavailable: the app must be installed in the Applications folder"
        @unknown default: statusText = "Unknown status"
        }
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
