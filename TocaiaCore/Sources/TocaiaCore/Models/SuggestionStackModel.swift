import Foundation
import Observation

@MainActor
@Observable
public final class SuggestionStackModel {
    public struct Slot: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let suggestion: Suggestion
        public let totalDuration: TimeInterval
        public var remaining: TimeInterval
        public var isPaused: Bool

        public init(
            id: UUID = UUID(),
            suggestion: Suggestion,
            totalDuration: TimeInterval,
            remaining: TimeInterval,
            isPaused: Bool
        ) {
            self.id = id
            self.suggestion = suggestion
            self.totalDuration = totalDuration
            self.remaining = remaining
            self.isPaused = isPaused
        }

        public var progress: Double {
            guard totalDuration > 0 else { return 0 }
            return max(0, min(1, 1 - remaining / totalDuration))
        }
    }

    public private(set) var slots: [Slot] = []
    public var maxVisible: Int = 4 {
        didSet {
            if maxVisible < 1 { maxVisible = 1 }
            trimToMax()
        }
    }
    public var defaultDuration: TimeInterval = 15 {
        didSet {
            if defaultDuration < 1 { defaultDuration = 1 }
        }
    }
    private var lastTickAt: Date?

    public init() {}

    @discardableResult
    public func push(_ suggestion: Suggestion, now: Date = Date()) -> Slot {
        let slot = Slot(
            suggestion: suggestion,
            totalDuration: defaultDuration,
            remaining: defaultDuration,
            isPaused: false
        )
        slots.append(slot)
        trimToMax()
        if lastTickAt == nil {
            lastTickAt = now
        }
        return slot
    }

    public func tick(now: Date = Date()) {
        let previous = lastTickAt ?? now
        let delta = max(0, now.timeIntervalSince(previous))
        lastTickAt = now
        guard delta > 0 else { return }
        var updated = slots
        var index = 0
        while index < updated.count {
            if !updated[index].isPaused {
                let newRemaining = updated[index].remaining - delta
                if newRemaining <= 0 {
                    updated.remove(at: index)
                    continue
                }
                updated[index].remaining = newRemaining
            }
            index += 1
        }
        if updated.isEmpty {
            lastTickAt = nil
        }
        slots = updated
    }

    public func pause(id: UUID) {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
        slots[index].isPaused = true
    }

    public func resume(id: UUID) {
        guard let index = slots.firstIndex(where: { $0.id == id }) else { return }
        slots[index].isPaused = false
        if lastTickAt == nil {
            lastTickAt = Date()
        }
    }

    public func dismiss(id: UUID) {
        slots.removeAll { $0.id == id }
        if slots.isEmpty {
            lastTickAt = nil
        }
    }

    public func dismissAll() {
        slots.removeAll()
        lastTickAt = nil
    }

    public var top: Slot? { slots.last }

    private func trimToMax() {
        while slots.count > maxVisible {
            slots.removeFirst()
        }
    }
}
