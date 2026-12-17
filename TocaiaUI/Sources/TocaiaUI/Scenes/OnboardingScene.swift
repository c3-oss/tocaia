import SwiftUI

public struct OnboardingScene: Scene {
    public init() {}

    public var body: some Scene {
        Window("onboarding.welcome.title", id: "onboarding") {
            AppearanceRoot { OnboardingWindow() }
        }
        .defaultSize(width: 560, height: 400)
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
        .commandsRemoved()
    }
}
