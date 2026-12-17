import SwiftUI

public struct MenuBarScene: Scene {
    public init() {}

    public var body: some Scene {
        MenuBarExtra {
            MenuBarContent()
        } label: {
            MenuBarLabelView()
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarLabelView: View {
    var body: some View {
        if let app = AppStateBridge.shared.state {
            MenuBarLabelInner(app: app)
        } else {
            MenuBarStateIcon(state: .idle)
        }
    }
}

private struct MenuBarLabelInner: View {
    let app: AppState
    var body: some View {
        MenuBarStateIcon(state: app.captureState)
    }
}

private struct MenuBarContent: View {
    var body: some View {
        AppearanceRoot {
            if let app = AppStateBridge.shared.state {
                MenuBarPopover().environment(app)
            } else {
                VStack {
                    Text("Tocaia").font(.headline)
                    Text("menubar.loading").font(.callout).foregroundStyle(.secondary)
                }
                .padding()
                .frame(width: 320)
            }
        }
    }
}
