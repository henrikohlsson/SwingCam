import SwiftUI
import SwingCore

/// Details and strobe image for one shot.
struct ShotDetailView: View {
    @ObservedObject var model: DisplayModel
    let record: ShotRecord

    @AppStorage("speedUnit") private var speedUnit: SpeedUnit = .mph
    @AppStorage("distanceUnit") private var distanceUnit: DistanceUnit = .meters
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let shot = record.shot
        let fmt = ShotFormatter(speedUnit: speedUnit, distanceUnit: distanceUnit)

        NavigationStack {
            List {
                if let data = record.strobeJPEG, let image = UIImage(data: data) {
                    Section {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .listRowInsets(EdgeInsets())
                    }
                }

                Section("Shot") {
                    row("Club", shot.club?.displayName ?? "–")
                    row("Time", shot.timestamp.formatted(date: .abbreviated, time: .standard))
                    ForEach(ShotMetric.allCases) { metric in
                        row(
                            metric.title.capitalized,
                            fmt.string(metric, of: shot) + " " + fmt.unit(metric)
                                + (fmt.isEstimated(metric, for: shot) ? "  (est.)" : "")
                        )
                    }
                }

                Section("Quality") {
                    row("Confidence", String(format: "%.0f %%", shot.confidence * 100))
                    row("Tracked points", "\(shot.trackedPoints)")
                    row("Source", shot.isSimulated ? "Test shot" : "Camera")
                    row("In stats", record.isExcluded ? "No (excluded)" : "Yes")
                }

                Section {
                    Button {
                        model.toggleExcluded(record)
                    } label: {
                        Label(record.isExcluded ? "Include in stats" : "Exclude from stats",
                              systemImage: record.isExcluded ? "eye" : "eye.slash")
                    }
                    Button(role: .destructive) {
                        model.delete(record)
                        dismiss()
                    } label: {
                        Label("Delete shot", systemImage: "trash")
                    }
                }
            }
            .navigationTitle(shot.club?.displayName ?? "Shot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.label)
            Spacer()
            Text(value).monospacedDigit()
        }
    }
}
