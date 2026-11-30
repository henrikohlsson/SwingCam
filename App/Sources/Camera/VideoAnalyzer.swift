import AVFoundation
import CoreTransferable
import Photos
import PhotosUI
import SwiftUI
import SwingCore
import UniformTypeIdentifiers

/// Runs the exact live pipeline (downscale → detector → state machine →
/// strobe) frame by frame on a recorded slow-motion video.
@MainActor
final class VideoAnalyzer: ObservableObject {
    struct Summary {
        var frames = 0
        var duration = 0.0
        var measuredFPS = 0.0
        var nominalFPS = 0.0
        var size = ""
        var lostCount = 0
        var averageProcessingMs = 0.0
    }

    @Published private(set) var isRunning = false
    @Published private(set) var progress = 0.0
    @Published private(set) var status = "Pick a 240 fps slow-motion video."
    @Published private(set) var summary: Summary?
    @Published private(set) var shots: [CapturedShot] = []

    private let log = AppLog.shared
    private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
    }

    // MARK: - Loading

    func load(_ item: PhotosPickerItem, roi: NormalizedRect) {
        task?.cancel()
        shots = []
        summary = nil
        progress = 0
        isRunning = true
        status = "Loading video…"

        task = Task {
            do {
                let asset = try await Self.originalAsset(for: item)
                await analyze(asset, roi: roi)
            } catch {
                status = "Could not load video: \(error.localizedDescription)"
                log.log("Video test: load failed: \(error)")
                isRunning = false
            }
        }
    }

    /// Prefers the original 240 fps file from the photo library (not the
    /// slowed-down 30 fps rendition); falls back to a file copy.
    private static func originalAsset(for item: PhotosPickerItem) async throws -> AVAsset {
        if let id = item.itemIdentifier {
            let auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            if auth == .authorized || auth == .limited,
               let phAsset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject {
                let options = PHVideoRequestOptions()
                options.version = .original
                options.deliveryMode = .highQualityFormat
                options.isNetworkAccessAllowed = true
                let asset: AVAsset? = await withCheckedContinuation { continuation in
                    PHImageManager.default().requestAVAsset(forVideo: phAsset, options: options) { asset, _, _ in
                        continuation.resume(returning: asset)
                    }
                }
                if let asset { return asset }
            }
        }
        guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
            throw CocoaError(.fileReadUnknown)
        }
        return AVURLAsset(url: movie.url)
    }

    // MARK: - Analysis

    private func analyze(_ asset: AVAsset, roi: NormalizedRect) async {
        status = "Analyzing…"
        let result: Result<(Summary, [CapturedShot]), Error> = await Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let output = try await Self.run(asset: asset, roi: roi) { fraction in
                    Task { @MainActor in self?.progress = fraction }
                }
                return .success(output)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let (summary, shots)):
            self.summary = summary
            self.shots = shots
            progress = 1
            status = shots.isEmpty
                ? "No shots found. Check the debug notes below."
                : "Found \(shots.count) shot\(shots.count == 1 ? "" : "s")."
            log.log(String(format: "Video test: %d frames, %.1f fps, %d shot(s), %d lost, %.2f ms/frame",
                           summary.frames, summary.measuredFPS, shots.count, summary.lostCount, summary.averageProcessingMs))
        case .failure(let error):
            status = "Analysis failed: \(error.localizedDescription)"
            log.log("Video test failed: \(error)")
        }
        isRunning = false
    }

    /// Frames come out of the reader in the stored (sensor) orientation; the track's
    /// transform rotates them upright for playback. World-up in the stored frame is the
    /// display-up vector (0, −1) mapped back through the inverse (transposed) rotation.
    nonisolated static func videoGeometry(_ t: CGAffineTransform) -> CameraGeometry {
        let stored = UserDefaults.standard.object(forKey: "scaleCorrection") as? Double ?? 1
        return CameraGeometry(upX: -t.b, upY: -t.d, scaleCorrection: stored)
    }

    nonisolated private static func run(
        asset: AVAsset,
        roi: NormalizedRect,
        progress: @escaping (Double) -> Void
    ) async throws -> (Summary, [CapturedShot]) {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let durationTime = try await asset.load(.duration)
        let frameRate = try await track.load(.nominalFrameRate)
        let naturalSize = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let duration = durationTime.seconds
        let nominalFPS = Double(frameRate)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }

        let ring = FrameRingBuffer(
            width: CaptureController.processingWidth,
            height: CaptureController.processingHeight,
            capacity: CaptureController.ringCapacity
        )
        let processor = FrameProcessor(ring: ring)
        processor.geometry = Self.videoGeometry(transform)
        var frame = GrayImage(width: ring.width, height: ring.height)
        var shots: [CapturedShot] = []
        var summary = Summary()
        summary.duration = duration
        summary.nominalFPS = nominalFPS
        summary.size = "\(Int(naturalSize.width))x\(Int(naturalSize.height))"
        var firstT: Double?
        var lastT = 0.0
        var processingTotal = 0.0

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sample),
                  LumaScaler.scale(pixelBuffer, into: &frame) else { continue }
            let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            frame.timestamp = t
            if firstT == nil { firstT = t }
            lastT = t
            ring.append(frame)

            let result = processor.process(frame, roi: roi)
            processingTotal += processor.overlay().processingMs
            summary.frames += 1
            if let shot = result.shot { shots.append(shot) }
            for event in result.events {
                if case .lost(let reason) = event {
                    summary.lostCount += 1
                    AppLog.shared.log(String(format: "Video test t=%.3f: lost (%@)", t, reason))
                } else if case .stateChanged(let state) = event {
                    AppLog.shared.log(String(format: "Video test t=%.3f: %@", t, state.label))
                }
            }
            if summary.frames % 60 == 0, duration > 0 {
                progress(min(1, (t - (firstT ?? 0)) / duration))
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadUnknown) }

        if let firstT, summary.frames > 1, lastT > firstT {
            summary.measuredFPS = Double(summary.frames - 1) / (lastT - firstT)
        }
        summary.averageProcessingMs = summary.frames > 0 ? processingTotal / Double(summary.frames) : 0
        return (summary, shots)
    }
}

