import SwiftUI

@main
struct ChaudiereApp: App {
    @StateObject private var store = ChaudiereStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .onChange(of: scenePhase) { phase in
                    store.scenePhaseChanged(phase)
                }
        }
    }
}
