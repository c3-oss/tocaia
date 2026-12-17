import SwiftUI

public struct AudioMeter: View {
    let level: Double
    let barCount: Int
    let activeColor: Color
    let inactiveColor: Color

    public init(
        level: Double,
        barCount: Int = 38,
        activeColor: Color = .green,
        inactiveColor: Color = Color.secondary.opacity(0.18)
    ) {
        self.level = max(0, min(1, level))
        self.barCount = barCount
        self.activeColor = activeColor
        self.inactiveColor = inactiveColor
    }

    public var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                let totalSpacing = CGFloat(barCount - 1) * 2
                let barWidth = max(1.5, (geo.size.width - totalSpacing) / CGFloat(barCount))
                ForEach(0..<barCount, id: \.self) { i in
                    let threshold = Double(i + 1) / Double(barCount)
                    Capsule(style: .continuous)
                        .fill(threshold <= level ? activeColor : inactiveColor)
                        .frame(width: barWidth)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 18)
        .animation(.easeOut(duration: 0.08), value: level)
    }
}

#Preview {
    VStack(spacing: 12) {
        AudioMeter(level: 0.65)
        AudioMeter(level: 0.95)
        AudioMeter(level: 0.10)
    }
    .padding()
    .frame(width: 400)
}