/// File-based fallback when the photo library cannot hand over the original asset.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let target = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "-" + received.file.lastPathComponent)
            try FileManager.default.copyItem(at: received.file, to: target)
            return PickedMovie(url: target)
        }
    }
}

/// Video file test mode screen.
struct VideoTestView: View {
    let cameraROI: NormalizedRect

    @StateObject private var analyzer = VideoAnalyzer()
    @State private var item: PhotosPickerItem?
    @State private var useCameraROI = false
    @State private var enlarged: CapturedShot?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $item, matching: .videos, photoLibrary: .shared()) {
                        Label("Choose slow-motion video", systemImage: "film")
                    }
                    .disabled(analyzer.isRunning)
                    Toggle("Use camera ROI (else full frame)", isOn: $useCameraROI)
                        .disabled(analyzer.isRunning)
                } footer: {
                    Text("Film with the Camera app in Slo-mo (240 fps), same tripod position. The same detection code as live mode runs on every frame.")
                }

                Section("Status") {
                    Text(analyzer.status)
                    if analyzer.isRunning {
                        ProgressView(value: analyzer.progress)
                        Button("Cancel", role: .cancel) { analyzer.cancel() }
                    }
                }

                if let s = analyzer.summary {
                    Section("Video") {
                        row("Frames", "\(s.frames)")
                        row("Size", s.size)
                        row("Frame rate", String(format: "%.1f fps (file says %.0f)", s.measuredFPS, s.nominalFPS))
                        row("Processing", String(format: "%.2f ms / frame", s.averageProcessingMs))
                        row("Lost shots", "\(s.lostCount)")
                        if s.measuredFPS < 200 {
                            Text("This is not a 240 fps file. Use Slo-mo at 240 fps (Settings → Camera → Record Slo-mo).")
                                .foregroundStyle(Theme.warning)
                        }
                    }
                }

                ForEach(Array(analyzer.shots.enumerated()), id: \.element.id) { index, shot in
                    Section("Shot \(index + 1)") {
                        if let image = shot.strobe {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .listRowInsets(EdgeInsets())
                                .onTapGesture { enlarged = shot }
                        }
                        if let m = shot.measurement {
                            row("Ball speed", String(format: "%.1f mph  (%.1f m/s)", Units.mph(fromMps: m.ballSpeed), m.ballSpeed))
                            row("Launch angle", String(format: "%.1f°  (toward %@)", m.launchAngle, m.direction > 0 ? "right" : "left"))
                            if let flight = shot.shot.map({ FlightModel.complete($0) }), let carry = flight.carry {
                                row("Carry (spin estimated)", String(format: "%.0f m / %.0f yd", carry, Units.yards(fromMeters: carry)))
                            }
                            row("Confidence", String(format: "%.0f %%", m.confidence * 100))
                            row("Points used", "\(m.pointsUsed) of \(shot.track.points.count), rms \(String(format: "%.1f", m.rmsPixels)) px")
                            row("Scale", String(format: "%.2f mm / px", m.metersPerPixel * 1000))
                            ForEach(m.warnings, id: \.self) { warning in
                                Text(warning).font(.footnote).foregroundStyle(Theme.warning)
                            }
                        } else {
                            row("Tracked points", "\(shot.track.points.count)")
                            Text("Too few points to measure speed.").foregroundStyle(Theme.warning)
                        }
                        row("Ball radius at address", String(format: "%.1f px", shot.track.address.radius))
                    }
                }
            }
            .navigationTitle("Video test")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        analyzer.cancel()
                        dismiss()
                    }
                }
            }
            .onChange(of: item) { _, newItem in
                guard let newItem else { return }
                analyzer.load(newItem, roi: useCameraROI ? cameraROI : .full)
            }
            .sheet(item: $enlarged) { shot in
                StrobeDetailView(shot: shot)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.label)
            Spacer()
            Text(value).monospacedDigit()
        }
    }
}

/// Full-screen strobe image of one detected shot.
struct StrobeDetailView: View {
    let shot: CapturedShot
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image = shot.strobe {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    Text("No image").foregroundStyle(Theme.label)
                }
            }
            .navigationTitle(shot.summaryText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
