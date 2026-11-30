import Foundation

/// Launch conditions for the flight model. SI units: m/s, degrees, rpm.
public struct LaunchConditions: Equatable, Sendable {
    public var ballSpeed: Double
    public var launchAngle: Double
    public var spinRPM: Double

    public init(ballSpeed: Double, launchAngle: Double, spinRPM: Double) {
        self.ballSpeed = ballSpeed
        self.launchAngle = launchAngle
        self.spinRPM = spinRPM
    }
}

/// Result of a simulated flight. Meters, seconds, degrees.
public struct FlightResult: Equatable, Sendable {
    public var carry: Double
    public var apexHeight: Double
    public var descentAngle: Double
    public var flightTime: Double
    /// (x, height) samples every `sampleInterval` seconds, for drawing the trajectory.
    public var path: [FlightPoint]
}

public struct FlightPoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
}

/// Air and ball constants.
public struct FlightEnvironment: Equatable, Sendable {
    /// kg/m³. 1.19 ≈ sea level at 25 °C, close to the conditions launch monitors normalize to.
    public var airDensity = 1.19
    public var ballMass = 0.04593
    public var ballDiameter = 0.04267
    public var gravity = 9.81

    public init() {}
}

/// 2D ballistic golf ball flight with drag and Magnus lift.
/// No side spin, wind or roll: it predicts carry in the vertical plane.
///
/// Coefficients use the spin ratio S = r·ω / v plus a speed term for drag (the
/// dimples make drag drop at high Reynolds numbers). They were fitted by grid
/// search to TrackMan's published PGA Tour averages; carry lands within ~4.5 %
/// for driver, 3 wood, 5 iron, 7 iron and PW (see FlightModelTests). Constant spin
/// fitted better than any decay rate, so spin is held constant through the flight.
public enum FlightModel {
    public static let sampleInterval = 0.05

    /// Drag coefficient for spin ratio `s` at speed `v` m/s.
    static func dragCoefficient(_ s: Double, speed v: Double) -> Double {
        let speedTerm = 0.18 * (min(max(v, 20), 90) / 50 - 1)
        return max(0.1, 0.24 + 0.15 * s - speedTerm)
    }

    /// Lift coefficient for spin ratio `s`.
    static func liftCoefficient(_ s: Double) -> Double {
        let clamped = min(max(s, 0), 0.5)
        return 0.56 * pow(clamped, 0.55)
    }

    public static func simulate(
        _ launch: LaunchConditions,
        environment env: FlightEnvironment = FlightEnvironment(),
        dt: Double = 0.002
    ) -> FlightResult {
        let radius = env.ballDiameter / 2
        let area = Double.pi * radius * radius
        let k = 0.5 * env.airDensity * area / env.ballMass
        let omega = launch.spinRPM * 2 * Double.pi / 60

        let angle = launch.launchAngle * Double.pi / 180
        var state = State(x: 0, y: 0, vx: launch.ballSpeed * cos(angle), vy: launch.ballSpeed * sin(angle))
        var t = 0.0
        var apex = 0.0
        var path = [FlightPoint(x: 0, y: 0)]
        var nextSample = sampleInterval

        func derivative(_ s: State) -> State {
            let v = max((s.vx * s.vx + s.vy * s.vy).squareRoot(), 1e-6)
            let spinRatio = radius * omega / v
            let cd = dragCoefficient(spinRatio, speed: v)
            let cl = liftCoefficient(spinRatio)
            // Drag opposes velocity; lift is perpendicular (backspin lifts).
            let ax = -k * v * (cd * s.vx + cl * s.vy)
            let ay = -k * v * (cd * s.vy - cl * s.vx) - env.gravity
            return State(x: s.vx, y: s.vy, vx: ax, vy: ay)
        }

        guard launch.ballSpeed > 0 else {
            return FlightResult(carry: 0, apexHeight: 0, descentAngle: 0, flightTime: 0, path: path)
        }

        // RK4 until the ball comes back down through height 0 (max 20 s).
        while t < 20 {
            let k1 = derivative(state)
            let k2 = derivative(state + k1 * (dt / 2))
            let k3 = derivative(state + k2 * (dt / 2))
            let k4 = derivative(state + k3 * dt)
            let next = state + (k1 + k2 * 2 + k3 * 2 + k4) * (dt / 6)

            if next.y < 0 && next.vy < 0 && t > 0 {
                // Interpolate the landing point between the two steps.
                let f = state.y / (state.y - next.y)
                let landing = state + (next - state) * f
                let landT = t + dt * f
                path.append(FlightPoint(x: landing.x, y: 0))
                let descent = atan2(-landing.vy, landing.vx) * 180 / Double.pi
                return FlightResult(carry: landing.x, apexHeight: apex, descentAngle: descent, flightTime: landT, path: path)
            }

            state = next
            t += dt
            apex = max(apex, state.y)
            if t >= nextSample {
                path.append(FlightPoint(x: state.x, y: state.y))
                nextSample += sampleInterval
            }
        }
        // Never landed (absurd input): report what we have.
        let descent = atan2(-state.vy, state.vx) * 180 / Double.pi
        return FlightResult(carry: state.x, apexHeight: apex, descentAngle: descent, flightTime: t, path: path)
    }

    // MARK: - Spin estimate

    /// v1 does not measure spin. With a club we use its typical spin; without one we
    /// pick the club whose typical launch angle is closest to the measured one.
    public static func estimatedSpin(club: Club?, launchAngle: Double) -> Double {
        if let club { return club.profile.spinRPM }
        let nearest = Club.allCases.min {
            abs($0.profile.launchAngle - launchAngle) < abs($1.profile.launchAngle - launchAngle)
        }
        return nearest?.profile.spinRPM ?? Club.iron7.profile.spinRPM
    }

    /// Fills spin (estimated) and the flight results of a measured shot.
    public static func complete(_ shot: Shot, environment: FlightEnvironment = FlightEnvironment()) -> Shot {
        var out = shot
        let spin = shot.spinRate ?? estimatedSpin(club: shot.club, launchAngle: shot.launchAngle)
        let result = simulate(
            LaunchConditions(ballSpeed: shot.ballSpeed, launchAngle: shot.launchAngle, spinRPM: spin),
            environment: environment
        )
        out.spinRate = spin
        if shot.spinRate == nil { out.spinIsEstimated = true }
        out.carry = result.carry
        out.apexHeight = result.apexHeight
        out.descentAngle = result.descentAngle
        out.flightTime = result.flightTime
        return out
    }

    // MARK: - Vector helper

    struct State {
        var x, y, vx, vy: Double

        static func + (a: State, b: State) -> State {
            State(x: a.x + b.x, y: a.y + b.y, vx: a.vx + b.vx, vy: a.vy + b.vy)
        }

        static func - (a: State, b: State) -> State {
            State(x: a.x - b.x, y: a.y - b.y, vx: a.vx - b.vx, vy: a.vy - b.vy)
        }

        static func * (a: State, s: Double) -> State {
            State(x: a.x * s, y: a.y * s, vx: a.vx * s, vy: a.vy * s)
        }
    }
}
