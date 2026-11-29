import Charts
import SwiftUI
import SwingCore

/// Carry per shot and carry dispersion per club (excluded shots left out).
struct ChartsView: View {
    let session: SessionRecord?

    @AppStorage("speedUnit") private var speedUnit: SpeedUnit = .mph
    @AppStorage("distanceUnit") private var distanceUnit: DistanceUnit = .meters

    var body: some View {
        let fmt = ShotFormatter(speedUnit: speedUnit, distanceUnit: distanceUnit)
        let shots = session?.includedShots.filter { $0.carry != nil } ?? []

        ScrollView {
            if shots.isEmpty {
                Text("No shots with carry yet.")
                    .foregroundStyle(Theme.label)
                    .padding(.top, 100)
            } else {
                VStack(alignment: .leading, spacing: 24) {
                    carryPerShot(shots, fmt)
                    dispersion(shots, fmt)
                }
                .padding(16)
            }
        }
    }

    private func carryPerShot(_ shots: [Shot], _ fmt: ShotFormatter) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CARRY PER SHOT (\(fmt.unit(.carry)))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.label)
            Chart {
                ForEach(Array(shots.enumerated()), id: \.element.id) { index, shot in
                    BarMark(
                        x: .value("Shot", index + 1),
                        y: .value("Carry", fmt.convert(.carry, shot.carry ?? 0))
                    )
                    .foregroundStyle(by: .value("Club", shot.club?.shortName ?? "–"))
                }
            }
            .chartXAxisLabel("Shot")
            .frame(height: 220)
        }
        .padding(12)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
    }

    private func dispersion(_ shots: [Shot], _ fmt: ShotFormatter) -> some View {
        let summaries = SessionStats.byClub(shots)
        let clubNames = summaries.map { $0.club?.shortName ?? "–" }

        return VStack(alignment: .leading, spacing: 8) {
            Text("CARRY DISPERSION BY CLUB (\(fmt.unit(.carry)))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.label)
            Chart {
                ForEach(summaries, id: \.club) { summary in
                    if let stat = summary.stats[.carry] {
                        let name = summary.club?.shortName ?? "–"
                        RuleMark(
                            x: .value("Club", name),
                            yStart: .value("Low", fmt.convert(.carry, stat.mean - stat.stdDev)),
                            yEnd: .value("High", fmt.convert(.carry, stat.mean + stat.stdDev))
                        )
                        .lineStyle(StrokeStyle(lineWidth: 10, lineCap: .round))
                        .foregroundStyle(Theme.accent.opacity(0.35))

                        PointMark(
                            x: .value("Club", name),
                            y: .value("Mean", fmt.convert(.carry, stat.mean))
                        )
                        .symbol(.diamond)
                        .symbolSize(120)
                        .foregroundStyle(Theme.accent)
                    }
                }
                ForEach(shots) { shot in
                    PointMark(
                        x: .value("Club", shot.club?.shortName ?? "–"),
                        y: .value("Carry", fmt.convert(.carry, shot.carry ?? 0))
                    )
                    .symbolSize(30)
                    .foregroundStyle(.white.opacity(0.8))
                }
            }
            .chartXScale(domain: clubNames)
            .frame(height: 240)
            Text("Dots: shots. Diamond: average. Bar: ± 1 std dev.")
                .font(.caption2)
                .foregroundStyle(Theme.label)
        }
        .padding(12)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
    }
}
