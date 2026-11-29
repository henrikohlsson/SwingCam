import XCTest
@testable import SwingCore

/// Draws synthetic frames: dark noisy background with bright discs or streaks.
struct SyntheticScene {
    var width = 320
    var height = 180
    var background: UInt8 = 30
    var ballValue: UInt8 = 230
    var noise = 8
    var rng = SplitMix64(seed: 1)

    mutating func frame(t: Double, balls: [(x: Double, y: Double, r: Double)], streak: (dx: Double, dy: Double)? = nil) -> GrayImage {
        var img = GrayImage(width: width, height: height, timestamp: t, fill: background)
        if noise > 0 {
            for i in img.pixels.indices {
                let n = Int(rng.next() % UInt64(2 * noise + 1)) - noise
                img.pixels[i] = UInt8(clamping: Int(background) + n)
            }
        }
        for b in balls {
            // A streak is drawn as several discs along the blur direction.
            let steps = streak == nil ? 1 : 7
            for s in 0..<steps {
                let f = steps == 1 ? 0 : Double(s) / Double(steps - 1) - 0.5
                let cx = b.x + (streak?.dx ?? 0) * f
                let cy = b.y + (streak?.dy ?? 0) * f
                let x0 = max(0, Int(cx - b.r - 1)), x1 = min(width - 1, Int(cx + b.r + 1))
                let y0 = max(0, Int(cy - b.r - 1)), y1 = min(height - 1, Int(cy + b.r + 1))
                guard x0 <= x1, y0 <= y1 else { continue }
                for y in y0...y1 {
                    for x in x0...x1 {
                        let dx = Double(x) - cx, dy = Double(y) - cy
                        if dx * dx + dy * dy <= b.r * b.r { img[x, y] = ballValue }
                    }
                }
            }
        }
        return img
    }

    var fullROI: PixelRect { PixelRect(x: 0, y: 0, width: width, height: height) }
}

final class BallDetectorTests: XCTestCase {
    func testFindsSingleBallCentroid() throws {
        var scene = SyntheticScene()
        let img = scene.frame(t: 0, balls: [(100.3, 80.6, 7)])
        let detector = ClassicalBallDetector()
        let found = detector.detect(in: img, roi: scene.fullROI)
        XCTAssertEqual(found.count, 1)
        let ball = try XCTUnwrap(found.first)
        XCTAssertEqual(ball.x, 100.3, accuracy: 0.5)
        XCTAssertEqual(ball.y, 80.6, accuracy: 0.5)
        XCTAssertEqual(ball.radius, 7, accuracy: 0.8)
        XCTAssertTrue(ball.isRound)
    }

    func testNoiseAloneGivesNothing() {
        var scene = SyntheticScene()
        scene.noise = 20
        let img = scene.frame(t: 0, balls: [])
        XCTAssertTrue(ClassicalBallDetector().detect(in: img, roi: scene.fullROI).isEmpty)
    }

    func testRespectsROI() {
        var scene = SyntheticScene()
        let img = scene.frame(t: 0, balls: [(40, 40, 6), (250, 120, 6)])
        let found = ClassicalBallDetector().detect(in: img, roi: PixelRect(x: 200, y: 80, width: 120, height: 100))
        XCTAssertEqual(found.count, 1)
        XCTAssertEqual(found.first?.x ?? 0, 250, accuracy: 0.6)
    }

    func testStreakIsDetectedButNotRound() throws {
        var scene = SyntheticScene()
        let img = scene.frame(t: 0, balls: [(160, 90, 6)], streak: (dx: 30, dy: -6))
        let found = ClassicalBallDetector().detect(in: img, roi: scene.fullROI)
        let streak = try XCTUnwrap(found.first)
        XCTAssertFalse(streak.isRound)
        XCTAssertEqual(streak.x, 160, accuracy: 1.5, "streak centroid = mid-exposure position")
    }

    func testRejectsTooSmallAndTooLarge() {
        var scene = SyntheticScene()
        let img = scene.frame(t: 0, balls: [(50, 50, 1), (200, 90, 60)])
        XCTAssertTrue(ClassicalBallDetector().detect(in: img, roi: scene.fullROI).isEmpty)
    }

    func testMaskMarksBall() {
        var scene = SyntheticScene()
        let img = scene.frame(t: 0, balls: [(100, 80, 6)])
        let detector = ClassicalBallDetector()
        let mask = detector.mask(for: img, roi: scene.fullROI)
        XCTAssertEqual(mask[100, 80], 255)
        XCTAssertEqual(mask[10, 10], 0)
    }
}

final class ShotDetectorTests: XCTestCase {
    private let fps = 240.0

    /// Ball rests, then flies with constant pixel velocity.
    private func runShot(
        restSeconds: Double = 1.3,
        start: (x: Double, y: Double) = (60, 140),
        velocity: (vx: Double, vy: Double) = (28, -7),
        radius: Double = 6,
        flightFrames: Int = 10
    ) -> (events: [ShotEvent], detector: ShotDetector) {
        var scene = SyntheticScene()
        let detector = ShotDetector(detector: ClassicalBallDetector())
        var events: [ShotEvent] = []
        var frame = 0
        let restFrames = Int(restSeconds * fps)

        for _ in 0..<restFrames {
            let img = scene.frame(t: Double(frame) / fps, balls: [(start.x, start.y, radius)])
            events += detector.process(img, roi: scene.fullROI)
            frame += 1
        }
        for k in 1...flightFrames {
            let x = start.x + velocity.vx * Double(k)
            let y = start.y + velocity.vy * Double(k)
            let inside = x > -radius && x < Double(scene.width) + radius && y > -radius && y < Double(scene.height) + radius
            let img = scene.frame(t: Double(frame) / fps, balls: inside ? [(x, y, radius)] : [])
            events += detector.process(img, roi: scene.fullROI)
            frame += 1
        }
        // Empty frames afterwards so the tracker can finish.
        for _ in 0..<80 {
            let img = scene.frame(t: Double(frame) / fps, balls: [])
            events += detector.process(img, roi: scene.fullROI)
            frame += 1
        }
        return (events, detector)
    }

