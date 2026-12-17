import SwiftUI
import AppKit

public struct BootstrapScene: Scene {
    public init() {}

    public var body: some Scene {
        Window("bootstrap", id: "_bootstrap") {
            BootstrapView(shouldActivate: Self.automationModeRequested)
        }
        .defaultLaunchBehavior(Self.shouldStartPresented ? .presented : .suppressed)
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .restorationBehavior(.disabled)
        .commandsRemoved()
    }

    private static var automationModeRequested: Bool {
        let env = ProcessInfo.processInfo.environment
        if env["TOCAIA_OPEN_WINDOWS"]?.isEmpty == false { return true }
        if env["TOCAIA_SIMULATE_CARD"] == "1" { return true }
        return false
    }

    private static var shouldStartPresented: Bool {
        if automationModeRequested { return true }
        if AppStateBridge.shared.state?.isStubMode == true { return false }
        return !UserDefaults.standard.bool(forKey: LivePermissionStore.onboardingCompletedKey)
    }
}

private struct BootstrapView: View {
    let shouldActivate: Bool

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(AppState.self) private var app

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .task {
                let needsOnboarding = await app.permissions.needsOnboarding
                guard !Task.isCancelled else { return }
                if needsOnboarding {
                    openWindow(id: "onboarding")
                    NSApp.activate()
                }
                if shouldActivate {
                    let raw = ProcessInfo.processInfo.environment["TOCAIA_OPEN_WINDOWS"] ?? ""
                    let ids = raw.split(separator: ",").map { String($0.trimmingCharacters(in: .whitespaces)) }
                    for id in ids where !id.isEmpty {
                        openWindow(id: id)
                    }
                    NSApp.activate()

                    if ProcessInfo.processInfo.environment["TOCAIA_SIMULATE_CARD"] == "1" {
                        try? await Task.sleep(nanoseconds: 700_000_000)
                        guard !Task.isCancelled else { return }
                        app.suggestions.simulate(MockData.featuredSuggestion)
                    }
                }

                dismissWindow(id: "_bootstrap")
                if let win = NSApp.windows.first(where: { $0.identifier?.rawValue.contains("_bootstrap") == true }) {
                    win.close()
                }
            }
            .hidden()
    }
}
