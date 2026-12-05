import SwiftUI

@main
@MainActor
struct MacWallpaperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var env = AppEnvironment()

    var body: some Scene {
        Window("MacWallpaper", id: "main") {
            RootView()
                .withAppEnvironment(env)
                .frame(minWidth: 940, minHeight: 620)
        }
        .defaultSize(width: 1180, height: 760)

        MenuBarExtra("MacWallpaper", systemImage: "photo.on.rectangle.angled") {
            MenuBarContent()
                .withAppEnvironment(env)
        }
        .menuBarExtraStyle(.menu)
    }
}
