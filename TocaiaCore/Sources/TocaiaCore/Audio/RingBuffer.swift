import Foundation
import AudioToolbox
import os
import Synchronization

public final class Float32RingBuffer: @unchecked Sendable {
    private var storage: [Float]
    private var writeIndex = 0
    private var readIndex = 0
    private var availableCount = 0
    private var closed = false
    private let lock = OSAllocatedUnfairLock()
    private let dropped = Atomic<Int>(0)
    public let capacity: Int

    public var droppedSampleCount: Int { dropped.load(ordering: .relaxed) }

    public init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
        self.storage = Array(repeating: 0, count: capacity)
    }

    public func clear() {
        lock.withLock {
            readIndex = 0
            writeIndex = 0
            availableCount = 0
        }
    }

    func close() {
        lock.withLock {
            closed = true
            availableCount = 0
        }
    }

    public func write(_ buffer: UnsafePointer<Float>, count: Int) {
        append(count) { destination, offset in
            destination.baseAddress!.update(from: buffer.advanced(by: offset), count: destination.count)
        }
    }

    func write(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first, let data = first.mData else { return }
        let channels = max(1, Int(first.mNumberChannels))
        let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size / channels
        let samples = data.assumingMemoryBound(to: Float.self)
        if buffers.count == 1 && channels == 1 {
            write(samples, count: count)
            return
        }
        append(count) { destination, offset in
            destination.update(repeating: 0)
            var totalChannels = 0
            for buffer in buffers {
                let width = max(1, Int(buffer.mNumberChannels))
                guard let raw = buffer.mData,
                      Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / width >= count else { continue }
                totalChannels += width
                let source = raw.assumingMemoryBound(to: Float.self).advanced(by: offset * width)
                for i in destination.indices {
                    for channel in 0..<width {
                        destination[i] += source[i * width + channel]
                    }
                }
            }
            let scale = 1 / Float(totalChannels)
            for i in destination.indices { destination[i] *= scale }
        }
    }

    private func append(_ count: Int, copy: (UnsafeMutableBufferPointer<Float>, Int) -> Void) {
        guard count > 0 else { return }
        // Realtime producers must never wait for a slow consumer.
        guard lock.lockIfAvailable() else {
            dropped.wrappingAdd(count, ordering: .relaxed)
            return
        }
        defer { lock.unlock() }
        guard !closed else { return }

        let remaining = min(count, capacity)
        let offset = count - remaining
        let overflow = max(0, availableCount + remaining - capacity)
        if overflow + offset > 0 {
            dropped.wrappingAdd(overflow + offset, ordering: .relaxed)
            readIndex = (readIndex + overflow) % capacity
            availableCount -= overflow
        }

        let first = min(remaining, capacity - writeIndex)
        storage.withUnsafeMutableBufferPointer { destination in
            copy(UnsafeMutableBufferPointer(rebasing: destination[writeIndex..<(writeIndex + first)]), offset)
            if remaining > first {
                copy(UnsafeMutableBufferPointer(rebasing: destination[..<(remaining - first)]), offset + first)
            }
        }
        writeIndex = (writeIndex + remaining) % capacity
        availableCount += remaining
    }

    public func read(count: Int) -> [Float] {
        var out = [Float](repeating: 0, count: min(capacity, max(0, count)))
        let taken = out.withUnsafeMutableBufferPointer { read(into: $0, wholeBlock: false) }
        out.removeLast(out.count - taken)
        return out
    }

    func read(into destination: UnsafeMutableBufferPointer<Float>, wholeBlock: Bool = true) -> Int {
        lock.lock()
        defer { lock.unlock() }
        let take = min(destination.count, availableCount)
        guard take > 0, !wholeBlock || take == destination.count else { return 0 }
        let first = min(take, capacity - readIndex)
        storage.withUnsafeBufferPointer { src in
            destination.baseAddress!.update(from: src.baseAddress!.advanced(by: readIndex), count: first)
            if take > first {
                destination.baseAddress!.advanced(by: first).update(from: src.baseAddress!, count: take - first)
            }
        }
        readIndex = (readIndex + take) % capacity
        availableCount -= take
        return take
    }

    public var count: Int { lock.withLock { availableCount } }
}
