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
    }

    func testGrayToCGImage() throws {
        let image = try XCTUnwrap(FrameProcessor.cgImage(GrayImage(width: 4, height: 2, fill: 128)))
        XCTAssertEqual(image.width, 4)
        XCTAssertEqual(image.height, 2)
    }
}
