import SwiftUI
import TocaiaUI

@main
struct TocaiaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app: AppState

    init() {
        let state = AppState()
        AppStateBridge.shared.state = state
        self._app = State(initialValue: state)
    }

    var body: some Scene {
        MenuBarScene()
            .environment(app)
            .environment(\.locale, app.currentLocale)

        MeetingsScene()
            .environment(app)
            .environment(\.locale, app.currentLocale)
            .commands { AppCommands() }

        DebugScene()
            .environment(app)
            .environment(\.locale, app.currentLocale)

        SettingsScene()
            .environment(app)
            .environment(\.locale, app.currentLocale)

        OnboardingScene()
            .environment(app)
            .environment(\.locale, app.currentLocale)

        BootstrapScene()
            .environment(app)
            .environment(\.locale, app.currentLocale)
    }
}
