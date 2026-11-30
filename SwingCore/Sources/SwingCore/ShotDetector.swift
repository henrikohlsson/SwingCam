import Foundation

/// The resting ball before the shot.
public struct AddressBall: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var radius: Double

    public init(x: Double, y: Double, radius: Double) {
        self.x = x
        self.y = y
        self.radius = radius
    }
}

/// One ball position in flight.
public struct TrackPoint: Codable, Equatable, Sendable {
    /// Presentation timestamp, seconds.
    public var t: Double
    public var x: Double
    public var y: Double
    public var radius: Double

    public init(t: Double, x: Double, y: Double, radius: Double) {
        self.t = t
        self.x = x
        self.y = y
        self.radius = radius
    }
}

/// Everything measured in pixels for one shot. `LaunchCalculator` turns this
/// into ball speed and launch angle.
public struct ShotTrack: Codable, Equatable, Sendable {
    /// Timestamp of the first frame where the ball had left the address.
    public var shotTime: Double
    public var address: AddressBall
    public var points: [TrackPoint]
    /// Processing frame size the pixel coordinates refer to.
    public var imageWidth: Int
    public var imageHeight: Int

    public init(shotTime: Double, address: AddressBall, points: [TrackPoint], imageWidth: Int, imageHeight: Int) {
        self.shotTime = shotTime
        self.address = address
        self.points = points
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
    }

    /// Rough straight-line speed from first to last point, pixels per second.
    public var approximatePixelSpeed: Double? {
        guard let a = points.first, let b = points.last, b.t > a.t else { return nil }
        let dx = b.x - a.x, dy = b.y - a.y
        return (dx * dx + dy * dy).squareRoot() / (b.t - a.t)
    }
}

/// Timing and geometry rules for the state machine.
public struct ShotDetectorConfig: Codable, Equatable, Sendable {
    /// Ball must sit still this long before the system arms.
    public var addressStableSeconds = 1.0
    /// Allowed jitter of a resting ball, as a fraction of its radius (min 2 px).
    public var stationaryTolerance = 0.35
    /// Ball missing from the address for this many frames means it was hit.
    public var missingFramesForShot = 2
    public var maxTrackPoints = 15
    public var minTrackPoints = 3
    /// Give up tracking this long after the shot.
    public var trackTimeout = 0.25
    /// Stop tracking after this many frames without a match (once we have minTrackPoints).
    public var maxMissedFrames = 3
    /// Keep showing RESULT this long before looking for a new ball.
    public var resultHoldSeconds = 1.5

    public init() {}
}

public enum ShotEvent: Equatable, Sendable {
    case stateChanged(CaptureState)
    case shot(ShotTrack)
    /// The address ball disappeared but no flight was found (picked up, missed, too dark).
    case lost(reason: String)
}

/// IDLE → BALL_DETECTED → ARMED → SHOT → TRACKING → RESULT → IDLE.
///
/// Feed every frame in order with `process`. Runs on one queue; not thread safe.
public final class ShotDetector {
    public let detector: BallDetector
    public var config: ShotDetectorConfig

    public private(set) var state: CaptureState = .idle
    public private(set) var address: AddressBall?
    public private(set) var trackPoints: [TrackPoint] = []
    public private(set) var lastCandidates: [BallCandidate] = []
    public private(set) var lastTrack: ShotTrack?

    private var stableSince: Double?
    private var missingCount = 0
    private var firstMissingTime: Double?
    /// Candidates from frames where the ball was missing but the shot was not confirmed yet.
    private var pendingFrames: [(t: Double, candidates: [BallCandidate])] = []
    private var shotTime = 0.0
    private var missedFrames = 0
    private var resultTime = 0.0
    private var imageSize = (width: 0, height: 0)

    public init(detector: BallDetector, config: ShotDetectorConfig = ShotDetectorConfig()) {
        self.detector = detector
        self.config = config
    }

    public func reset() {
        address = nil
        stableSince = nil
        trackPoints = []
        pendingFrames = []
        missingCount = 0
        firstMissingTime = nil
        state = .idle
    }

    @discardableResult
    public func process(_ image: GrayImage, roi: PixelRect) -> [ShotEvent] {
        imageSize = (image.width, image.height)
        let candidates = detector.detect(in: image, roi: roi)
        lastCandidates = candidates
        let t = image.timestamp
        var events: [ShotEvent] = []

        switch state {
        case .idle, .ballDetected:
            lookForAddressBall(candidates, t, &events)
        case .armed:
            watchAddress(candidates, t, &events)
        case .shot, .tracking:
            track(candidates, t, &events)
        case .result:
            if t - resultTime >= config.resultHoldSeconds {
                address = nil
                stableSince = nil
                set(.idle, &events)
                lookForAddressBall(candidates, t, &events)
            }
        }
        return events
    }

    // MARK: - States

    private func tolerance(_ a: AddressBall) -> Double {
        max(2, config.stationaryTolerance * a.radius)
    }

