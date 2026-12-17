import SwiftUI

public struct PaneBackground: View {
    public init() {}

    public var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .ignoresSafeArea()
    }
}
