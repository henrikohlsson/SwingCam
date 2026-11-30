import CoreMotion
import Foundation
import SwingCore

/// Reads gravity from the accelerometer and turns it into the world-up direction
/// in camera image coordinates, so launch angles are measured from true
/// horizontal even when the tripod is not perfectly level.
final class GravitySensor: ObservableObject {
    /// World-up in camera image pixels (x right, y down). Nil until the first reading
    /// or when the phone lies flat (gravity along the lens axis).
    @Published private(set) var up: (x: Double, y: Double)?
    /// Camera roll in degrees: 0 = level, positive = rotated clockwise in the image.
    @Published private(set) var rollDegrees: Double?

    private let motion = CMMotionManager()
    private let queue = OperationQueue()

    init() {
        queue.maxConcurrentOperationCount = 1
        queue.name = "swingcam.gravity"
    }

    var isAvailable: Bool { motion.isDeviceMotionAvailable }

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 0.1
        motion.startDeviceMotionUpdates(to: queue) { [weak self] data, _ in
            guard let self, let g = data?.gravity else { return }
            let up = Self.imageUp(gravityX: g.x, gravityY: g.y)
            DispatchQueue.main.async {
                self.up = up
                self.rollDegrees = up.map { CameraGeometry(upX: $0.x, upY: $0.y).rollDegrees }
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
    }

    /// The back camera delivers landscape frames that are upright when the phone is
    /// held with its top to the left. Then image-right = device −y and image-down =
    /// device −x, so gravity in the image is (−g.y, −g.x) and up is the opposite.
    static func imageUp(gravityX: Double, gravityY: Double) -> (x: Double, y: Double)? {
        let x = gravityY, y = gravityX
        let length = (x * x + y * y).squareRoot()
        // Less than ~17° of gravity in the image plane: phone is flat, direction unreliable.
        guard length > 0.3 else { return nil }
        return (x / length, y / length)
    }
}
