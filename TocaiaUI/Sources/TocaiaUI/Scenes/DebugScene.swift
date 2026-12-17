import SwiftUI

public struct DebugScene: Scene {
    public init() {}

    public var body: some Scene {
        Window("debug.window.title", id: "debug") {
            AppearanceRoot {
                DebugWindow()
                    .frame(minWidth: 820, minHeight: 540)
            }
        }
        .defaultSize(width: 980, height: 640)
        .windowResizability(.contentMinSize)
    }
}
