import SwiftUI
import SynoMusicCore

@main
struct SynoMusicApp: App {
    @State private var model = AppModel()
    private let locale = AppLocalization.locale(for: .main)

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.locale, locale)
                .preferredColorScheme(model.appearance.colorScheme)
                .tint(AppTheme.accent)
                .onOpenURL { model.handleExternalPlaybackURL($0) }
        }
    }
}
