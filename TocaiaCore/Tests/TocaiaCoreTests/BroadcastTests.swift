import Foundation
import Testing
@testable import TocaiaCore

@Suite("Broadcast")
struct BroadcastTests {
    @Test("bufferingNewest drops the oldest values when the consumer falls behind")
    func bufferingNewestDropsOldest() async {
        let broadcast = Broadcast<Int>()
        let stream = broadcast.subscribe(bufferingPolicy: .bufferingNewest(2))

        for i in 0..<5 {
            broadcast.send(i)
        }
        broadcast.finish()

        var received: [Int] = []
        for await value in stream {
            received.append(value)
        }
        #expect(received == [3, 4])
    }

    @Test("default unbounded policy preserves the full sequence")
    func defaultUnboundedKeepsAll() async {
        let broadcast = Broadcast<Int>()
        let stream = broadcast.subscribe()
        for i in 0..<5 {
            broadcast.send(i)
        }
        broadcast.finish()

        var received: [Int] = []
        for await value in stream {
            received.append(value)
        }
        #expect(received == [0, 1, 2, 3, 4])
    }
}
