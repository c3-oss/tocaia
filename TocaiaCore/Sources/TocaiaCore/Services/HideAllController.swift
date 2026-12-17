import Observation

@MainActor
public protocol HideAllObserver: AnyObject {
    func didHideAll()
    func didLeaveStealth()
}

@MainActor
public protocol HideAllController: AnyObject, Observable, Sendable {
    var observer: (any HideAllObserver)? { get set }
    var isHidden: Bool { get }
    var isStealth: Bool { get }
    func hideAll()
    func revealAll()
    func setStealth(_ enabled: Bool)
}

@MainActor
@Observable
public final class StubHideAllController: HideAllController {
    @ObservationIgnored public weak var observer: (any HideAllObserver)?
    public private(set) var isHidden = false
    public private(set) var isStealth = false

    public init() {}

    public func hideAll() {
        isHidden = true
        observer?.didHideAll()
    }

    public func revealAll() {
        isHidden = false
    }

    public func setStealth(_ enabled: Bool) {
        let wasStealth = isStealth
        isStealth = enabled
        if enabled {
            hideAll()
        } else {
            revealAll()
            if wasStealth { observer?.didLeaveStealth() }
        }
    }
}
