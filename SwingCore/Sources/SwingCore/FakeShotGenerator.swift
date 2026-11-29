import Foundation

/// Small deterministic random number generator so tests can use fixed seeds.
public struct SplitMix64: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) {
        state = seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Creates plausible fake shots for testing the connection and the display UI
/// without hitting balls. These are not physics results.
public enum FakeShotGenerator {
    public static func makeShot(club: Club, timestamp: Date = Date()) -> Shot {
        var rng = SystemRandomNumberGenerator()
        return makeShot(club: club, timestamp: timestamp, using: &rng)
    }

    public static func makeShot<G: RandomNumberGenerator>(
        club: Club,
        timestamp: Date = Date(),
        using rng: inout G
    ) -> Shot {
        let p = club.profile

        let ballSpeed = p.ballSpeed * (1 + 0.03 * gaussian(using: &rng))
        let launch = p.launchAngle + 1.2 * gaussian(using: &rng)
        let speedRatio = ballSpeed / p.ballSpeed
        let carry = p.carry * pow(speedRatio, 1.4) * (1 + 0.02 * gaussian(using: &rng))
        let apex = p.apex * (carry / p.carry) * (1 + 0.04 * gaussian(using: &rng))
        let descent = p.descentAngle + 2 * gaussian(using: &rng)
        // Rough flight time from apex height: time to fall from apex, doubled, plus drag allowance.
        let flightTime = 2 * (2 * max(apex, 1) / 9.81).squareRoot() * 1.15

        return Shot(
            timestamp: timestamp,
            club: club,
            ballSpeed: ballSpeed,
            launchAngle: launch,
            carry: carry,
            apexHeight: apex,
            descentAngle: descent,
            flightTime: flightTime,
            spinRate: p.spinRPM,
            spinIsEstimated: true,
            confidence: Double.random(in: 0.8...1.0, using: &rng),
            trackedPoints: Int.random(in: 12...15, using: &rng),
            isSimulated: true
        )
    }

    /// Standard normal sample (Box-Muller).
    static func gaussian<G: RandomNumberGenerator>(using rng: inout G) -> Double {
        let u1 = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &rng)
        let u2 = Double.random(in: 0..<1, using: &rng)
        return (-2 * log(u1)).squareRoot() * cos(2 * Double.pi * u2)
    }
}
