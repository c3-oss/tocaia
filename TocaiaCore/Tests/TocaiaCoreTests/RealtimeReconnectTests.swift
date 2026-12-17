import Foundation
import Testing
@testable import TocaiaCore

@Suite("OpenAIRealtimeTranscriptionClient reconnect")
struct RealtimeReconnectTests {
    typealias Client = OpenAIRealtimeTranscriptionClient

    @Test("counter advances and backoff caps at 8s")
    func backoffIsBounded() {
        #expect(Client.reconnectStep(afterAttempt: 0).attempt == 1)
        #expect(Client.reconnectStep(afterAttempt: 0).backoffMillis == 500)
        #expect(Client.reconnectStep(afterAttempt: 0).giveUp == false)
        // Exponent clamps, so backoff never grows past 8s.
        #expect(Client.reconnectStep(afterAttempt: 7).backoffMillis == 8_000)
        #expect(Client.reconnectStep(afterAttempt: 18).backoffMillis == 8_000)
    }

    @Test("the limit is reachable and fires exactly at maxReconnectAttempts")
    func limitIsReachable() {
        let last = Client.reconnectStep(afterAttempt: Client.maxReconnectAttempts - 2)
        #expect(last.giveUp == false)
        let trip = Client.reconnectStep(afterAttempt: Client.maxReconnectAttempts - 1)
        #expect(trip.attempt == Client.maxReconnectAttempts)
        #expect(trip.giveUp == true)
    }

    @Test("an always-failing connection gives up after maxReconnectAttempts steps")
    func alwaysFailingGivesUp() {
        var attempt = 0
        var steps = 0
        while true {
            let step = Client.reconnectStep(afterAttempt: attempt)
            attempt = step.attempt
            steps += 1
            if step.giveUp { break }
            #expect(steps < 1_000, "must terminate, not loop forever")
        }
        #expect(steps == Client.maxReconnectAttempts)
    }
}
