import Accelerate
import AVFoundation
import SwingCore
import UIKit

/// Live numbers shown in the camera HUD and sent in the heartbeat.
struct CaptureStats: Equatable {
    var fps: Double = 0
    var droppedFrames = 0
    /// Mean brightness inside the ROI, 0...1.
    var lightLevel: Double = 0
    var iso: Float = 0
    var exposureSeconds: Double = 0
    /// True when ISO hit the format maximum, so the image is darker than auto exposure.
    /// Informational only: the measured brightness decides whether it is too dark.
    var isoLimited = false
    var isLocked = false
    var formatText = ""
    var isRunning = false

    /// Below this ROI brightness (after locking) the ball gets lost in noise.
    static let tooDarkThreshold = 0.10

    /// Too little light for the short shutter, judged from the real locked image.
    var isTooDark: Bool { isLocked && lightLevel < Self.tooDarkThreshold }
}

enum CaptureError: LocalizedError {
    case noCamera
    case cannotAddInput
    case cannotAddOutput
    case no240fpsFormat

    var errorDescription: String? {
        switch self {
        case .noCamera: return "No back camera found."
        case .cannotAddInput: return "Cannot use the camera input."
        case .cannotAddOutput: return "Cannot add the video output."
        case .no240fpsFormat: return "This camera has no 240 fps format."
        }
    }
}

/// 240 fps capture: picks a 240 fps format, locks focus, white balance and a
/// short manual exposure, converts each frame to a downscaled grayscale image
/// and keeps the last ~0.5 s in a ring buffer.
final class CaptureController: NSObject, ObservableObject {
    enum Authorization {
        case unknown, authorized, denied
    }

    /// Size of the grayscale frames used for detection.
    static let processingWidth = 640
    static let processingHeight = 360
    static let ringCapacity = 120 // 0.5 s at 240 fps

    @Published private(set) var stats = CaptureStats()
    @Published private(set) var authorization = Authorization.unknown
    @Published private(set) var errorText: String?
    /// Set once the camera is configured, so the preview can follow rotation.
    @Published private(set) var device: AVCaptureDevice?
    /// Horizontal field of view of the active format, degrees.
    @Published private(set) var fieldOfView: Double?

    let session = AVCaptureSession()

    private let sessionQueue = DispatchQueue(label: "swingcam.capture.session")
    private let videoQueue = DispatchQueue(label: "swingcam.capture.video", qos: .userInteractive)
    private let output = AVCaptureVideoDataOutput()
    private var isConfigured = false
    private let log = AppLog.shared

    // Settings shared between the UI and the capture queues.
    private let settingsLock = NSLock()
    private var _roi = NormalizedRect.defaultROI
    private var _shutterDenominator = 2000.0
    private var _geometry = CameraGeometry.upright

