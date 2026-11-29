import Foundation

/// One measured (or simulated) golf shot.
///
/// All values are stored in SI units: meters, seconds, m/s, degrees, rpm.
/// Convert for display with `Units`.
public struct Shot: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var club: Club?

    /// Ball speed right after impact, m/s.
    public var ballSpeed: Double
    /// Vertical launch angle, degrees above horizontal.
    public var launchAngle: Double

    /// Carry distance, meters (from the flight model).
    public var carry: Double?
    /// Maximum height, meters (from the flight model).
    public var apexHeight: Double?
    /// Angle at landing, degrees (from the flight model).
    public var descentAngle: Double?
    /// Time in the air until landing, seconds (from the flight model).
    public var flightTime: Double?

    /// Backspin, rpm. Not measured in v1.
    public var spinRate: Double?
    /// True when spin (and everything derived from it) is an estimate.
    public var spinIsEstimated: Bool

    /// Phase 2: club head speed, m/s.
    public var clubSpeed: Double?
    /// Phase 2: ball speed / club speed.
    public var smashFactor: Double?

    /// 0...1, how much we trust this measurement.
    public var confidence: Double
    /// Number of ball positions used for the fit.
    public var trackedPoints: Int
    /// True for fake test shots that did not come from the camera.
    public var isSimulated: Bool

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        club: Club? = nil,
        ballSpeed: Double,
        launchAngle: Double,
        carry: Double? = nil,
        apexHeight: Double? = nil,
        descentAngle: Double? = nil,
        flightTime: Double? = nil,
        spinRate: Double? = nil,
        spinIsEstimated: Bool = true,
        clubSpeed: Double? = nil,
        smashFactor: Double? = nil,
        confidence: Double = 0,
        trackedPoints: Int = 0,
        isSimulated: Bool = false
    ) {
        self.id = id
        self.timestamp = timestamp
        self.club = club
        self.ballSpeed = ballSpeed
        self.launchAngle = launchAngle
        self.carry = carry
        self.apexHeight = apexHeight
        self.descentAngle = descentAngle
        self.flightTime = flightTime
        self.spinRate = spinRate
        self.spinIsEstimated = spinIsEstimated
        self.clubSpeed = clubSpeed
        self.smashFactor = smashFactor
        self.confidence = confidence
        self.trackedPoints = trackedPoints
        self.isSimulated = isSimulated
    }
}
