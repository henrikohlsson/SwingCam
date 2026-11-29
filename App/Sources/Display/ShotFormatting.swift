import SwiftUI
import SwingCore

extension ShotMetric: Identifiable {
    public var id: String { rawValue }

    /// Tile label.
    var title: String {
        switch self {
        case .ballSpeed: return "BALL SPEED"
        case .launchAngle: return "LAUNCH ANGLE"
        case .carry: return "CARRY"
        case .apexHeight: return "APEX HEIGHT"
        case .descentAngle: return "DESCENT ANGLE"
        case .flightTime: return "FLIGHT TIME"
        case .spinRate: return "SPIN RATE"
        }
    }

    /// Table column header.
    var shortTitle: String {
        switch self {
        case .ballSpeed: return "Speed"
        case .launchAngle: return "Launch"
        case .carry: return "Carry"
        case .apexHeight: return "Apex"
        case .descentAngle: return "Desc."
        case .flightTime: return "Time"
        case .spinRate: return "Spin"
        }
    }

    var decimals: Int {
        switch self {
        case .spinRate: return 0
        default: return 1
        }
    }
}

/// Converts and formats SI values in the user's chosen units.
struct ShotFormatter {
    var speedUnit: SpeedUnit
    var distanceUnit: DistanceUnit

    func convert(_ metric: ShotMetric, _ value: Double) -> Double {
        switch metric {
        case .ballSpeed: return speedUnit.convert(mps: value)
        case .carry, .apexHeight: return distanceUnit.convert(meters: value)
        default: return value
        }
    }

    func string(_ metric: ShotMetric, _ value: Double?, decimals: Int? = nil) -> String {
        guard let value else { return "–" }
        return String(format: "%.\(decimals ?? metric.decimals)f", convert(metric, value))
    }

    func string(_ metric: ShotMetric, of shot: Shot) -> String {
        string(metric, metric.value(of: shot))
    }

    func unit(_ metric: ShotMetric) -> String {
        switch metric {
        case .ballSpeed: return speedUnit.label
        case .carry, .apexHeight: return distanceUnit.label
        case .launchAngle, .descentAngle: return "deg"
        case .flightTime: return "s"
        case .spinRate: return "rpm"
        }
    }

    func isEstimated(_ metric: ShotMetric, for shot: Shot) -> Bool {
        metric.dependsOnSpin && shot.spinIsEstimated
    }
}
