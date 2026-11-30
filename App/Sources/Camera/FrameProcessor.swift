import Accelerate
import CoreGraphics
import CoreVideo
import SwingCore
import UIKit

/// Converts the luma plane of a camera / video frame into the downscaled gray image.
enum LumaScaler {
    /// Scales plane 0 of a bi-planar YUV pixel buffer into `image` (no allocation).
    @discardableResult
    static func scale(_ pixelBuffer: CVPixelBuffer, into image: inout GrayImage) -> Bool {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard CVPixelBufferGetPlaneCount(pixelBuffer) >= 1,
              let luma = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else { return false }

        var source = vImage_Buffer(
            data: luma,
            height: vImagePixelCount(CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)),
            width: vImagePixelCount(CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)),
            rowBytes: CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        )
        let width = image.width, height = image.height
        let error = image.pixels.withUnsafeMutableBytes { dst -> vImage_Error in
            var target = vImage_Buffer(
                data: dst.baseAddress,
                height: vImagePixelCount(height),
                width: vImagePixelCount(width),
                rowBytes: width
            )
            return vImageScale_Planar8(&source, &target, nil, vImage_Flags(kvImageNoFlags))
        }
        return error == kvImageNoError
    }
}

/// What the camera UI draws over the preview.
struct DetectionOverlay {
    var state: CaptureState = .idle
    var candidates: [BallCandidate] = []
    var address: AddressBall?
    var track: [TrackPoint] = []
    var threshold: UInt8 = 0
    var processingMs: Double = 0
    var imageWidth = CaptureController.processingWidth
    var imageHeight = CaptureController.processingHeight
    var mask: CGImage?
}

/// A finished shot with its strobe image and measured launch.
struct CapturedShot: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let track: ShotTrack
    let measurement: LaunchMeasurement?
    let strobe: UIImage?
    let strobeJPEG: Data?

    /// The shot to send to the display. Club and flight are filled in there
    /// (the display knows the selected club, which sets the estimated spin).
    var shot: Shot? {
        guard let m = measurement else { return nil }
        return Shot(
            timestamp: timestamp,
            ballSpeed: m.ballSpeed,
            launchAngle: m.launchAngle,
            confidence: m.confidence,
            trackedPoints: m.pointsUsed
        )
    }

    /// Short summary for HUD captions and titles.
    var summaryText: String {
        guard let m = measurement else {
            return "\(track.points.count) pts · no measurement"
        }
        return String(format: "%.1f mph · %.1f° · %d pts · %.0f%%",
                      Units.mph(fromMps: m.ballSpeed), m.launchAngle, m.pointsUsed, m.confidence * 100)
    }
}

/// Runs detection + the shot state machine on each frame and builds strobe
/// images from the ring buffer. Used by live capture and by video test mode.
/// Must be used from a single queue.
final class FrameProcessor {
    let detector = ClassicalBallDetector()
    let shotDetector: ShotDetector
    let ring: FrameRingBuffer
    var debugMask = false
    /// Up direction and scale used to turn the pixel track into speed and launch angle.
    var geometry = CameraGeometry.upright

    private var lastProcessingMs = 0.0
    private var frameCounter = 0
    private var mask: CGImage?

    init(ring: FrameRingBuffer) {
        self.ring = ring
        shotDetector = ShotDetector(detector: detector)
    }

    /// Process one frame that is already in the ring buffer.
    func process(_ frame: GrayImage, roi: NormalizedRect) -> (events: [ShotEvent], shot: CapturedShot?) {
        let start = CACurrentMediaTime()
        let pixelROI = roi.pixelRect(width: frame.width, height: frame.height)
        let events = shotDetector.process(frame, roi: pixelROI)
        lastProcessingMs = (CACurrentMediaTime() - start) * 1000

        frameCounter += 1
        if debugMask, frameCounter % 24 == 0 {
            mask = Self.cgImage(detector.mask(for: frame, roi: pixelROI))
        } else if !debugMask {
            mask = nil
        }

        var shot: CapturedShot?
        for event in events {
            if case .shot(let track) = event {
                shot = makeStrobe(for: track)
            }
        }
        return (events, shot)
    }

