/// Rectangle in normalized image coordinates (0...1, origin top-left of the
/// sensor image). Used for the region of interest.
public struct NormalizedRect: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let full = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
    public static let defaultROI = NormalizedRect(x: 0.05, y: 0.1, width: 0.9, height: 0.8)

    /// Keeps the rect inside 0...1 with a minimum size.
    public func clamped(minSize: Double = 0.05) -> NormalizedRect {
        let w = Swift.min(Swift.max(width, minSize), 1)
        let h = Swift.min(Swift.max(height, minSize), 1)
        let cx = Swift.min(Swift.max(x, 0), 1 - w)
        let cy = Swift.min(Swift.max(y, 0), 1 - h)
        return NormalizedRect(x: cx, y: cy, width: w, height: h)
    }

    /// Pixel rect covering this area in an image of the given size.
    public func pixelRect(width imageWidth: Int, height imageHeight: Int) -> PixelRect {
        let x0 = clamp(Int((x * Double(imageWidth)).rounded(.down)), 0, imageWidth)
        let y0 = clamp(Int((y * Double(imageHeight)).rounded(.down)), 0, imageHeight)
        let x1 = clamp(Int(((x + width) * Double(imageWidth)).rounded(.up)), x0, imageWidth)
        let y1 = clamp(Int(((y + height) * Double(imageHeight)).rounded(.up)), y0, imageHeight)
        return PixelRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    private func clamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { Swift.min(Swift.max(v, lo), hi) }
}

/// Integer pixel rectangle.
public struct PixelRect: Equatable, Sendable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var isEmpty: Bool { width <= 0 || height <= 0 }
    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
}

/// 8-bit grayscale image (row-major, no padding) with its capture timestamp.
/// Camera frames are converted to this so all detection code is platform independent.
public struct GrayImage: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// Presentation timestamp in seconds.
    public var timestamp: Double
    public var pixels: [UInt8]

    public init(width: Int, height: Int, timestamp: Double = 0, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "pixel count must be width * height")
        self.width = width
        self.height = height
        self.timestamp = timestamp
        self.pixels = pixels
    }

    public init(width: Int, height: Int, timestamp: Double = 0, fill: UInt8 = 0) {
        self.init(width: width, height: height, timestamp: timestamp,
                  pixels: [UInt8](repeating: fill, count: width * height))
    }

    public subscript(x: Int, y: Int) -> UInt8 {
        get { pixels[y * width + x] }
        set { pixels[y * width + x] = newValue }
    }

    /// Mean pixel value (0...255) inside `rect` (whole image if nil), sampling every `step` pixels.
    public func meanBrightness(in rect: PixelRect? = nil, step: Int = 1) -> Double {
        pixels.withUnsafeBufferPointer {
            GrayStats.meanBrightness(pixels: $0, width: width, height: height, rect: rect, step: step)
        }
    }
}

public enum GrayStats {
    /// Mean pixel value (0...255) of a row-major 8-bit buffer inside `rect`.
    public static func meanBrightness(
        pixels: UnsafeBufferPointer<UInt8>,
        width: Int,
        height: Int,
        rect: PixelRect? = nil,
        step: Int = 1
    ) -> Double {
        let r = rect ?? PixelRect(x: 0, y: 0, width: width, height: height)
        let x0 = max(r.x, 0), y0 = max(r.y, 0)
        let x1 = min(r.maxX, width), y1 = min(r.maxY, height)
        guard x1 > x0, y1 > y0, step > 0 else { return 0 }

        var sum = 0
        var count = 0
        var y = y0
        while y < y1 {
            let row = y * width
            var x = x0
            while x < x1 {
                sum += Int(pixels[row + x])
                count += 1
                x += step
            }
            y += step
        }
        return count == 0 ? 0 : Double(sum) / Double(count)
    }
}
