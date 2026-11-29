import SwiftUI
import SwingCore

/// Big tiles for the newest shot.
struct LiveView: View {
    @ObservedObject var model: DisplayModel
    @AppStorage("speedUnit") private var speedUnit: SpeedUnit = .mph
    @AppStorage("distanceUnit") private var distanceUnit: DistanceUnit = .meters

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            if let session = model.currentSession, let record = session.sortedShots.last {
                let shot = record.shot
                let fmt = ShotFormatter(speedUnit: speedUnit, distanceUnit: distanceUnit)
                VStack(spacing: 12) {
                    HStack(spacing: 8) {
                        Text("SHOT \(session.sortedShots.count)")
                            .font(.headline)
                            .foregroundStyle(Theme.accent)
                        Spacer()
                        Text(shot.club?.displayName ?? "No club")
                            .font(.headline)
                            .foregroundStyle(.white)
                        if shot.isSimulated { Badge(text: "TEST", color: Theme.accent) }
                        if record.isExcluded { Badge(text: "EXCLUDED", color: Theme.label) }
                    }

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(ShotMetric.allCases) { metric in
                            ShotTileView(
                                title: metric.title,
                                value: fmt.string(metric, of: shot),
                                unit: fmt.unit(metric),
                                estimated: fmt.isEstimated(metric, for: shot)
                            )
                        }
                        ShotTileView(title: "CONFIDENCE", value: String(format: "%.0f", shot.confidence * 100), unit: "%", estimated: false)
                    }

                    if let data = record.strobeJPEG, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(16)
                .id(record.id)
                .transition(.opacity)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.system(size: 48))
                        .foregroundStyle(Theme.label)
                    Text(model.peer.isConnected ? "Waiting for the first shot…" : "Waiting for the camera phone…")
                        .foregroundStyle(Theme.label)
                    Button {
                        model.addFakeShot()
                    } label: {
                        Label("Add test shot", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.bordered)
                    .tint(Theme.accent)
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 100)
            }
        }
        .animation(.easeOut(duration: 0.25), value: model.latestShotID)
    }
}

struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color, in: Capsule())
            .foregroundStyle(.black)
    }
}

struct ShotTileView: View {
    let title: String
    let value: String
    let unit: String
    let estimated: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.label)
                Spacer()
                if estimated {
                    Text("est.")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.warning)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(unit)
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
    }
}
