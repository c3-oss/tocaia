import SwiftUI

public struct StubModeBadge: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "theatermasks.fill")
                .font(.caption)
            Text("stub_mode.banner")
                .font(.caption.weight(.semibold))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.18))
        .foregroundStyle(Color.orange)
        .clipShape(Capsule())
    }
}

public struct StubModeCornerBadge: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "theatermasks.fill")
                .font(.system(size: 9, weight: .bold))
            Text("stub_mode.short")
                .font(.system(size: 9, weight: .bold))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.orange.opacity(0.22))
        .foregroundStyle(Color.orange)
        .clipShape(Capsule())
    }
}