    /// Region of interest in normalized sensor coordinates.
    var roi: NormalizedRect {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _roi }
        set { settingsLock.lock(); _roi = newValue; settingsLock.unlock() }
    }

    /// Up direction, scale correction and field of view for speed / launch.
    var geometry: CameraGeometry {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _geometry }
        set { settingsLock.lock(); _geometry = newValue; settingsLock.unlock() }
    }

    /// Target shutter as 1/x seconds (e.g. 2000).
    var shutterDenominator: Double {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _shutterDenominator }
        set { settingsLock.lock(); _shutterDenominator = newValue; settingsLock.unlock() }
    }

    /// Detection overlay for the preview, published ~15 times per second.
    @Published private(set) var overlay = DetectionOverlay()
    /// Most recent detected shot.
    @Published private(set) var lastShot: CapturedShot?
    /// Called on the main thread for every detected shot.
    var onShot: ((CapturedShot) -> Void)?

    /// Shows the threshold mask in the debug overlay.
    func setDebugMask(_ enabled: Bool) {
        videoQueue.async { self.processor.debugMask = enabled }
    }

    /// Forget the current ball and start looking again.
    func resetDetection() {
        videoQueue.async { self.processor.reset() }
    }

    // Video queue state.
    let ring = FrameRingBuffer(width: processingWidth, height: processingHeight, capacity: ringCapacity)
    private lazy var processor = FrameProcessor(ring: ring)
    private var frame = GrayImage(width: processingWidth, height: processingHeight)
    private var lastOverlayPublish = 0.0
    private var fpsMeter = FPSMeter(window: 1.0)
    private var droppedFrames = 0
    private var frameCounter = 0
    private var lightLevel = 0.0
    private var lastPublish = 0.0

    // Session queue state, read on the video queue for publishing.
    private var isoLimited = false
    private var isLocked = false
    private var formatText = ""

    // MARK: - Start / stop

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            authorization = .authorized
            sessionQueue.async { self.configureAndRun() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.authorization = granted ? .authorized : .denied
                    if granted { self.sessionQueue.async { self.configureAndRun() } }
                }
            }
        default:
            authorization = .denied
            log.log("Camera access denied")
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
                self.log.log("Capture stopped")
            }
        }
    }

    /// Let auto focus/exposure settle again, then lock (after moving the tripod or light).
    func relock() {
        sessionQueue.async {
            guard let device = self.currentDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
                device.unlockForConfiguration()
                self.isLocked = false
                self.log.log("Relocking: auto focus/exposure for 1.5 s")
                self.scheduleLock(after: 1.5)
            } catch {
                self.log.log("Relock failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Configuration (session queue)

    private var currentDevice: AVCaptureDevice?

    private func configureAndRun() {
        if !isConfigured {
            do {
                try configure()
                isConfigured = true
            } catch {
                log.log("Capture setup failed: \(error.localizedDescription)")
                DispatchQueue.main.async { self.errorText = error.localizedDescription }
                return
            }
        }
        if !session.isRunning {
            session.startRunning()
            log.log("Capture running: \(formatText)")
        }
        scheduleLock(after: 1.5)
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw CaptureError.noCamera
        }

        session.beginConfiguration()
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CaptureError.cannotAddInput
        }
        session.addInput(input)

        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw CaptureError.cannotAddOutput
        }
        session.addOutput(output)

        if let connection = output.connection(with: .video), connection.isVideoStabilizationSupported {
            connection.preferredVideoStabilizationMode = .off
        }
        session.commitConfiguration()

        // Setting activeFormat switches the session to the .inputPriority preset.
        guard let format = Self.best240fpsFormat(for: device) else { throw CaptureError.no240fpsFormat }
        try device.lockForConfiguration()
        device.activeFormat = format
        let frameDuration = CMTime(value: 1, timescale: 240)
        device.activeVideoMinFrameDuration = frameDuration
        device.activeVideoMaxFrameDuration = frameDuration
        if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
        if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
        if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { device.whiteBalanceMode = .continuousAutoWhiteBalance }
        device.unlockForConfiguration()

        let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        formatText = "\(dims.width)x\(dims.height) @ 240"
        log.log("Format \(formatText), ISO \(format.minISO)-\(format.maxISO), min exposure 1/\(Int(1 / format.minExposureDuration.seconds)) s")
        let fov = Double(format.videoFieldOfView)
        currentDevice = device
        DispatchQueue.main.async {
            self.device = device
            self.fieldOfView = fov > 0 ? fov : nil
        }
    }

    /// Prefers 1280x720 (less data per frame), falls back to 1920x1080, both at 240 fps.
    static func best240fpsFormat(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        let candidates = device.formats.filter { format in
            let subtype = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            guard subtype == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
                || subtype == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange else { return false }
            return format.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 239.9 }
        }
        func rank(_ format: AVCaptureDevice.Format) -> (Int, Int, Int) {
            let d = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let size: Int
            switch (d.width, d.height) {
            case (1280, 720): size = 0
            case (1920, 1080): size = 1
            default: size = 2
            }
            let fullRange = CMFormatDescriptionGetMediaSubType(format.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            return (size, fullRange ? 0 : 1, Int(d.width) * Int(d.height))
        }
        return candidates.min { rank($0) < rank($1) }
    }

    private func scheduleLock(after seconds: Double) {
        sessionQueue.asyncAfter(deadline: .now() + seconds) { self.lockCamera() }
    }

    /// Locks focus and white balance, then switches to a short manual exposure
    /// with ISO raised to keep the same brightness as auto exposure measured.
    private func lockCamera() {
        guard let device = currentDevice else { return }
        do {
            try device.lockForConfiguration()
        } catch {
            log.log("Lock failed: \(error.localizedDescription)")
            return
        }
        defer { device.unlockForConfiguration() }

        if device.isFocusModeSupported(.locked) { device.focusMode = .locked }
        if device.isWhiteBalanceModeSupported(.locked) { device.whiteBalanceMode = .locked }

        let format = device.activeFormat
        let wanted = 1.0 / shutterDenominator
        let seconds = min(max(wanted, format.minExposureDuration.seconds), format.maxExposureDuration.seconds)
        let duration = CMTime(seconds: seconds, preferredTimescale: 1_000_000)

        let autoSeconds = device.exposureDuration.seconds
        let neededISO = Float(Double(device.iso) * autoSeconds / seconds)
        let iso = min(max(neededISO, format.minISO), format.maxISO)
        isoLimited = neededISO > format.maxISO * 1.01

        device.setExposureModeCustom(duration: duration, iso: iso, completionHandler: nil)
        isLocked = true
        log.log(String(format: "Locked: 1/%.0f s, ISO %.0f (auto was 1/%.0f s ISO %.0f)%@",
                       1 / seconds, iso, 1 / autoSeconds, device.iso, isoLimited ? " - ISO at max, image darker than auto" : ""))
    }

    /// Applies a new shutter speed by re-running the lock sequence.
    func setShutter(denominator: Double) {
        shutterDenominator = denominator
        relock()
    }
}

