import SwiftUI

public struct LeadingSwitchRow: View {
    let title: LocalizedStringKey
    let help: LocalizedStringKey?
    @Binding var isOn: Bool

    public init(_ title: LocalizedStringKey, help: LocalizedStringKey? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.help = help
        self._isOn = isOn
    }

    public var body: some View {
        HStack(alignment: help == nil ? .center : .top, spacing: 10) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout)
                if let help {
                    Text(help)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }
}
