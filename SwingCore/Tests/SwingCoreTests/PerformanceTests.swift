import Foundation
import XCTest
@testable import SwingCore

/// Run with `swift test -c release --filter PerformanceTests` for meaningful numbers.
final class PerformanceTests: XCTestCase {
    func testDetectorTimePerFrame() {
        var scene = SyntheticScene()
        scene.width = 640
        scene.height = 360
        let frames = (0..<20).map { i in scene.frame(t: Double(i), balls: [(100 + Double(i) * 20, 200, 9)]) }
        let detector = ShotDetector(detector: ClassicalBallDetector())
        let roi = scene.fullROI

        let start = Date()
        let rounds = 50
        for _ in 0..<rounds {
            for f in frames { detector.process(f, roi: roi) }
        }
        let perFrameMs = Date().timeIntervalSince(start) / Double(rounds * frames.count) * 1000
        print(String(format: "PERF detector: %.3f ms per 640x360 frame (budget at 240 fps: 4.17 ms)", perFrameMs))
    }
}
