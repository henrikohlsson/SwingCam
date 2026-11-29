import Foundation

/// A bright blob that might be the ball.
public struct BallCandidate: Equatable, Sendable {
    /// Centroid in pixels.
    public var x: Double
    public var y: Double
    /// Pixel count.
    public var area: Int
    public var minX: Int
    public var minY: Int
    public var maxX: Int
    public var maxY: Int
    public var meanBrightness: Double

    public init(x: Double, y: Double, area: Int, minX: Int, minY: Int, maxX: Int, maxY: Int, meanBrightness: Double) {
        self.x = x
        self.y = y
        self.area = area
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
        self.meanBrightness = meanBrightness
    }

    public var boxWidth: Int { maxX - minX + 1 }
    public var boxHeight: Int { maxY - minY + 1 }

    /// Radius of a circle with the same area.
    public var radius: Double { (Double(area) / Double.pi).squareRoot() }

    /// Long side / short side of the bounding box. 1 for a round ball, larger for motion blur.
    public var aspectRatio: Double {
        Double(max(boxWidth, boxHeight)) / Double(max(1, min(boxWidth, boxHeight)))
    }

    /// Area / bounding box area. About 0.785 for a disc.
    public var fillRatio: Double { Double(area) / Double(boxWidth * boxHeight) }

    /// Looks like a resting ball (not a streak, not a ragged reflection).
    public var isRound: Bool { aspectRatio <= 1.5 && fillRatio >= 0.55 }

