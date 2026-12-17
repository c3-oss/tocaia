import SwiftUI

public struct MeetingsScene: Scene {
    public init() {}

    public var body: some Scene {
        Window("meetings.window.title", id: "meetings") {
            AppearanceRoot {
                MeetingsWindow()
                    .frame(minWidth: 820, minHeight: 600)
            }
        }
        .defaultSize(width: 980, height: 720)
        .windowResizability(.contentMinSize)
    }
}
