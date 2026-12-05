import AppIntents

/// Exposed to Shortcuts so a Focus automation can switch wallpaper profiles.
struct SwitchProfileIntent: AppIntent {
    static var title: LocalizedStringResource = "Switch MacWallpaper Profile"
    static var description = IntentDescription("Activates a MacWallpaper profile by name.")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "Profile Name")
    var profileName: String

    @MainActor
    func perform() async throws -> some IntentResult {
        _ = AppEnvironment.shared?.profiles.activate(named: profileName)
        return .result()
    }
}