    private func lookForAddressBall(_ candidates: [BallCandidate], _ t: Double, _ events: inout [ShotEvent]) {
        let round = candidates.filter(\.isRound)
        let pick: BallCandidate?
        if let a = address {
            pick = round.min { $0.distance(toX: a.x, y: a.y) < $1.distance(toX: a.x, y: a.y) }
        } else {
            pick = round.first // largest
        }

        guard let ball = pick else {
            address = nil
            stableSince = nil
            set(.idle, &events)
            return
        }

        if let a = address,
           ball.distance(toX: a.x, y: a.y) <= tolerance(a),
           abs(ball.radius - a.radius) <= 0.35 * a.radius {
            if let since = stableSince, t - since >= config.addressStableSeconds {
                missingCount = 0
                firstMissingTime = nil
                pendingFrames = []
                set(.armed, &events)
            }
        } else {
            address = AddressBall(x: ball.x, y: ball.y, radius: ball.radius)
            stableSince = t
            set(.ballDetected, &events)
        }
    }

    private func watchAddress(_ candidates: [BallCandidate], _ t: Double, _ events: inout [ShotEvent]) {
        guard let a = address else { set(.idle, &events); return }
        let stillThere = candidates.contains {
            $0.distance(toX: a.x, y: a.y) <= max(tolerance(a) * 2, 3) && abs($0.radius - a.radius) <= 0.5 * a.radius
        }
        if stillThere {
            missingCount = 0
            firstMissingTime = nil
            pendingFrames = []
            return
        }

        missingCount += 1
        if firstMissingTime == nil { firstMissingTime = t }
        pendingFrames.append((t, candidates))

        if missingCount >= config.missingFramesForShot {
            shotTime = firstMissingTime ?? t
            trackPoints = []
            missedFrames = 0
            set(.shot, &events)
            set(.tracking, &events)
            let frames = pendingFrames
            pendingFrames = []
            for frame in frames {
                track(frame.candidates, frame.t, &events)
                if state != .tracking { break }
            }
        }
    }

    private func track(_ candidates: [BallCandidate], _ t: Double, _ events: inout [ShotEvent]) {
        guard let a = address else { set(.idle, &events); return }

        if let point = selectFlightPoint(candidates, address: a) {
            trackPoints.append(TrackPoint(t: t, x: point.x, y: point.y, radius: point.radius))
            missedFrames = 0
        } else {
            missedFrames += 1
        }

        if trackPoints.count >= config.maxTrackPoints {
            finish(t, &events)
        } else if missedFrames > config.maxMissedFrames && trackPoints.count >= config.minTrackPoints {
            finish(t, &events)
        } else if t - shotTime > config.trackTimeout {
            if trackPoints.count >= config.minTrackPoints {
                finish(t, &events)
            } else {
                events.append(.lost(reason: "only \(trackPoints.count) flight point(s) found"))
                address = nil
                stableSince = nil
                trackPoints = []
                set(.idle, &events)
            }
        }
    }

    /// Chooses the candidate that continues the flight.
    private func selectFlightPoint(_ candidates: [BallCandidate], address a: AddressBall) -> BallCandidate? {
        let addressArea = Double.pi * a.radius * a.radius
        let valid = candidates.filter { c in
            c.distance(toX: a.x, y: a.y) > 0.8 * a.radius
                && Double(c.area) >= 0.25 * addressArea
                && Double(c.area) <= 6 * addressArea
        }
        guard !valid.isEmpty else { return nil }

        switch trackPoints.count {
        case 0:
            // Closest to the address: the ball has only just left it.
            return valid.min { $0.distance(toX: a.x, y: a.y) < $1.distance(toX: a.x, y: a.y) }
        case 1:
            let last = trackPoints[0]
            let lastDist = hypot(last.x - a.x, last.y - a.y)
            let further = valid.filter { $0.distance(toX: a.x, y: a.y) > lastDist }
            return further.min { $0.distance(toX: last.x, y: last.y) < $1.distance(toX: last.x, y: last.y) }
        default:
            let p1 = trackPoints[trackPoints.count - 2]
            let p2 = trackPoints[trackPoints.count - 1]
            let vx = p2.x - p1.x, vy = p2.y - p1.y
            let px = p2.x + vx, py = p2.y + vy
            let step = (vx * vx + vy * vy).squareRoot()
            let gate = max(4 * a.radius, 0.6 * step)
            let best = valid.min { $0.distance(toX: px, y: py) < $1.distance(toX: px, y: py) }
            guard let best, best.distance(toX: px, y: py) <= gate else { return nil }
            return best
        }
    }

    private func finish(_ t: Double, _ events: inout [ShotEvent]) {
        guard let a = address else { return }
        let track = ShotTrack(
            shotTime: shotTime, address: a, points: trackPoints,
            imageWidth: imageSize.width, imageHeight: imageSize.height
        )
        lastTrack = track
        events.append(.shot(track))
        resultTime = t
        set(.result, &events)
    }

    private func set(_ newState: CaptureState, _ events: inout [ShotEvent]) {
        guard newState != state else { return }
        state = newState
        events.append(.stateChanged(newState))
    }
}

/// Strobe image: per-pixel maximum of several frames, so every ball position shows.
public enum Strobe {
    public static func lighten(_ frames: [GrayImage]) -> GrayImage? {
        guard var out = frames.first else { return nil }
        for frame in frames.dropFirst() where frame.width == out.width && frame.height == out.height {
            out.pixels.withUnsafeMutableBufferPointer { dst in
                frame.pixels.withUnsafeBufferPointer { src in
                    for i in 0..<dst.count where src[i] > dst[i] {
                        dst[i] = src[i]
                    }
                }
            }
        }
        return out
    }
}
