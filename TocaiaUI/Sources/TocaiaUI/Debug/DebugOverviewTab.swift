import SwiftUI
import TocaiaCore

public struct DebugOverviewTab: View {
    @Environment(AppState.self) private var app
    @Bindable var model: DebugViewModel

    public init(model: DebugViewModel) {
        self.model = model
    }

    public var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 16) {
                SectionCard("debug.realtime_flow") {
                    PipelineStatusList(statuses: model.statuses)

                    Divider()
                        .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: "mic")
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("debug.mic_level")
                                    .font(.callout)
                                AudioMeter(level: model.micLevel)
                            }
                        }
                        HStack(alignment: .center, spacing: 12) {
                            Image(systemName: "speaker.wave.2")
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("debug.system_level")
                                    .font(.callout)
                                AudioMeter(level: model.systemLevel)
                            }
                        }
                    }
                }

                SectionCard("debug.simulation") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("debug.simulation_help")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            app.suggestions.simulate(MockData.featuredSuggestion)
                        } label: {
                            Label("debug.force_show_card", systemImage: "rectangle.on.rectangle")
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)

            VStack(alignment: .leading, spacing: 16) {
                SectionCard("debug.recent_events") {
                    if model.events.isEmpty {
                        Text("debug.no_events_yet")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        RecentEventsList(events: model.events)
                    }
                }

                SectionCard("debug.logs") {
                    if model.logs.isEmpty {
                        Text("debug.no_logs_yet")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        LogsView(lines: model.logs)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(20)
    }
}
