import Foundation

public typealias MeetingLinksHandler = @Sendable ([LinkMention]) async -> Void

public protocol SuggestionService: AnyObject, Sendable {
    var recent: [Suggestion] { get async }
    func stream() -> AsyncStream<Suggestion>
    func simulate(_ suggestion: Suggestion)
    func start(initialContext: String?)
    func start(initialContext: String?, onMeetingLinks: @escaping MeetingLinksHandler)
    func stop() async
    func suspend() async
    func resume() async
}

public extension SuggestionService {
    func start(initialContext: String?) {}
    func start(initialContext: String?, onMeetingLinks: @escaping MeetingLinksHandler) {
        start(initialContext: initialContext)
    }
    func stop() async {}
    func suspend() async {}
    func resume() async {}
}

public final class StubSuggestionService: SuggestionService {
    public init() {}

    public var recent: [Suggestion] {
        get async { MockData.recentSuggestions }
    }

    private let simulated = Broadcast<Suggestion>()

    public func stream() -> AsyncStream<Suggestion> {
        simulated.subscribe()
    }

    public func simulate(_ suggestion: Suggestion) {
        simulated.send(suggestion)
    }
}
