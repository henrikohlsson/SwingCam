import Foundation

/// How the camera sees the world, needed to turn pixels into meters and degrees.
public struct CameraGeometry: Codable, Equatable, Sendable {
    /// Unit vector pointing world-up in image pixel coordinates (y grows downward).
    /// Comes from the accelerometer on the live camera, from the video transform in video test.
    public var upX: Double
    public var upY: Double
    /// User correction for the ball-size scale. 1 = trust the measured ball radius.
    /// Above 1 makes speeds higher.
    public var scaleCorrection: Double
    /// Horizontal field of view of the processing frame, degrees. Only used to show
    /// the estimated camera distance.
    public var horizontalFOV: Double?

    public init(upX: Double = 0, upY: Double = -1, scaleCorrection: Double = 1, horizontalFOV: Double? = nil) {
        let length = (upX * upX + upY * upY).squareRoot()
        if length > 1e-6 {
            self.upX = upX / length
            self.upY = upY / length
        } else {
            self.upX = 0
            self.upY = -1
        }
        self.scaleCorrection = scaleCorrection
        self.horizontalFOV = horizontalFOV
    }

    /// Camera held upright with image-up = world-up.
    public static let upright = CameraGeometry()

    /// Camera roll: angle between image-up and world-up, degrees (positive = clockwise).
    public var rollDegrees: Double {
        atan2(upX, -upY) * 180 / Double.pi
    }
}

/// Ball speed and launch angle measured from one tracked shot.
public struct LaunchMeasurement: Equatable, Sendable {
    /// m/s at impact.
    public var ballSpeed: Double
    /// Degrees above horizontal.
    public var launchAngle: Double
    /// +1 when the ball flew toward image-right (relative to world-up), -1 toward the left.
    public var direction: Int
    /// Scale from the address ball, after the user correction.
    public var metersPerPixel: Double
    /// Points kept for the fit (outliers removed).
    public var pointsUsed: Int
    /// Fit residual, pixels.
    public var rmsPixels: Double
    /// 0...1
    public var confidence: Double
    /// Rough camera-to-ball distance from the ball size and field of view, meters.
    public var cameraDistance: Double?
    /// Human-readable reasons that lowered the confidence.
    public var warnings: [String]
}

/// Turns a pixel `ShotTrack` into ball speed and launch angle.
///
/// Calibration: a golf ball is 42.67 mm across, so the ball radius at address gives
/// meters per pixel in the plane of the ball. This assumes the ball flies roughly
/// parallel to the sensor (camera side-on to the target line).
public enum LaunchCalculator {
    public static let ballDiameter = 0.04267
    static let gravity = 9.81
    /// Air drag used to extrapolate the fitted speed back to the moment of impact.
    static let dragPerSpeedSquared = 0.5 * 1.19 * 0.25 * (Double.pi * 0.021335 * 0.021335) / 0.04593

