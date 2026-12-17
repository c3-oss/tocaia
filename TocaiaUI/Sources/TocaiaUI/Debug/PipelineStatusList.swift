import SwiftUI
import TocaiaCore

public struct PipelineStatusList: View {
    let statuses: [PipelineStageStatus]

    public init(statuses: [PipelineStageStatus]) {
        self.statuses = statuses
    }

    public var body: some View {
        VStack(spacing: 12) {
            ForEach(statuses) { status in
                HStack(spacing: 12) {
                    Image(systemName: icon(for: status.kind))
                        .foregroundStyle(.secondary)
                        .frame(width: 22)
                    Text(label(for: status.kind))
                        .font(.callout)
                    Spacer()
                    Circle()
                        .fill(color(for: status.health))
                        .frame(width: 8, height: 8)
                    Text(status.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
    }

    private func icon(for stage: PipelineStageKind) -> String {
        switch stage {
        case .audio: return "mic"
        case .stt:   return "doc.text"
        case .agent: return "brain"
        case .tools: return "wrench.adjustable"
        case .ui:    return "display"
        }
    }

    private func label(for stage: PipelineStageKind) -> LocalizedStringKey {
        switch stage {
        case .audio: return "pipeline.audio"
        case .stt:   return "pipeline.stt"
        case .agent: return "pipeline.agent"
        case .tools: return "pipeline.tools"
        case .ui:    return "pipeline.ui"
        }
    }

    private func color(for health: PipelineHealth) -> Color {
        switch health {
        case .ok:      return .green
        case .warning: return .orange
        case .error:   return .red
        }
    }
}