// MARK: - Frames (video queue)

extension CaptureController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // All timing comes from presentation timestamps, never assumed intervals.
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        fpsMeter.add(timestamp)

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              LumaScaler.scale(pixelBuffer, into: &frame) else { return }
        frame.timestamp = timestamp
        // Copy into our own ring buffer; the CVPixelBuffer goes back to the pool.
        ring.append(frame)

        let currentROI = roi
        processor.geometry = geometry
        let result = processor.process(frame, roi: currentROI)

        frameCounter += 1
        if frameCounter % 8 == 0 {
            lightLevel = frame.meanBrightness(in: currentROI.pixelRect(width: frame.width, height: frame.height), step: 4) / 255
        }

        if let shot = result.shot {
            log.log(String(format: "SHOT: %@, address r=%.1f px%@", shot.summaryText, shot.track.address.radius,
                           shot.measurement.map { $0.warnings.isEmpty ? "" : " (" + $0.warnings.joined(separator: ", ") + ")" } ?? ""))
            DispatchQueue.main.async {
                self.lastShot = shot
                self.onShot?(shot)
            }
        }
        for event in result.events {
            switch event {
            case .stateChanged(let state):
                log.log("State: \(state.label)")
            case .lost(let reason):
                log.log("Shot lost: \(reason)")
            case .shot:
                break
            }
        }

        let stateChanged = result.events.contains { if case .stateChanged = $0 { return true } else { return false } }
        if stateChanged || timestamp - lastOverlayPublish >= 1.0 / 15 {
            lastOverlayPublish = timestamp
            let overlay = processor.overlay()
            DispatchQueue.main.async { self.overlay = overlay }
        }

        if timestamp - lastPublish >= 0.25 {
            lastPublish = timestamp
            publishStats()
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        droppedFrames += 1
        if droppedFrames == 1 || droppedFrames % 240 == 0 {
            log.log("Dropped frames: \(droppedFrames)")
        }
    }

    private func publishStats() {
        var s = CaptureStats()
        s.fps = fpsMeter.fps
        s.droppedFrames = droppedFrames
        s.lightLevel = lightLevel
        s.iso = currentDevice?.iso ?? 0
        s.exposureSeconds = currentDevice?.exposureDuration.seconds ?? 0
        s.isoLimited = isoLimited
        s.isLocked = isLocked
        s.formatText = formatText
        s.isRunning = true
        DispatchQueue.main.async { self.stats = s }
    }
}
