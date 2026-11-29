import Foundation

/// Mean and spread of one metric.
public struct Stat: Equatable, Sendable {
    public let mean: Double
    public let stdDev: Double
    public let count: Int

    public init(mean: Double, stdDev: Double, count: Int) {
        self.mean = mean
        self.stdDev = stdDev
        self.count = count
    }
}

public enum Statistics {
    /// Mean and sample standard deviation (n - 1). Std dev is 0 for a single value.
    public static func summarize(_ values: [Double]) -> Stat? {
        guard !values.isEmpty else { return nil }
        let n = Double(values.count)
        let mean = values.reduce(0, +) / n
        guard values.count > 1 else { return Stat(mean: mean, stdDev: 0, count: 1) }
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / (n - 1)
        return Stat(mean: mean, stdDev: variance.squareRoot(), count: values.count)
    }
}

/// Columns of the session table, in display order.
public enum ShotMetric: String, CaseIterable, Sendable {
    case ballSpeed
    case launchAngle
    case carry
    case apexHeight
    case descentAngle
    case flightTime
    case spinRate

    /// Raw SI value of this metric for a shot.
    public func value(of shot: Shot) -> Double? {
        switch self {
        case .ballSpeed: return shot.ballSpeed
        case .launchAngle: return shot.launchAngle
        case .carry: return shot.carry
        case .apexHeight: return shot.apexHeight
        case .descentAngle: return shot.descentAngle
        case .flightTime: return shot.flightTime
        case .spinRate: return shot.spinRate
        }
    }

    /// True for values that come from the flight model and therefore depend on spin.
    public var dependsOnSpin: Bool {
        switch self {
        case .ballSpeed, .launchAngle: return false
        case .carry, .apexHeight, .descentAngle, .flightTime, .spinRate: return true
        }
    }
}

/// Averages for one club in a session.
public struct ClubSummary: Equatable, Sendable {
    public let club: Club?
    public let shotCount: Int
    public let stats: [ShotMetric: Stat]
}

public enum SessionStats {
    /// One summary per club, in bag order (driver first), untagged shots last.
    public static func byClub(_ shots: [Shot]) -> [ClubSummary] {
        let groups = Dictionary(grouping: shots, by: { $0.club })
        let order: [Club?] = Club.allCases.map { Optional($0) } + [nil]
        return order.compactMap { club in
            guard let group = groups[club], !group.isEmpty else { return nil }
            var stats: [ShotMetric: Stat] = [:]
            for metric in ShotMetric.allCases {
                if let stat = Statistics.summarize(group.compactMap { metric.value(of: $0) }) {
                    stats[metric] = stat
                }
            }
            return ClubSummary(club: club, shotCount: group.count, stats: stats)
        }
    }
}
