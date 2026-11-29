import AVFoundation
import SwiftUI
import SwingCore

/// UIView backed by an AVCaptureVideoPreviewLayer.
final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // layerClass guarantees the type.
        layer as! AVCaptureVideoPreviewLayer
    }

    /// Called when the view size changes (rotation), so the ROI overlay can redraw.
    var onLayout: (() -> Void)?
    private var lastBounds = CGRect.zero

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds != lastBounds {
            lastBounds = bounds
            onLayout?()
        }
    }
}

/// Owns the preview layer reference, keeps it upright when the phone rotates
/// and converts the ROI between sensor coordinates and screen coordinates.
final class PreviewBridge: ObservableObject {
    /// Bumped when the layer geometry changes so overlays redraw.
    @Published private(set) var layoutTick = 0

    private weak var layer: AVCaptureVideoPreviewLayer?
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?

    func attach(_ layer: AVCaptureVideoPreviewLayer) {
        self.layer = layer
    }

    func follow(device: AVCaptureDevice?) {
        guard let device, let layer else { return }
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
        self.coordinator = coordinator
        observation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] coordinator, _ in
            DispatchQueue.main.async {
                self?.apply(angle: coordinator.videoRotationAngleForHorizonLevelPreview)
            }
        }
    }

    private func apply(angle: CGFloat) {
        if let connection = layer?.connection, connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        layoutTick += 1
    }

    func layoutChanged() {
        layoutTick += 1
    }

    /// Sensor-normalized ROI to on-screen rect.
    func screenRect(for roi: NormalizedRect) -> CGRect? {
        guard let layer, layer.connection != nil else { return nil }
        return layer.layerRectConverted(fromMetadataOutputRect: roi.cgRect)
    }

    /// Processing-frame pixel position to on-screen point.
    func screenPoint(x: Double, y: Double, imageWidth: Int, imageHeight: Int) -> CGPoint? {
        guard let layer, layer.connection != nil else { return nil }
        return layer.layerPointConverted(fromCaptureDevicePoint: CGPoint(x: x / Double(imageWidth), y: y / Double(imageHeight)))
    }

    /// Processing-frame pixel rect to on-screen rect.
    func screenRect(x: Double, y: Double, width: Double, height: Double, imageWidth: Int, imageHeight: Int) -> CGRect? {
        screenRect(for: NormalizedRect(
            x: x / Double(imageWidth), y: y / Double(imageHeight),
            width: width / Double(imageWidth), height: height / Double(imageHeight)
        ))
    }

    /// On-screen rect to sensor-normalized ROI.
    func roi(from screenRect: CGRect) -> NormalizedRect? {
        guard let layer, layer.connection != nil else { return nil }
        return NormalizedRect(layer.metadataOutputRectConverted(fromLayerRect: screenRect))
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let bridge: PreviewBridge

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        bridge.attach(view.previewLayer)
        view.onLayout = { [weak bridge] in
            DispatchQueue.main.async { bridge?.layoutChanged() }
        }
        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

extension NormalizedRect {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    init(_ rect: CGRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }
}

/// Draggable, resizable ROI rectangle drawn over the preview.
struct ROIOverlay: View {
    @Binding var roi: NormalizedRect
    @ObservedObject var bridge: PreviewBridge
    let editing: Bool

    @State private var dragStart: CGRect?

    var body: some View {
        let _ = bridge.layoutTick
        ZStack {
            if let rect = bridge.screenRect(for: roi) {
                Rectangle()
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: editing ? 3 : 2, dash: editing ? [10, 6] : []))
                    .background(Color.white.opacity(editing ? 0.06 : 0))
                    .frame(width: rect.width, height: rect.height)
                    .contentShape(Rectangle())
                    .position(x: rect.midX, y: rect.midY)
                    .gesture(moveGesture(rect), including: editing ? .all : .none)

                Text("ROI")
                    .font(.caption2.bold())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 4)
                    .background(Theme.accent)
                    .position(x: rect.minX + 16, y: rect.minY + 8)

                if editing {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 30, height: 30)
                        .overlay(Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2.bold()).foregroundStyle(.black))
                        .position(x: rect.maxX, y: rect.maxY)
                        .gesture(resizeGesture(rect))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func moveGesture(_ rect: CGRect) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? rect
                dragStart = start
                update(start.offsetBy(dx: value.translation.width, dy: value.translation.height))
            }
            .onEnded { _ in dragStart = nil }
    }

    private func resizeGesture(_ rect: CGRect) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? rect
                dragStart = start
                update(CGRect(
                    x: start.minX,
                    y: start.minY,
                    width: max(40, start.width + value.translation.width),
                    height: max(40, start.height + value.translation.height)
                ))
            }
            .onEnded { _ in dragStart = nil }
    }

    private func update(_ screenRect: CGRect) {
        if let newROI = bridge.roi(from: screenRect.standardized) {
            roi = newROI.clamped()
        }
    }
}
