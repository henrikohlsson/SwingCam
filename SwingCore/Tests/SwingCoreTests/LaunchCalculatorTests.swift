import XCTest
@testable import SwingCore

final class LaunchCalculatorTests: XCTestCase {
    /// Builds a pixel track for a ball launched at `speed` m/s and `launch` degrees,
    /// seen by a camera rolled by `roll` degrees, flying toward `direction` (+1 right / -1 left).
    private func makeTrack(
        speed: Double, launch: Double, radius: Double = 8, roll: Double = 0, direction: Double = 1,
        frames: Int = 7, noise: Double = 0, outlierAt: Int? = nil
    ) -> (ShotTrack, CameraGeometry) {
        let mpp = (LaunchCalculator.ballDiameter / 2) / radius
        let rollRad = roll * Double.pi / 180
        // World-up in image coordinates for a camera rolled clockwise by `roll`.
        let up = (x: sin(rollRad), y: -cos(rollRad))
        let horizontal = (x: -up.y, y: up.x)
        let a = AddressBall(x: 320, y: 250, radius: radius)
        let shotTime = 10.0
        let launchRad = launch * Double.pi / 180
        var rng = SplitMix64(seed: 7)

        var points: [TrackPoint] = []
        for k in 0..<frames {
            let t = Double(k + 1) / 240
            let wx = direction * speed * cos(launchRad) * t
            let wy = speed * sin(launchRad) * t - 0.5 * 9.81 * t * t
            var px = a.x + (wx * horizontal.x + wy * up.x) / mpp
            var py = a.y + (wx * horizontal.y + wy * up.y) / mpp
            if noise > 0 {
                px += noise * FakeShotGenerator.gaussian(using: &rng)
                py += noise * FakeShotGenerator.gaussian(using: &rng)
            }
            if k == outlierAt { py += 25 }
            points.append(TrackPoint(t: shotTime + t, x: px, y: py, radius: radius))
        }
        let track = ShotTrack(shotTime: shotTime, address: a, points: points, imageWidth: 640, imageHeight: 360)
        return (track, CameraGeometry(upX: up.x, upY: up.y, horizontalFOV: 64))
    }

    func testRecoversSpeedAndLaunch() throws {
        let (track, geometry) = makeTrack(speed: 50, launch: 16)
        let m = try XCTUnwrap(LaunchCalculator.measure(track, geometry: geometry))
        // The drag allowance adds a little on top of the drag-free synthetic speed.
        XCTAssertEqual(m.ballSpeed, 50, accuracy: 0.6)
        XCTAssertEqual(m.launchAngle, 16, accuracy: 0.2)
        XCTAssertEqual(m.direction, 1)
        XCTAssertGreaterThan(m.confidence, 0.8)
    }

    func testHandlesRollAndLeftwardFlight() throws {
        let (track, geometry) = makeTrack(speed: 70, launch: 11, roll: 7, direction: -1)
        XCTAssertEqual(geometry.rollDegrees, 7, accuracy: 1e-6)
        let m = try XCTUnwrap(LaunchCalculator.measure(track, geometry: geometry))
        XCTAssertEqual(m.ballSpeed, 70, accuracy: 1.0)
        XCTAssertEqual(m.launchAngle, 11, accuracy: 0.2)
        XCTAssertEqual(m.direction, -1)
    }

    func testIgnoringRollGivesWrongAngle() throws {
        let (track, _) = makeTrack(speed: 50, launch: 16, roll: 5)
        let m = try XCTUnwrap(LaunchCalculator.measure(track, geometry: .upright))
        XCTAssertEqual(m.launchAngle, 11, accuracy: 0.5)
    }

    func testScaleCorrection() throws {
        let (track, geometry) = makeTrack(speed: 50, launch: 16)
        var corrected = geometry
        corrected.scaleCorrection = 1.1
        let base = try XCTUnwrap(LaunchCalculator.measure(track, geometry: geometry))
        let m = try XCTUnwrap(LaunchCalculator.measure(track, geometry: corrected))
        XCTAssertEqual(m.ballSpeed / base.ballSpeed, 1.1, accuracy: 0.01)
        // Gravity is removed in meters, so the angle moves only very slightly.
        XCTAssertEqual(m.launchAngle, base.launchAngle, accuracy: 0.1)
    }

    func testNoisyTrackStaysClose() throws {
        let (track, geometry) = makeTrack(speed: 45, launch: 24, frames: 10, noise: 0.7)
        let m = try XCTUnwrap(LaunchCalculator.measure(track, geometry: geometry))
        XCTAssertEqual(m.ballSpeed, 45, accuracy: 1.5)
        XCTAssertEqual(m.launchAngle, 24, accuracy: 1.5)
    }

    func testOutlierIsRemoved() throws {
        let (track, geometry) = makeTrack(speed: 50, launch: 16, frames: 8, outlierAt: 0)
        let m = try XCTUnwrap(LaunchCalculator.measure(track, geometry: geometry))
        XCTAssertEqual(m.pointsUsed, 7)
        XCTAssertEqual(m.launchAngle, 16, accuracy: 0.3)
        XCTAssertFalse(m.warnings.isEmpty)
    }

    func testTooFewPointsGivesNil() {
        let (track, geometry) = makeTrack(speed: 50, launch: 16, frames: 2)
        XCTAssertNil(LaunchCalculator.measure(track, geometry: geometry))
    }

    func testCameraDistanceFromBallSize() throws {
        // 64° FOV over 640 px: focal ≈ 512 px. Radius 8 px → 512 * 0.021335 / 8 ≈ 1.37 m.
        let d = try XCTUnwrap(LaunchCalculator.cameraDistance(ballRadius: 8, imageWidth: 640, horizontalFOV: 64))
        XCTAssertEqual(d, 1.37, accuracy: 0.03)
    }

    func testGeometryNormalizesUpVector() {
        let g = CameraGeometry(upX: 0, upY: -5)
        XCTAssertEqual(g.upY, -1)
        XCTAssertEqual(g.rollDegrees, 0, accuracy: 1e-9)
    }
}
