import Foundation

/// CSV export of a session, in the user's display units.
public enum ShotCSV {
    public static func make(_ shots: [Shot], speedUnit: SpeedUnit, distanceUnit: DistanceUnit) -> String {
        let header = [
            "shot", "time", "club",
            "ball_speed_\(speedUnit.rawValue)", "launch_angle_deg",
            "carry_\(distanceUnit.label)", "apex_\(distanceUnit.label)",
            "descent_angle_deg", "flight_time_s", "spin_rpm",
            "spin_estimated", "confidence", "tracked_points", "simulated",
        ]
        var lines = [header.joined(separator: ",")]
        let iso = ISO8601DateFormatter()

        for (index, shot) in shots.enumerated() {
            let row: [String] = [
                String(index + 1),
                iso.string(from: shot.timestamp),
                shot.club?.shortName ?? "",
                number(speedUnit.convert(mps: shot.ballSpeed), 1),
                number(shot.launchAngle, 1),
                number(shot.carry.map { distanceUnit.convert(meters: $0) }, 1),
                number(shot.apexHeight.map { distanceUnit.convert(meters: $0) }, 1),
                number(shot.descentAngle, 1),
                number(shot.flightTime, 2),
                number(shot.spinRate, 0),
                shot.spinIsEstimated ? "1" : "0",
                number(shot.confidence, 2),
                String(shot.trackedPoints),
                shot.isSimulated ? "1" : "0",
            ]
            lines.append(row.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func number(_ value: Double?, _ decimals: Int) -> String {
        guard let value else { return "" }
        return String(format: "%.\(decimals)f", value)
    }
}