    public func distance(toX px: Double, y py: Double) -> Double {
        let dx = x - px, dy = y - py
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// Tunables for the classical detector.
public struct DetectorConfig: Codable, Equatable, Sendable {
    /// Pixels must be at least this bright.
    public var minThreshold: Double = 90
    /// Threshold = ROI mean + max(contrast * std, minDelta), clamped to minThreshold...250.
    public var contrast: Double = 3.0
    public var minDelta: Double = 45
    /// Blob size limits in pixels (on the 640x360 processing frame).
    public var minArea: Int = 10
    public var maxArea: Int = 4000
    /// Allows motion-blurred streaks in flight.
    public var maxAspectRatio: Double = 6
    public var maxCandidates: Int = 16

    public init() {}
}

/// Finds ball candidates in a grayscale frame. Classical CV today; a Core ML
/// detector can implement the same protocol later.
public protocol BallDetector: AnyObject {
    func detect(in image: GrayImage, roi: PixelRect) -> [BallCandidate]
}

/// Threshold bright pixels, label connected components, filter by size and shape.
public final class ClassicalBallDetector: BallDetector {
    public var config: DetectorConfig
    /// Threshold used for the last frame (for the debug view).
    public private(set) var lastThreshold: UInt8 = 0

    // Scratch buffers reused across frames (no per-frame allocation).
    private var visited: [UInt32] = []
    private var generation: UInt32 = 0
    private var stack: [Int] = []

    public init(config: DetectorConfig = DetectorConfig()) {
        self.config = config
    }

    /// Adaptive threshold from the ROI brightness statistics.
    public func threshold(for image: GrayImage, roi: PixelRect) -> UInt8 {
        let r = Self.clip(roi, image)
        guard !r.isEmpty else { return 255 }
        var sum = 0.0, sumSq = 0.0, n = 0.0
        image.pixels.withUnsafeBufferPointer { px in
            var y = r.y
            while y < r.maxY {
                var x = r.x
                let row = y * image.width
                while x < r.maxX {
                    let v = Double(px[row + x])
                    sum += v
                    sumSq += v * v
                    n += 1
                    x += 4
                }
                y += 4
            }
        }
        guard n > 0 else { return 255 }
        let mean = sum / n
        let std = max(0, sumSq / n - mean * mean).squareRoot()
        let t = mean + max(config.contrast * std, config.minDelta)
        return UInt8(min(250, max(config.minThreshold, t)).rounded())
    }

    public func detect(in image: GrayImage, roi: PixelRect) -> [BallCandidate] {
        let w = image.width
        let r = Self.clip(roi, image)
        guard !r.isEmpty else { return [] }

        if visited.count != image.pixels.count {
            visited = [UInt32](repeating: 0, count: image.pixels.count)
            generation = 0
        }
        generation &+= 1
        if generation == 0 {
            for i in visited.indices { visited[i] = 0 }
            generation = 1
        }
        let gen = generation
        let t = threshold(for: image, roi: r)
        lastThreshold = t

        var found: [BallCandidate] = []
        stack.removeAll(keepingCapacity: true)
        let cfg = config

        image.pixels.withUnsafeBufferPointer { px in
            visited.withUnsafeMutableBufferPointer { vis in
                for y in r.y..<r.maxY {
                    let row = y * w
                    for x in r.x..<r.maxX {
                        let start = row + x
                        if px[start] < t || vis[start] == gen { continue }

                        // Flood fill one component (4-connected), limited to the ROI.
                        var area = 0
                        var sx = 0, sy = 0, sb = 0
                        var minX = x, maxX = x, minY = y, maxY = y
                        vis[start] = gen
                        stack.append(start)
                        while let i = stack.popLast() {
                            let cy = i / w, cx = i - cy * w
                            area += 1
                            sx += cx
                            sy += cy
                            sb += Int(px[i])
                            if cx < minX { minX = cx }
                            if cx > maxX { maxX = cx }
                            if cy < minY { minY = cy }
                            if cy > maxY { maxY = cy }
                            if cx > r.x { let n = i - 1; if px[n] >= t && vis[n] != gen { vis[n] = gen; stack.append(n) } }
                            if cx + 1 < r.maxX { let n = i + 1; if px[n] >= t && vis[n] != gen { vis[n] = gen; stack.append(n) } }
                            if cy > r.y { let n = i - w; if px[n] >= t && vis[n] != gen { vis[n] = gen; stack.append(n) } }
                            if cy + 1 < r.maxY { let n = i + w; if px[n] >= t && vis[n] != gen { vis[n] = gen; stack.append(n) } }
                        }

                        guard area >= cfg.minArea, area <= cfg.maxArea else { continue }
                        let c = BallCandidate(
                            x: Double(sx) / Double(area),
                            y: Double(sy) / Double(area),
                            area: area,
                            minX: minX, minY: minY, maxX: maxX, maxY: maxY,
                            meanBrightness: Double(sb) / Double(area)
                        )
                        guard c.aspectRatio <= cfg.maxAspectRatio, c.fillRatio >= 0.3 else { continue }
                        found.append(c)
                    }
                }
            }
        }

        found.sort { $0.area > $1.area }
        if found.count > cfg.maxCandidates { found.removeLast(found.count - cfg.maxCandidates) }
        return found
    }

    /// Binary mask (255 = above threshold) of the ROI, for the debug overlay.
    public func mask(for image: GrayImage, roi: PixelRect) -> GrayImage {
        let r = Self.clip(roi, image)
        let t = threshold(for: image, roi: r)
        var out = GrayImage(width: image.width, height: image.height, timestamp: image.timestamp, fill: 0)
        guard !r.isEmpty else { return out }
        for y in r.y..<r.maxY {
            let row = y * image.width
            for x in r.x..<r.maxX where image.pixels[row + x] >= t {
                out.pixels[row + x] = 255
            }
        }
        return out
    }

    static func clip(_ roi: PixelRect, _ image: GrayImage) -> PixelRect {
        let x0 = max(0, roi.x), y0 = max(0, roi.y)
        let x1 = min(image.width, roi.maxX), y1 = min(image.height, roi.maxY)
        return PixelRect(x: x0, y: y0, width: max(0, x1 - x0), height: max(0, y1 - y0))
    }
}
