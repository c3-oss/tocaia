import AppKit

public enum SuggestionCorner: String, CaseIterable, Sendable {
    // Raw values must match `ui.suggestionCardCorner` in config.json; Swift's default camelCase would silently break the Settings picker.
    case topLeading = "top_leading"
    case topTrailing = "top_trailing"
    case bottomLeading = "bottom_leading"
    case bottomTrailing = "bottom_trailing"

    /// Origin (lower-left corner) for a panel of `size` placed inside
    /// `visibleFrame`, with an `inset` margin from each screen edge.
    public func origin(in visibleFrame: NSRect, size: NSSize, inset: CGFloat = 24) -> NSPoint {
        switch self {
        case .topLeading:
            return NSPoint(
                x: visibleFrame.minX + inset,
                y: visibleFrame.maxY - size.height - inset
            )
        case .topTrailing:
            return NSPoint(
                x: visibleFrame.maxX - size.width - inset,
                y: visibleFrame.maxY - size.height - inset
            )
        case .bottomLeading:
            return NSPoint(
                x: visibleFrame.minX + inset,
                y: visibleFrame.minY + inset
            )
        case .bottomTrailing:
            return NSPoint(
                x: visibleFrame.maxX - size.width - inset,
                y: visibleFrame.minY + inset
            )
        }
    }

    func stackOrigins(in frame: NSRect, sizes: [NSSize], inset: CGFloat = 24, spacing: CGFloat = 8) -> [NSPoint] {
        var remaining = frame.height - 2 * inset
        var count = 0
        for size in sizes.reversed() {
            guard size.height <= remaining else { break }
            count += 1
            remaining -= size.height + spacing
        }

        var offset: CGFloat = 0
        return sizes.suffix(count).map { size in
            var point = origin(in: frame, size: size, inset: inset)
            switch self {
            case .topLeading, .topTrailing: point.y -= offset
            case .bottomLeading, .bottomTrailing: point.y += offset
            }
            offset += size.height + spacing
            return point
        }
    }
}
