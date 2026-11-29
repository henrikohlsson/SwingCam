import XCTest
@testable import SwingCore

final class NormalizedRectTests: XCTestCase {
    func testPixelRect() {
        let rect = NormalizedRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25)
        XCTAssertEqual(rect.pixelRect(width: 640, height: 360), PixelRect(x: 160, y: 180, width: 320, height: 90))
    }

    func testPixelRectStaysInsideImage() {
        let rect = NormalizedRect(x: 0.9, y: 0.9, width: 0.5, height: 0.5)
        let p = rect.pixelRect(width: 100, height: 100)
        XCTAssertEqual(p.maxX, 100)
        XCTAssertEqual(p.maxY, 100)
    }

    func testClamped() {
        let r = NormalizedRect(x: -0.2, y: 0.8, width: 0.5, height: 0.5).clamped()
        XCTAssertEqual(r.x, 0)
        XCTAssertEqual(r.y, 0.5, accuracy: 1e-12)
        let tiny = NormalizedRect(x: 0.5, y: 0.5, width: 0.001, height: 2).clamped(minSize: 0.1)
        XCTAssertEqual(tiny.width, 0.1, accuracy: 1e-12)
        XCTAssertEqual(tiny.height, 1)
        XCTAssertEqual(tiny.y, 0)
    }

    func testCodableRoundTrip() throws {
        let r = NormalizedRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)
        let data = try JSONEncoder().encode(r)
        XCTAssertEqual(try JSONDecoder().decode(NormalizedRect.self, from: data), r)
    }
}

final class GrayImageTests: XCTestCase {
    func testSubscriptAndMean() {
        var img = GrayImage(width: 4, height: 2, fill: 0)
        img[3, 1] = 200
        XCTAssertEqual(img[3, 1], 200)
        XCTAssertEqual(img.meanBrightness(), 25, accuracy: 1e-12)
        XCTAssertEqual(img.meanBrightness(in: PixelRect(x: 2, y: 1, width: 2, height: 1)), 100, accuracy: 1e-12)
    }

    func testMeanWithStepSamples() {
        let img = GrayImage(width: 10, height: 10, fill: 80)
        XCTAssertEqual(img.meanBrightness(step: 3), 80, accuracy: 1e-12)
    }

    func testEmptyRectMeanIsZero() {
        let img = GrayImage(width: 10, height: 10, fill: 80)
        XCTAssertEqual(img.meanBrightness(in: PixelRect(x: 5, y: 5, width: 0, height: 3)), 0)
    }
}

final class FrameRingBufferTests: XCTestCase {
    private func frame(_ value: UInt8, _ t: Double) -> GrayImage {
        GrayImage(width: 4, height: 3, timestamp: t, fill: value)
    }

    func testKeepsNewestFramesInOrder() {
        let ring = FrameRingBuffer(width: 4, height: 3, capacity: 3)
        for i in 0..<5 {
            ring.append(frame(UInt8(i), Double(i) / 240))
        }
        XCTAssertEqual(ring.count, 3)
        XCTAssertEqual(ring.frames().map { $0[0, 0] }, [2, 3, 4])
        XCTAssertEqual(ring.timestamps, [2.0 / 240, 3.0 / 240, 4.0 / 240])
        XCTAssertEqual(ring.newest?[3, 2], 4)
    }

    func testPartiallyFilled() {
        let ring = FrameRingBuffer(width: 4, height: 3, capacity: 5)
        ring.append(frame(7, 1))
        ring.append(frame(8, 2))
        XCTAssertEqual(ring.count, 2)
        XCTAssertEqual(ring.frame(at: 0)[1, 1], 7)
        XCTAssertEqual(ring.frame(at: 1).timestamp, 2)
    }

    func testRemoveAll() {
        let ring = FrameRingBuffer(width: 4, height: 3, capacity: 2)
        ring.append(frame(1, 1))
        ring.removeAll()
        XCTAssertEqual(ring.count, 0)
        XCTAssertNil(ring.newest)
        ring.append(frame(9, 2))
        XCTAssertEqual(ring.frames().map { $0[0, 0] }, [9])
    }

    func testCopiesPixels() {
        let ring = FrameRingBuffer(width: 4, height: 3, capacity: 2)
        var img = frame(5, 0)
        ring.append(img)
        img[0, 0] = 99
        XCTAssertEqual(ring.frame(at: 0)[0, 0], 5, "buffer must not alias the source")
    }
}

final class FPSMeterTests: XCTestCase {
    func testSteady240fps() {
        var meter = FPSMeter(window: 1.0)
        for i in 0..<600 { meter.add(Double(i) / 240) }
        XCTAssertEqual(meter.fps, 240, accuracy: 0.5)
    }

    func testDetectsDroppedFrames() {
        var meter = FPSMeter(window: 1.0)
        // Every other frame dropped: effective 120 fps.
        for i in stride(from: 0, to: 600, by: 2) { meter.add(Double(i) / 240) }
        XCTAssertEqual(meter.fps, 120, accuracy: 0.5)
    }

    func testNeedsTwoFrames() {
        var meter = FPSMeter()
        XCTAssertEqual(meter.fps, 0)
        meter.add(1)
        XCTAssertEqual(meter.fps, 0)
        meter.reset()
        XCTAssertEqual(meter.fps, 0)
    }
}
