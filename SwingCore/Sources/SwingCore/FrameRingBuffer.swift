/// Fixed-size ring buffer of grayscale frames, e.g. the last 0.5 s at 240 fps.
///
/// Memory is allocated once; `append` copies pixels into the oldest slot, so
/// camera pixel buffers are never retained. Not thread safe: use it from one
/// queue (the capture queue).
public final class FrameRingBuffer {
    public let width: Int
    public let height: Int
    public let capacity: Int

    private var storage: [UInt8]
    private var stamps: [Double]
    private var nextSlot = 0
    public private(set) var count = 0

    public init(width: Int, height: Int, capacity: Int) {
        precondition(width > 0 && height > 0 && capacity > 0)
        self.width = width
        self.height = height
        self.capacity = capacity
        storage = [UInt8](repeating: 0, count: width * height * capacity)
        stamps = [Double](repeating: 0, count: capacity)
    }

    private var frameSize: Int { width * height }

    /// Copies one frame (exactly width * height bytes, row-major) into the buffer.
    public func append(pixels: UnsafeBufferPointer<UInt8>, timestamp: Double) {
        precondition(pixels.count >= frameSize, "frame too small")
        guard let source = pixels.baseAddress else { return }
        let offset = nextSlot * frameSize
        let size = frameSize
        storage.withUnsafeMutableBufferPointer { dst in
            UnsafeMutableRawPointer(dst.baseAddress! + offset).copyMemory(from: source, byteCount: size)
        }
        stamps[nextSlot] = timestamp
        nextSlot = (nextSlot + 1) % capacity
        count = min(count + 1, capacity)
    }

    public func append(_ image: GrayImage) {
        precondition(image.width == width && image.height == height, "size mismatch")
        image.pixels.withUnsafeBufferPointer { append(pixels: $0, timestamp: image.timestamp) }
    }

    public func removeAll() {
        count = 0
        nextSlot = 0
    }

    /// Slot index of the i-th frame, 0 = oldest.
    private func slot(_ index: Int) -> Int {
        precondition(index >= 0 && index < count, "index out of range")
        let oldest = (nextSlot - count + capacity) % capacity
        return (oldest + index) % capacity
    }

    /// Copy of the i-th frame, 0 = oldest.
    public func frame(at index: Int) -> GrayImage {
        let s = slot(index)
        let start = s * frameSize
        return GrayImage(width: width, height: height, timestamp: stamps[s],
                         pixels: Array(storage[start..<(start + frameSize)]))
    }

    /// Timestamps, oldest first.
    public var timestamps: [Double] {
        (0..<count).map { stamps[slot($0)] }
    }

    /// Copies of all frames, oldest first.
    public func frames() -> [GrayImage] {
        (0..<count).map(frame(at:))
    }

    public var newest: GrayImage? {
        count == 0 ? nil : frame(at: count - 1)
    }
}

/// Measures frame rate from presentation timestamps over a sliding window.
public struct FPSMeter: Sendable {
    public let window: Double
    private var stamps: [Double] = []
    private var head = 0

    public init(window: Double = 1.0) {
        self.window = window
    }

    public mutating func add(_ timestamp: Double) {
        stamps.append(timestamp)
        while head < stamps.count, timestamp - stamps[head] > window {
            head += 1
        }
        if head > 2048 {
            stamps.removeFirst(head)
            head = 0
        }
    }

    /// Frames per second over the window, 0 until two frames have arrived.
    public var fps: Double {
        let n = stamps.count - head
        guard n >= 2, let last = stamps.last else { return 0 }
        let span = last - stamps[head]
        return span > 0 ? Double(n - 1) / span : 0
    }

    public mutating func reset() {
        stamps.removeAll()
        head = 0
    }
}
