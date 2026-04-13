import SwiftUI

@main
struct AgentSupervisorMacApp: App {
    @StateObject private var store = SupervisorStore()

    var body: some Scene {
        WindowGroup("Agent Supervisor") {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 1280, minHeight: 820)
        }
        .defaultSize(width: 1440, height: 900)

        Settings {
            SettingsView()
                .environmentObject(store)
                .frame(width: 520, height: 420)
        }
    }
}