    private func states(_ events: [ShotEvent]) -> [CaptureState] {
        events.compactMap { if case .stateChanged(let s) = $0 { return s } else { return nil } }
    }

    private func tracks(_ events: [ShotEvent]) -> [ShotTrack] {
        events.compactMap { if case .shot(let t) = $0 { return t } else { return nil } }
    }

    func testFullShotSequence() throws {
        let (events, _) = runShot()
        XCTAssertEqual(Array(states(events).prefix(5)), [.ballDetected, .armed, .shot, .tracking, .result])

        let track = try XCTUnwrap(tracks(events).first)
        XCTAssertGreaterThanOrEqual(track.points.count, 8)
        XCTAssertEqual(track.address.x, 60, accuracy: 0.5)

        // Points move steadily right and up (y decreasing).
        for (a, b) in zip(track.points, track.points.dropFirst()) {
            XCTAssertGreaterThan(b.x, a.x)
            XCTAssertLessThan(b.y, a.y)
            XCTAssertEqual(b.t - a.t, 1 / fps, accuracy: 1e-9)
        }

        let expected = (28.0 * 28 + 7 * 7).squareRoot() * fps
        XCTAssertEqual(try XCTUnwrap(track.approximatePixelSpeed), expected, accuracy: expected * 0.03)
    }

    func testShotTimeIsFirstMissingFrame() throws {
        let (events, _) = runShot(restSeconds: 1.3)
        let track = try XCTUnwrap(tracks(events).first)
        let restFrames = Int(1.3 * fps)
        XCTAssertEqual(track.shotTime, Double(restFrames) / fps, accuracy: 1e-9)
        XCTAssertEqual(track.points.first?.t ?? 0, Double(restFrames) / fps, accuracy: 1e-9)
    }

    func testFastShotLeavesFrameQuickly() throws {
        // Driver-like: crosses the frame in a few frames.
        let (events, _) = runShot(velocity: (70, -15), flightFrames: 6)
        let track = try XCTUnwrap(tracks(events).first)
        XCTAssertGreaterThanOrEqual(track.points.count, 3)
        XCTAssertLessThanOrEqual(track.points.count, 4)
    }

    func testDoesNotArmBeforeOneSecond() {
        let (events, _) = runShot(restSeconds: 0.6)
        XCTAssertFalse(states(events).contains(.armed))
        XCTAssertTrue(tracks(events).isEmpty)
    }

    func testBallPickedUpIsLostNotAShot() {
        var scene = SyntheticScene()
        let detector = ShotDetector(detector: ClassicalBallDetector())
        var events: [ShotEvent] = []
        var frame = 0
        for _ in 0..<300 {
            events += detector.process(scene.frame(t: Double(frame) / fps, balls: [(80, 120, 6)]), roi: scene.fullROI)
            frame += 1
        }
        for _ in 0..<120 {
            events += detector.process(scene.frame(t: Double(frame) / fps, balls: []), roi: scene.fullROI)
            frame += 1
        }
        XCTAssertTrue(states(events).contains(.armed))
        XCTAssertTrue(tracks(events).isEmpty)
        XCTAssertTrue(events.contains { if case .lost = $0 { return true } else { return false } })
        XCTAssertEqual(detector.state, .idle)
    }

    func testReturnsToIdleAfterResultAndRearms() {
        var scene = SyntheticScene()
        let detector = ShotDetector(detector: ClassicalBallDetector())
        var events: [ShotEvent] = []
        var frame = 0
        func feed(_ balls: [(x: Double, y: Double, r: Double)], _ n: Int) {
            for _ in 0..<n {
                events += detector.process(scene.frame(t: Double(frame) / fps, balls: balls), roi: scene.fullROI)
                frame += 1
            }
        }
        feed([(60, 140, 6)], 300)
        for k in 1...8 { feed([(60 + 28 * Double(k), 140 - 7 * Double(k), 6)], 1) }
        feed([], 400) // result hold passes
        feed([(70, 140, 6)], 300) // new ball placed
        XCTAssertEqual(tracks(events).count, 1)
        XCTAssertEqual(detector.state, .armed)
    }

    func testStrobeKeepsBrightestPixels() throws {
        var scene = SyntheticScene()
        scene.noise = 0
        let frames = [
            scene.frame(t: 0, balls: [(50, 50, 5)]),
            scene.frame(t: 1, balls: [(150, 60, 5)]),
        ]
        let strobe = try XCTUnwrap(Strobe.lighten(frames))
        XCTAssertEqual(strobe[50, 50], 230)
        XCTAssertEqual(strobe[150, 60], 230)
        XCTAssertEqual(strobe[100, 100], 30)
    }
}
