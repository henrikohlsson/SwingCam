/// Golf clubs that can be tagged on a shot.
public enum Club: String, Codable, CaseIterable, Identifiable, Sendable {
    case driver
    case wood3
    case wood5
    case hybrid
    case iron3
    case iron4
    case iron5
    case iron6
    case iron7
    case iron8
    case iron9
    case pitchingWedge
    case gapWedge
    case sandWedge
    case lobWedge

    public var id: String { rawValue }

    /// Short label used in tables and pickers.
    public var shortName: String {
        switch self {
        case .driver: return "Dr"
        case .wood3: return "3W"
        case .wood5: return "5W"
        case .hybrid: return "Hy"
        case .iron3: return "3i"
        case .iron4: return "4i"
        case .iron5: return "5i"
        case .iron6: return "6i"
        case .iron7: return "7i"
        case .iron8: return "8i"
        case .iron9: return "9i"
        case .pitchingWedge: return "PW"
        case .gapWedge: return "GW"
        case .sandWedge: return "SW"
        case .lobWedge: return "LW"
        }
    }

    /// Full name for headers and detail views.
    public var displayName: String {
        switch self {
        case .driver: return "Driver"
        case .wood3: return "3 Wood"
        case .wood5: return "5 Wood"
        case .hybrid: return "Hybrid"
        case .iron3: return "3 Iron"
        case .iron4: return "4 Iron"
        case .iron5: return "5 Iron"
        case .iron6: return "6 Iron"
        case .iron7: return "7 Iron"
        case .iron8: return "8 Iron"
        case .iron9: return "9 Iron"
        case .pitchingWedge: return "Pitching Wedge"
        case .gapWedge: return "Gap Wedge"
        case .sandWedge: return "Sand Wedge"
        case .lobWedge: return "Lob Wedge"
        }
    }

    /// Typical amateur/low-handicap values for this club. Used for estimated
    /// spin (v1 does not measure spin) and for generating fake test shots.
    public var profile: ClubProfile {
        switch self {
        case .driver: return ClubProfile(ballSpeed: 74, launchAngle: 11, spinRPM: 2700, carry: 210, apex: 32, descentAngle: 38)
        case .wood3: return ClubProfile(ballSpeed: 70, launchAngle: 9.5, spinRPM: 3600, carry: 195, apex: 29, descentAngle: 43)
        case .wood5: return ClubProfile(ballSpeed: 67, launchAngle: 10, spinRPM: 4300, carry: 180, apex: 28, descentAngle: 47)
        case .hybrid: return ClubProfile(ballSpeed: 65, launchAngle: 10.5, spinRPM: 4500, carry: 175, apex: 27, descentAngle: 47)
        case .iron3: return ClubProfile(ballSpeed: 63, launchAngle: 10.5, spinRPM: 4600, carry: 170, apex: 25, descentAngle: 46)
        case .iron4: return ClubProfile(ballSpeed: 61, launchAngle: 11, spinRPM: 4800, carry: 162, apex: 26, descentAngle: 47)
        case .iron5: return ClubProfile(ballSpeed: 59, launchAngle: 12, spinRPM: 5400, carry: 155, apex: 28, descentAngle: 49)
        case .iron6: return ClubProfile(ballSpeed: 57, launchAngle: 14, spinRPM: 6200, carry: 145, apex: 28, descentAngle: 50)
        case .iron7: return ClubProfile(ballSpeed: 54, launchAngle: 16, spinRPM: 7000, carry: 135, apex: 29, descentAngle: 50)
        case .iron8: return ClubProfile(ballSpeed: 51, launchAngle: 18, spinRPM: 7900, carry: 125, apex: 28, descentAngle: 50)
        case .iron9: return ClubProfile(ballSpeed: 48, launchAngle: 20, spinRPM: 8600, carry: 115, apex: 28, descentAngle: 51)
        case .pitchingWedge: return ClubProfile(ballSpeed: 45, launchAngle: 24, spinRPM: 9000, carry: 105, apex: 27, descentAngle: 52)
        case .gapWedge: return ClubProfile(ballSpeed: 42, launchAngle: 26, spinRPM: 9300, carry: 92, apex: 25, descentAngle: 52)
        case .sandWedge: return ClubProfile(ballSpeed: 38, launchAngle: 28, spinRPM: 9600, carry: 80, apex: 22, descentAngle: 52)
        case .lobWedge: return ClubProfile(ballSpeed: 34, launchAngle: 30, spinRPM: 10000, carry: 65, apex: 18, descentAngle: 52)
        }
    }
}

/// Typical launch values for a club. Units: m/s, degrees, rpm, meters.
public struct ClubProfile: Codable, Equatable, Sendable {
    public var ballSpeed: Double
    public var launchAngle: Double
    public var spinRPM: Double
    public var carry: Double
    public var apex: Double
    public var descentAngle: Double

    public init(ballSpeed: Double, launchAngle: Double, spinRPM: Double, carry: Double, apex: Double, descentAngle: Double) {
        self.ballSpeed = ballSpeed
        self.launchAngle = launchAngle
        self.spinRPM = spinRPM
        self.carry = carry
        self.apex = apex
        self.descentAngle = descentAngle
    }
}
