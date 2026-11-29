import SwiftUI
import SwingCore

/// One row per shot plus per-club averages. Portrait shows the key columns,
/// landscape shows all of them.
struct SessionTableView: View {
    @ObservedObject var model: DisplayModel
    let session: SessionRecord?

    @AppStorage("speedUnit") private var speedUnit: SpeedUnit = .mph
    @AppStorage("distanceUnit") private var distanceUnit: DistanceUnit = .meters
    @State private var detail: ShotRecord?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > 600
            let layout = TableLayout(wide: wide)
            let fmt = ShotFormatter(speedUnit: speedUnit, distanceUnit: distanceUnit)

            if let session, !session.shots.isEmpty {
                let records = session.sortedShots
                List {
                    Section {
                        HeaderRow(layout: layout, fmt: fmt)
                        ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                            ShotRow(
                                number: index + 1,
                                record: record,
                                layout: layout,
                                fmt: fmt,
                                isLatest: record.id == model.latestShotID
                            )
                            .contentShape(Rectangle())
                            .onTapGesture { detail = record }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    model.delete(record)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    model.toggleExcluded(record)
                                } label: {
                                    Label(record.isExcluded ? "Include" : "Exclude",
                                          systemImage: record.isExcluded ? "eye" : "eye.slash")
                                }
                                .tint(.orange)
                            }
                        }
                    } footer: {
                        Text("Tap a shot for details. Swipe left to exclude a bad shot from the stats or delete it.")
                    }

                    Section("Averages by club (± std dev)") {
                        ForEach(SessionStats.byClub(session.includedShots), id: \.club) { summary in
                            SummaryRows(summary: summary, layout: layout, fmt: fmt)
                        }
                    }

                    Section {
                        ShareLink(
                            item: CSVExport(session: session, speedUnit: speedUnit, distanceUnit: distanceUnit),
                            preview: SharePreview(CSVExport.fileName(for: session))
                        ) {
                            Label("Export CSV", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .listStyle(.plain)
                .environment(\.defaultMinListRowHeight, 30)
                .scrollContentBackground(.hidden)
                .sheet(item: $detail) { record in
                    ShotDetailView(model: model, record: record)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "tablecells")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.label)
                    Text("No shots in this session yet.")
                        .foregroundStyle(Theme.label)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// Column widths for portrait and landscape.
struct TableLayout {
    let wide: Bool

    var metrics: [ShotMetric] {
        wide ? ShotMetric.allCases : [.ballSpeed, .launchAngle, .carry, .apexHeight, .descentAngle]
    }

    let numberWidth: CGFloat = 26
    let clubWidth: CGFloat = 30
    let timeWidth: CGFloat = 64
    var metricWidth: CGFloat { wide ? 64 : 56 }
    let confidenceWidth: CGFloat = 44
}

private struct HeaderRow: View {
    let layout: TableLayout
    let fmt: ShotFormatter

    var body: some View {
        HStack(spacing: 0) {
            cell("#", layout.numberWidth, .leading)
            cell("Club", layout.clubWidth, .leading)
            if layout.wide { cell("Time", layout.timeWidth, .leading) }
            ForEach(layout.metrics) { metric in
                VStack(alignment: .trailing, spacing: 0) {
                    Text(metric.shortTitle)
                    Text(fmt.unit(metric)).font(.system(size: 9))
                }
                .frame(width: layout.metricWidth, alignment: .trailing)
            }
            if layout.wide { cell("Conf", layout.confidenceWidth, .trailing) }
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Theme.label)
        .listRowBackground(Color.black)
    }

    private func cell(_ text: String, _ width: CGFloat, _ alignment: Alignment) -> some View {
        Text(text).frame(width: width, alignment: alignment)
    }
}

private struct ShotRow: View {
    let number: Int
    let record: ShotRecord
    let layout: TableLayout
    let fmt: ShotFormatter
    let isLatest: Bool

    var body: some View {
        let shot = record.shot
        HStack(spacing: 0) {
            Text("\(number)").frame(width: layout.numberWidth, alignment: .leading)
            Text(shot.club?.shortName ?? "–").frame(width: layout.clubWidth, alignment: .leading)
            if layout.wide {
                Text(shot.timestamp.formatted(date: .omitted, time: .shortened))
                    .frame(width: layout.timeWidth, alignment: .leading)
            }
            ForEach(layout.metrics) { metric in
                Text(fmt.string(metric, of: shot) + (fmt.isEstimated(metric, for: shot) && metric == .spinRate ? "*" : ""))
                    .frame(width: layout.metricWidth, alignment: .trailing)
            }
            if layout.wide {
                Text(String(format: "%.0f%%", shot.confidence * 100))
                    .frame(width: layout.confidenceWidth, alignment: .trailing)
            }
        }
        .font(.system(size: 14, weight: isLatest ? .bold : .regular).monospacedDigit())
        .foregroundStyle(record.isExcluded ? Theme.label : (isLatest ? Theme.accent : .white))
        .strikethrough(record.isExcluded)
        .listRowBackground(Color.black)
    }
}

private struct SummaryRows: View {
    let summary: ClubSummary
    let layout: TableLayout
    let fmt: ShotFormatter

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 0) {
                Text(summary.club?.shortName ?? "–")
                    .frame(width: layout.numberWidth + layout.clubWidth, alignment: .leading)
                if layout.wide { Text("n=\(summary.shotCount)").frame(width: layout.timeWidth, alignment: .leading) }
                ForEach(layout.metrics) { metric in
                    Text(fmt.string(metric, summary.stats[metric]?.mean))
                        .frame(width: layout.metricWidth, alignment: .trailing)
                }
            }
            .font(.system(size: 14, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white)

            HStack(spacing: 0) {
                Text(layout.wide ? "" : "n=\(summary.shotCount)")
                    .frame(width: layout.numberWidth + layout.clubWidth, alignment: .leading)
                if layout.wide { Color.clear.frame(width: layout.timeWidth, height: 1) }
                ForEach(layout.metrics) { metric in
                    Text(spread(metric))
                        .frame(width: layout.metricWidth, alignment: .trailing)
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(Theme.label)
        }
        .listRowBackground(Color.black)
    }

    /// Std dev scales like the value itself (no offset), so the same conversion applies.
    private func spread(_ metric: ShotMetric) -> String {
        guard let sd = summary.stats[metric]?.stdDev else { return "" }
        return "±" + fmt.string(metric, sd)
    }
}
