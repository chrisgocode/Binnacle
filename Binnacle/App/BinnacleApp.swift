import SwiftUI

@main struct BinnacleApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(app.night ? .dark : .light)
                .tint(Theme.accent)
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
                .task { app.launch() }
        }
        .onChange(of: phase) { _, p in
            if p == .active { app.foreground() } else if p == .background { app.background() }
        }
    }
}
