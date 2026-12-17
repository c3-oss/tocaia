import SwiftUI
import TocaiaCore

public struct OnboardingWindow: View {
    public init() {}

    public var body: some View {
        OnboardingFlow()
            .frame(minWidth: 520, minHeight: 360)
    }
}

public enum OnboardingStep: Hashable, CaseIterable {
    case welcome
    case microphone
    case systemAudio
    case done
}

private struct OnboardingFlow: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var step: OnboardingStep = .welcome
    @State private var microphoneGrant: PermissionGrant = .undetermined
    @State private var systemAudioGrant: PermissionGrant = .undetermined
    @State private var requesting: PermissionKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            stepView
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            footer
        }
        .padding(24)
        .background(PaneBackground())
        .task {
            await refreshStatuses()
        }
        .onChange(of: step) { _, _ in
            Task { await refreshStatuses() }
        }
    }

    @ViewBuilder
    private var stepView: some View {
        switch step {
        case .welcome:
            stepLayout(
                icon: "hand.wave.fill",
                title: "onboarding.welcome.title",
                body: "onboarding.welcome.body",
                primaryLabel: "onboarding.welcome.cta",
                primaryAction: { step = .microphone }
            )
        case .microphone:
            stepLayout(
                icon: "mic.fill",
                title: "onboarding.microphone.title",
                body: "onboarding.microphone.body",
                grant: microphoneGrant,
                primaryLabel: microphoneGrant == .granted ? "onboarding.continue" : "permission.allow",
                primaryAction: {
                    if microphoneGrant == .granted {
                        step = .systemAudio
                    } else {
                        Task { await requestPermission(.microphone) }
                    }
                },
                secondaryLabel: microphoneGrant != .granted ? "settings.open_system_settings" : nil,
                secondaryAction: {
                    app.permissions.openSystemSettings(for: .microphone)
                },
                skipLabel: "onboarding.skip_for_now",
                skipAction: { step = .systemAudio }
            )
        case .systemAudio:
            stepLayout(
                icon: "speaker.wave.2.fill",
                title: "onboarding.system_audio.title",
                body: "onboarding.system_audio.body",
                grant: systemAudioGrant,
                primaryLabel: systemAudioGrant == .granted ? "onboarding.continue" : "permission.allow",
                primaryAction: {
                    if systemAudioGrant == .granted {
                        step = .done
                    } else {
                        Task { await requestPermission(.systemAudio) }
                    }
                },
                secondaryLabel: systemAudioGrant != .granted ? "settings.open_system_settings" : nil,
                secondaryAction: {
                    app.permissions.openSystemSettings(for: .systemAudio)
                },
                skipLabel: "onboarding.skip_for_now",
                skipAction: { step = .done }
            )
        case .done:
            stepLayout(
                icon: "checkmark.seal.fill",
                title: "onboarding.done.title",
                body: "onboarding.done.body",
                primaryLabel: "onboarding.done.cta",
                primaryAction: { complete() }
            )
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingStep.allCases, id: \.self) { dot in
                Circle()
                    .fill(dot == step ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
            Spacer()
        }
    }

    private func stepLayout(
        icon: String,
        title: LocalizedStringKey,
        body: LocalizedStringKey,
        grant: PermissionGrant? = nil,
        primaryLabel: LocalizedStringKey,
        primaryAction: @escaping () -> Void,
        secondaryLabel: LocalizedStringKey? = nil,
        secondaryAction: (() -> Void)? = nil,
        skipLabel: LocalizedStringKey? = nil,
        skipAction: (() -> Void)? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 28))
                    .foregroundStyle(.tint)
                Text(title)
                    .font(.title2.weight(.semibold))
            }
            Text(body)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let grant {
                grantBadge(grant)
            }
            Spacer(minLength: 8)
            HStack(spacing: 10) {
                Button(action: primaryAction) {
                    Text(primaryLabel)
                        .frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(requesting != nil)

                if let label = secondaryLabel, let action = secondaryAction {
                    Button(label, action: action)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }

                Spacer()

                if let label = skipLabel, let action = skipAction {
                    Button(label, action: action)
                        .buttonStyle(.borderless)
                        .controlSize(.large)
                }
            }
        }
    }

    private func grantBadge(_ grant: PermissionGrant) -> some View {
        let (label, color, symbol): (LocalizedStringKey, Color, String) = {
            switch grant {
            case .granted:
                return ("permission.granted", .green, "checkmark.circle.fill")
            case .denied:
                return ("permission.denied", .red, "xmark.octagon.fill")
            case .restricted:
                return ("permission.restricted", .secondary, "minus.circle.fill")
            case .undetermined:
                return ("permission.not_requested", .secondary, "questionmark.circle.fill")
            }
        }()
        return HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(color)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
    }

    private func requestPermission(_ kind: PermissionKind) async {
        requesting = kind
        let result = await app.permissions.request(kind)
        switch kind {
        case .microphone:    microphoneGrant = result
        case .systemAudio:   systemAudioGrant = result
        case .screenCapture: break
        }
        requesting = nil
        app.permissionsRevision &+= 1
    }

    private func refreshStatuses() async {
        let statuses = await app.permissions.statuses
        microphoneGrant = statuses.first(where: { $0.kind == .microphone })?.grant ?? .undetermined
        systemAudioGrant = statuses.first(where: { $0.kind == .systemAudio })?.grant ?? .undetermined
    }

    private func complete() {
        app.permissions.markOnboardingCompleted()
        dismiss()
    }
}
