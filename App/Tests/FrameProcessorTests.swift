import XCTest
import SwingCore
@testable import SwingCam

final class FrameProcessorTests: XCTestCase {
    private func frame(t: Double, ball: (x: Double, y: Double)?) -> GrayImage {
        var img = GrayImage(width: 640, height: 360, timestamp: t, fill: 25)
        if let ball {
            let r = 8.0
            for y in max(0, Int(ball.y - r))...min(359, Int(ball.y + r)) {
                for x in max(0, Int(ball.x - r))...min(639, Int(ball.x + r)) {
                    let dx = Double(x) - ball.x, dy = Double(y) - ball.y
                    if dx * dx + dy * dy <= r * r { img[x, y] = 235 }
                }
            }
        }
        return img
    }

    func testDetectsShotAndBuildsStrobe() throws {
        let ring = FrameRingBuffer(width: 640, height: 360, capacity: 120)
        let processor = FrameProcessor(ring: ring)
        var shots: [CapturedShot] = []
        var n = 0
        func feed(_ ball: (x: Double, y: Double)?) {
            let f = frame(t: Double(n) / 240, ball: ball)
            ring.append(f)
            if let shot = processor.process(f, roi: .full).shot { shots.append(shot) }
            n += 1
        }

        for _ in 0..<300 { feed((100, 300)) }
        XCTAssertEqual(processor.overlay().state, .armed)
        for k in 1...12 { feed((100 + 40 * Double(k), 300 - 12 * Double(k))) }
        for _ in 0..<40 { feed(nil) }

        let shot = try XCTUnwrap(shots.first)
        XCTAssertGreaterThanOrEqual(shot.track.points.count, 10)
        let jpeg = try XCTUnwrap(shot.strobeJPEG)
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
        XCTAssertEqual(shot.strobe?.size.width, 640)

        // 40 px right and 12 px up per frame with an 8 px ball:
        // 25.6 m/s horizontal, 7.7 m/s up → ≈26.7 m/s at ≈16.7°.
        let m = try XCTUnwrap(shot.measurement)
        XCTAssertEqual(m.ballSpeed, 26.7, accuracy: 2)
        XCTAssertEqual(m.launchAngle, 16.7, accuracy: 2)
        XCTAssertEqual(m.direction, 1)
        let sent = try XCTUnwrap(shot.shot)
        XCTAssertFalse(sent.isSimulated)
        XCTAssertNil(sent.carry)
    }

    func testVideoGeometryFromTransform() {
        // Identity: stored frame is already upright.
        let upright = VideoAnalyzer.videoGeometry(.identity)
        XCTAssertEqual(upright.upX, 0, accuracy: 1e-9)
        XCTAssertEqual(upright.upY, -1, accuracy: 1e-9)
        // Rotated 180°: up points down in the stored frame.
        let flipped = VideoAnalyzer.videoGeometry(CGAffineTransform(rotationAngle: .pi))
        XCTAssertEqual(flipped.upY, 1, accuracy: 1e-9)
    }

    func testGravityToImageUp() throws {
        // Phone in landscape, top to the left: gravity along device −x → image up is −y.
        let up = try XCTUnwrap(GravitySensor.imageUp(gravityX: -1, gravityY: 0))
        XCTAssertEqual(up.x, 0, accuracy: 1e-9)
        XCTAssertEqual(up.y, -1, accuracy: 1e-9)
        // Phone flat on a table: no usable direction.
        XCTAssertNil(GravitySensor.imageUp(gravityX: 0.05, gravityY: 0.05))
    }

    func testGrayToCGImage() throws {
        let image = try XCTUnwrap(FrameProcessor.cgImage(GrayImage(width: 4, height: 2, fill: 128)))
        XCTAssertEqual(image.width, 4)
        XCTAssertEqual(image.height, 2)
    }
}
