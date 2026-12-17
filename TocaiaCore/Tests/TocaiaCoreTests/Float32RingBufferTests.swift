import Foundation
import Testing
@testable import TocaiaCore

@Suite("Float32RingBuffer")
struct Float32RingBufferTests {
    private func write(_ ring: Float32RingBuffer, _ values: [Float]) {
        values.withUnsafeBufferPointer { ring.write($0.baseAddress!, count: $0.count) }
    }

    @Test("clear() discards all buffered samples")
    func clearDiscardsSamples() {
        let ring = Float32RingBuffer(capacity: 1024)
        write(ring, Array(repeating: 0.5, count: 200))
        #expect(ring.count == 200)

        ring.clear()
        #expect(ring.count == 0)
        // A read after clear yields nothing — no stale residue survives.
        #expect(ring.read(count: 200).isEmpty)
    }

    @Test("the buffer is usable again after clear()")
    func usableAfterClear() {
        let ring = Float32RingBuffer(capacity: 1024)
        write(ring, Array(repeating: 0.1, count: 50))
        ring.clear()
        write(ring, Array(repeating: 0.9, count: 30))
        #expect(ring.count == 30)
        let out = ring.read(count: 30)
        #expect(out.count == 30)
        #expect(out.allSatisfy { $0 == 0.9 })
    }

    @Test("Revoked rings ignore callbacks arriving after stop")
    func revokedRing() {
        let ring = Float32RingBuffer(capacity: 8)
        write(ring, [1, 2])
        ring.close()
        write(ring, [3, 4])
        #expect(ring.read(count: 4).isEmpty)
    }

    @Test("Whole reads wait for a complete block across wrap and overrun")
    func completeBlock() {
        let ring = Float32RingBuffer(capacity: 5)
        var block = [Float](repeating: 0, count: 4)
        write(ring, [1, 2])
        let short = block.withUnsafeMutableBufferPointer { ring.read(into: $0) }
        #expect(short == 0)
        #expect(ring.count == 2)
        write(ring, [3, 4, 5, 6])
        #expect(ring.droppedSampleCount == 1)
        let count = block.withUnsafeMutableBufferPointer { ring.read(into: $0) }
        #expect(count == 4)
        #expect(block == [2, 3, 4, 5])
        #expect(ring.read(count: 5) == [6])
        write(ring, [7, 8, 9, 10, 11, 12])
        #expect(ring.read(count: 5) == [8, 9, 10, 11, 12])
        #expect(ring.droppedSampleCount == 2)
    }
}