    func overlay() -> DetectionOverlay {
        var o = DetectionOverlay()
        o.state = shotDetector.state
        o.candidates = shotDetector.lastCandidates
        o.address = shotDetector.address
        o.track = shotDetector.state == .result ? (shotDetector.lastTrack?.points ?? []) : shotDetector.trackPoints
        o.threshold = detector.lastThreshold
        o.processingMs = lastProcessingMs
        o.imageWidth = ring.width
        o.imageHeight = ring.height
        o.mask = mask
        return o
    }

    func reset() {
        shotDetector.reset()
    }

    // MARK: - Strobe

    /// Lighten-blends the buffered frames of the flight and draws the tracked points.
    private func makeStrobe(for track: ShotTrack) -> CapturedShot {
        let measurement = LaunchCalculator.measure(track, geometry: geometry)
        let first = (track.points.first?.t ?? track.shotTime) - 0.001
        let last = (track.points.last?.t ?? track.shotTime) + 0.001
        var frames: [GrayImage] = []
        var addressFrame: GrayImage?
        for i in 0..<ring.count {
            let f = ring.frame(at: i)
            if f.timestamp < track.shotTime { addressFrame = f }
            if f.timestamp >= first && f.timestamp <= last { frames.append(f) }
        }
        if let addressFrame { frames.insert(addressFrame, at: 0) }

        guard let composite = Strobe.lighten(frames), let cg = Self.cgImage(composite) else {
            return CapturedShot(track: track, measurement: measurement, strobe: nil, strobeJPEG: nil)
        }
        let image = StrobeRenderer.render(base: cg, track: track, measurement: measurement)
        return CapturedShot(track: track, measurement: measurement, strobe: image, strobeJPEG: image.jpegData(compressionQuality: 0.75))
    }

    static func cgImage(_ image: GrayImage) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(image.pixels) as CFData) else { return nil }
        return CGImage(
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: image.width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

/// Draws the address circle and tracked points on a strobe image.
enum StrobeRenderer {
    static func render(base: CGImage, track: ShotTrack, measurement: LaunchMeasurement?) -> UIImage {
        let size = CGSize(width: base.width, height: base.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIImage(cgImage: base).draw(in: CGRect(origin: .zero, size: size))
            let cg = ctx.cgContext

            let a = track.address
            UIColor.systemGreen.setStroke()
            cg.setLineWidth(2)
            cg.strokeEllipse(in: CGRect(x: a.x - a.radius - 3, y: a.y - a.radius - 3, width: 2 * a.radius + 6, height: 2 * a.radius + 6))

            UIColor.orange.setStroke()
            UIColor.orange.setFill()
            cg.setLineWidth(1.5)
            for (i, p) in track.points.enumerated() {
                cg.strokeEllipse(in: CGRect(x: p.x - p.radius - 2, y: p.y - p.radius - 2, width: 2 * p.radius + 4, height: 2 * p.radius + 4))
                cg.fillEllipse(in: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3))
                if i > 0 {
                    let q = track.points[i - 1]
                    cg.move(to: CGPoint(x: q.x, y: q.y))
                    cg.addLine(to: CGPoint(x: p.x, y: p.y))
                    cg.strokePath()
                }
            }

            let text: NSString
            if let m = measurement {
                text = String(format: "%.1f mph  %.1f°  %d pts  %.0f%%",
                              Units.mph(fromMps: m.ballSpeed), m.launchAngle, m.pointsUsed, m.confidence * 100) as NSString
            } else {
                text = "\(track.points.count) points, no measurement" as NSString
            }
            text.draw(at: CGPoint(x: 8, y: 6), withAttributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 14, weight: .semibold),
                .foregroundColor: UIColor.orange,
            ])
        }
    }
}