    public static func measure(_ track: ShotTrack, geometry: CameraGeometry = .upright) -> LaunchMeasurement? {
        let points = track.points.sorted { $0.t < $1.t }
        guard points.count >= 3, track.address.radius > 0.5 else { return nil }

        let metersPerPixel = (ballDiameter / 2) / track.address.radius * geometry.scaleCorrection
        // World axes in the image: up, and horizontal (up rotated 90° clockwise = image-right when upright).
        let ux = geometry.upX, uy = geometry.upY
        let hx = -uy, hy = ux

        let samples: [FitSample] = points.map { p in
            let dx = (p.x - track.address.x) * metersPerPixel
            let dy = (p.y - track.address.y) * metersPerPixel
            let t = p.t - track.shotTime
            let horizontal = dx * hx + dy * hy
            let vertical = dx * ux + dy * uy
            // Add back the gravity drop so the vertical motion is linear in time.
            return FitSample(t: t, x: horizontal, y: vertical + 0.5 * gravity * t * t)
        }

        var kept = samples
        var fit = linearFit(kept)
        var warnings: [String] = []

        // Drop up to 3 points that do not follow the line (club head, reflections).
        let minPixels = 1.5 * metersPerPixel
        for _ in 0..<3 where kept.count > 4 {
            let residuals = kept.map { fit.residual($0.t, $0.x, $0.y) }
            guard let worst = residuals.indices.max(by: { residuals[$0] < residuals[$1] }) else { break }
            let others = residuals.enumerated().filter { $0.offset != worst }.map(\.element)
            let rmsOthers = (others.reduce(0) { $0 + $1 * $1 } / Double(others.count)).squareRoot()
            guard residuals[worst] > max(minPixels, 3 * rmsOthers) else { break }
            kept.remove(at: worst)
            fit = linearFit(kept)
        }
        if kept.count < samples.count {
            warnings.append("\(samples.count - kept.count) outlier point(s) ignored")
        }

        var vx = fit.vx
        let vy = fit.vy
        let direction = vx >= 0 ? 1 : -1
        vx = abs(vx)

        let fittedSpeed = (vx * vx + vy * vy).squareRoot()
        // The fit gives the average speed over the track; add back the drag loss up to that time.
        let meanT = kept.reduce(0) { $0 + $1.t } / Double(kept.count)
        let ballSpeed = fittedSpeed + dragPerSpeedSquared * fittedSpeed * fittedSpeed * max(0, meanT)
        let launchAngle = atan2(vy, vx) * 180 / Double.pi

        let rmsMeters = (kept.reduce(0) { $0 + pow(fit.residual($1.t, $1.x, $1.y), 2) } / Double(kept.count)).squareRoot()
        let rmsPixels = rmsMeters / metersPerPixel

        // Confidence: enough points, a straight track, plausible numbers.
        var confidence = min(1, Double(kept.count) / 8)
        confidence *= 1 / (1 + pow(rmsPixels / 2, 2))
        if kept.count < 5 { warnings.append("only \(kept.count) points") }
        if rmsPixels > 2 { warnings.append(String(format: "ragged track (%.1f px)", rmsPixels)) }
        if ballSpeed < 3 || ballSpeed > 100 {
            confidence *= 0.3
            warnings.append(String(format: "implausible speed %.0f m/s", ballSpeed))
        }
        if launchAngle < -5 || launchAngle > 65 {
            confidence *= 0.3
            warnings.append(String(format: "implausible launch %.0f°", launchAngle))
        }
        if track.address.radius < 4 {
            confidence *= 0.7
            warnings.append(String(format: "ball only %.1f px: move the camera closer", track.address.radius))
        }

        var distance: Double?
        if let fov = geometry.horizontalFOV, fov > 1, track.imageWidth > 0 {
            let focalPixels = Double(track.imageWidth) / 2 / tan(fov / 2 * Double.pi / 180)
            distance = focalPixels * (ballDiameter / 2) / track.address.radius
        }

        return LaunchMeasurement(
            ballSpeed: ballSpeed,
            launchAngle: launchAngle,
            direction: direction,
            metersPerPixel: metersPerPixel,
            pointsUsed: kept.count,
            rmsPixels: rmsPixels,
            confidence: max(0, min(1, confidence)),
            cameraDistance: distance,
            warnings: warnings
        )
    }

    /// Camera-to-ball distance for a resting ball of `radius` pixels.
    public static func cameraDistance(ballRadius radius: Double, imageWidth: Int, horizontalFOV fov: Double) -> Double? {
        guard radius > 0, fov > 1, imageWidth > 0 else { return nil }
        let focalPixels = Double(imageWidth) / 2 / tan(fov / 2 * Double.pi / 180)
        return focalPixels * (ballDiameter / 2) / radius
    }

    // MARK: - Fit

    struct LineFit {
        var x0, vx, y0, vy: Double

        func residual(_ t: Double, _ x: Double, _ y: Double) -> Double {
            let ex = x - (x0 + vx * t), ey = y - (y0 + vy * t)
            return (ex * ex + ey * ey).squareRoot()
        }
    }

    /// Least squares x(t) = x0 + vx·t, y(t) = y0 + vy·t.
    private static func linearFit(_ samples: [FitSample]) -> LineFit {
        let n = Double(samples.count)
        let mt = samples.reduce(0) { $0 + $1.t } / n
        let mx = samples.reduce(0) { $0 + $1.x } / n
        let my = samples.reduce(0) { $0 + $1.y } / n
        var stt = 0.0, stx = 0.0, sty = 0.0
        for s in samples {
            let dt = s.t - mt
            stt += dt * dt
            stx += dt * (s.x - mx)
            sty += dt * (s.y - my)
        }
        guard stt > 0 else { return LineFit(x0: mx, vx: 0, y0: my, vy: 0) }
        let vx = stx / stt, vy = sty / stt
        return LineFit(x0: mx - vx * mt, vx: vx, y0: my - vy * mt, vy: vy)
    }
}

/// One track point in world meters (vertical with gravity removed).
struct FitSample {
    var t: Double
    var x: Double
    var y: Double
}
