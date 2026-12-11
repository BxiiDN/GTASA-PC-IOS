import SwiftUI

@main
struct GTASAPCApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var logs = LogStore.shared

    init() {
        logInfo("app", "launch \(Diagnostics.appVersion) on \(Diagnostics.modelIdentifier), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
        for id in Registry.all.map(\.id) {
            _ = try? Storage.ensure(Storage.savesDir(id))
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(logs)
                .preferredColorScheme(.dark)
                .tint(Palette.accent)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { LibraryView() }
                .tabItem { Label("Pustaka", systemImage: "square.grid.2x2") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Pengaturan", systemImage: "slider.horizontal.3") }
            NavigationStack { LogsView() }
                .tabItem { Label("Log", systemImage: "text.alignleft") }
        }
    }
}
