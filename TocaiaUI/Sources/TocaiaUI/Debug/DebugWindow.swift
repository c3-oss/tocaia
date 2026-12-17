import SwiftUI

public enum DebugTab: Hashable {
    case overview, audio, stt, agent, tools, network
}

public struct DebugWindow: View {
    @Environment(AppState.self) private var app
    @State private var model = DebugViewModel()
    @State private var selection: DebugTab = .overview

    public init() {}

    public var body: some View {
        VStack(spacing: 0) {
            if app.isStubMode {
                StubModeBadge()
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            TabView(selection: $selection) {
                DebugOverviewTab(model: model)
                    .tabItem { Label("debug.tab.overview", systemImage: "rectangle.split.3x1") }
                    .tag(DebugTab.overview)
                    .accessibilityIdentifier("debug.tab.overview")

                DebugAudioTab(model: model)
                    .tabItem { Label("debug.tab.audio", systemImage: "waveform") }
                    .tag(DebugTab.audio)
                    .accessibilityIdentifier("debug.tab.audio")

                DebugSTTTab()
                    .tabItem { Label("debug.tab.stt", systemImage: "doc.text") }
                    .tag(DebugTab.stt)
                    .accessibilityIdentifier("debug.tab.stt")

                DebugAgentTab()
                    .tabItem { Label("debug.tab.agent", systemImage: "brain") }
                    .tag(DebugTab.agent)
                    .accessibilityIdentifier("debug.tab.agent")

                DebugToolsTab()
                    .tabItem { Label("debug.tab.tools", systemImage: "wrench.adjustable") }
                    .tag(DebugTab.tools)
                    .accessibilityIdentifier("debug.tab.tools")

                DebugNetworkTab()
                    .tabItem { Label("debug.tab.network", systemImage: "antenna.radiowaves.left.and.right") }
                    .tag(DebugTab.network)
                    .accessibilityIdentifier("debug.tab.network")
            }
            .accessibilityIdentifier("debug.window")

            HStack {
                Spacer()
                Button("debug.clear") {
                    model.clear()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .background(PaneBackground())
        .onAppear {
            model.start(telemetry: app.telemetry, audio: app.audio)
        }
        .onDisappear {
            model.stop()
        }
    }
}
