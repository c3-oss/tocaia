import AppKit
import SwiftUI
import TocaiaCore

@MainActor
public final class SuggestionPanelController: HideAllObserver {
    public static private(set) weak var shared: SuggestionPanelController?

    public private(set) var model = SuggestionStackModel()

    private var panels: [UUID: SuggestionPanel] = [:]
    private var suggestionTask: Task<Void, Never>?
    private var configObserverTask: Task<Void, Never>?
    private var tickerTask: Task<Void, Never>?
    private weak var attachedState: AppState?

    public var corner: SuggestionCorner = .bottomTrailing

    private static let cardWidth: CGFloat = 360
    private static let minCardHeight: CGFloat = 140
    private static let maxCardHeight: CGFloat = 360

    public init(configStore: ConfigFileStore = .inMemory()) {
        let stream = configStore.stream()
        applyConfig(configStore.current.ui)
        configObserverTask = Task { @MainActor [weak self] in
            for await config in stream {
                guard let self else { return }
                self.applyConfig(config.ui)
                if let state = self.attachedState {
                    self.syncPanels(state: state)
                }
            }
        }
    }

    private func applyConfig(_ ui: ConfigFileStore.Config.UI) {
        corner = SuggestionCorner(rawValue: ui.suggestionCardCorner) ?? .bottomTrailing
        model.defaultDuration = ConfigFileStore.Config.UI.clampDuration(ui.suggestionAutoDismissSeconds)
        model.maxVisible = ConfigFileStore.Config.UI.clampMaxVisible(ui.suggestionMaxVisible)
    }

    public func attach(to bridge: AppStateBridge) {
        guard let state = bridge.state else { return }
        attach(to: state)
        SuggestionPanelController.shared = self
    }

    func attach(to state: AppState) {
        if attachedState != nil { detachPanels() }
        attachedState = state
        state.hideAll.observer = self
        observeSuggestions()
    }

    public func didHideAll() {
        guard let state = attachedState else { return }
        hide(state: state)
        observeSuggestions()
    }

    public func didLeaveStealth() {
        observeSuggestions()
    }

    private func observeSuggestions() {
        suggestionTask?.cancel()
        suggestionTask = nil
        guard let state = attachedState, !state.hideAll.isStealth else { return }
        // A fresh subscription drops cards queued before Hide All.
        let stream = state.suggestions.stream()
        suggestionTask = Task { @MainActor [weak self] in
            for await suggestion in stream {
                guard let self, !Task.isCancelled else { return }
                if suggestion.origin == .llm {
                    guard state.captureState == .listening,
                          let started = state.activeMeetingStartedAt, suggestion.timestamp >= started else { continue }
                }
                self.show(suggestion: suggestion, state: state)
            }
        }
    }

    public func detach() {
        detachPanels()
        configObserverTask?.cancel(); configObserverTask = nil
    }

    private func detachPanels() {
        if attachedState?.hideAll.observer === self { attachedState?.hideAll.observer = nil }
        clearPanels()
        attachedState?.activeSuggestionCard = nil
        attachedState = nil
        if SuggestionPanelController.shared === self {
            SuggestionPanelController.shared = nil
        }
        suggestionTask?.cancel()
        suggestionTask = nil
    }

    public func accept(state: AppState) {
        guard let top = model.top else { return }
        markUseful(top, state: state)
    }

    private func markUseful(_ slot: SuggestionStackModel.Slot, state: AppState) {
        guard attachedState === state, panels[slot.id]?.isVisible == true, !state.hideAll.isStealth else { return }
        state.markSuggestionUseful(slot.suggestion)
        dismiss(slotID: slot.id, state: state)
    }

    public func show(suggestion: Suggestion, state: AppState) {
        guard !state.hideAll.isStealth else { return }
        model.push(suggestion)
        syncPanels(state: state)
        startTickerIfNeeded(state: state)
    }

    public func hide(updateState: Bool = true, state: AppState) {
        guard attachedState == nil || attachedState === state else { return }
        clearPanels()
        if updateState {
            state.activeSuggestionCard = nil
        }
    }

    private func clearPanels() {
        tickerTask?.cancel(); tickerTask = nil
        for (_, panel) in panels { panel.orderOut(nil) }
        panels.removeAll()
        model.dismissAll()
    }

    public func dismiss(slotID: UUID, state: AppState) {
        model.dismiss(id: slotID)
        syncPanels(state: state)
        if model.slots.isEmpty {
            tickerTask?.cancel(); tickerTask = nil
            state.activeSuggestionCard = nil
        }
    }

    private func startTickerIfNeeded(state: AppState) {
        guard tickerTask == nil, !model.slots.isEmpty else { return }
        tickerTask = Task { @MainActor [weak self, weak state] in
            while let self, let state = state, !Task.isCancelled {
                let previousCount = self.model.slots.count
                self.model.tick()
                if previousCount != self.model.slots.count {
                    self.syncPanels(state: state)
                }
                if self.model.slots.isEmpty {
                    self.tickerTask = nil
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
    }

    private func syncPanels(state: AppState) {
        guard let visible = NSScreen.main?.visibleFrame else { return }
        let slots = model.slots
        let stack = slots.map { slot -> SuggestionPanel in
            if let existing = panels[slot.id] { return existing }
            let panel = makePanel(slot: slot, state: state)
            let fitting = panel.contentView?.fittingSize.height ?? 200
            let height = min(Self.maxCardHeight, max(Self.minCardHeight, fitting))
            panel.setContentSize(NSSize(width: Self.cardWidth, height: height))
            panels[slot.id] = panel
            return panel
        }
        let origins = corner.stackOrigins(in: visible, sizes: stack.map { $0.frame.size })
        for slot in slots.dropLast(origins.count) {
            model.dismiss(id: slot.id)
        }
        let activeIDs = Set(model.slots.map(\.id))
        for (id, panel) in panels where !activeIDs.contains(id) {
            panel.orderOut(nil)
            panels.removeValue(forKey: id)
        }
        for (panel, origin) in zip(stack.suffix(origins.count), origins) {
            panel.setFrameOrigin(origin)
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        state.activeSuggestionCard = model.top?.suggestion
    }

    private func makePanel(slot: SuggestionStackModel.Slot, state: AppState) -> SuggestionPanel {
        let model = self.model
        let card = SuggestionCardView(
            suggestion: slot.suggestion,
            isStubMode: state.isStubMode,
            countdown: model.slots.first(where: { $0.id == slot.id }).map {
                SuggestionCountdown(total: $0.totalDuration, remaining: $0.remaining, isPaused: $0.isPaused)
            },
            onPrimary: { [weak self, weak state] in
                guard let self, let state, self.panels[slot.id]?.isVisible == true else { return }
                if let url = slot.suggestion.primaryURL {
                    NSWorkspace.shared.open(url)
                }
                self.dismiss(slotID: slot.id, state: state)
            },
            onUseful: { [weak self, weak state] in
                guard let self, let state else { return }
                self.markUseful(slot, state: state)
            },
            onDismiss: { [weak self, weak state] in
                guard let self, let state else { return }
                self.dismiss(slotID: slot.id, state: state)
            },
            onHoverChange: { [weak self] hovering in
                guard let self else { return }
                if hovering {
                    self.model.pause(id: slot.id)
                } else {
                    self.model.resume(id: slot.id)
                }
            }
        )
        .environment(\.locale, state.currentLocale)
        return SuggestionPanel(rootView: AnyView(card))
    }
}
