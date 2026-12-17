import SwiftUI
import TocaiaCore

public struct MenuBarStateIcon: View {
    let state: CaptureState

    public init(state: CaptureState) {
        self.state = state
    }

    public var body: some View {
        Group {
            switch state {
            case .listening:
                Image(systemName: "waveform.badge.mic")
                    .symbolRenderingMode(.hierarchical)
                    .symbolEffect(.variableColor.iterative.reversing, isActive: true)
            case .processing:
                Image(systemName: "waveform.badge.mic")
                    .symbolRenderingMode(.hierarchical)
                    .symbolEffect(.pulse, isActive: true)
            case .suggestionAvailable:
                Image(systemName: "waveform.badge.mic")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Color.accentColor)
            case .paused:
                Image(systemName: "waveform.slash")
                    .symbolRenderingMode(.hierarchical)
            case .idle:
                Image(systemName: "waveform.badge.mic")
                    .symbolRenderingMode(.hierarchical)
            }
        }
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: LocalizedStringKey {
        switch state {
        case .idle:                 return "status.idle"
        case .listening:            return "status.listening"
        case .processing:           return "status.processing"
        case .suggestionAvailable:  return "status.suggestion_available"
        case .paused:               return "status.paused"
        }
    }
}
