import SwiftUI
import SynoMusicCore

@main
struct SynoMusicApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(model.appearance.colorScheme)
                .tint(AppTheme.accent)
        }
    }
}
