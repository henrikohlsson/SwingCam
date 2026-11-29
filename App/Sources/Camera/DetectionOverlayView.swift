import SwiftUI
import SwingCore

/// Draws detection results over the camera preview: candidates (white),
/// address ball (green) and the flight track (orange).
struct DetectionOverlayView: View {
    let overlay: DetectionOverlay
    @ObservedObject var bridge: PreviewBridge

    var body: some View {
        let _ = bridge.layoutTick
        Canvas { context, _ in
            let w = overlay.imageWidth, h = overlay.imageHeight

            for c in overlay.candidates {
                guard let rect = bridge.screenRect(
                    x: Double(c.minX), y: Double(c.minY),
                    width: Double(c.boxWidth), height: Double(c.boxHeight),
                    imageWidth: w, imageHeight: h
                ) else { continue }
                context.stroke(Path(rect.insetBy(dx: -2, dy: -2)), with: .color(.white.opacity(0.7)), lineWidth: 1)
            }

            if let a = overlay.address,
               let rect = bridge.screenRect(
                   x: a.x - a.radius, y: a.y - a.radius,
                   width: 2 * a.radius, height: 2 * a.radius,
                   imageWidth: w, imageHeight: h
               ) {
                let color: Color = overlay.state == .armed ? Theme.good : Theme.warning
                context.stroke(Path(ellipseIn: rect.insetBy(dx: -4, dy: -4)), with: .color(color), lineWidth: 3)
            }

            var path = Path()
            for (i, p) in overlay.track.enumerated() {
                guard let s = bridge.screenPoint(x: p.x, y: p.y, imageWidth: w, imageHeight: h) else { continue }
                if i == 0 { path.move(to: s) } else { path.addLine(to: s) }
                context.fill(Path(ellipseIn: CGRect(x: s.x - 5, y: s.y - 5, width: 10, height: 10)), with: .color(Theme.accent))
            }
            context.stroke(path, with: .color(Theme.accent), lineWidth: 2)
        }
        .allowsHitTesting(false)
    }
}

/// Big state label used in camera mode.
struct StateBadge: View {
    let state: CaptureState

    var body: some View {
        Text(state.label)
            .font(.title2.weight(.heavy))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.black.opacity(0.65), in: Capsule())
            .animation(.easeOut(duration: 0.15), value: state)
    }

    private var color: Color {
        switch state {
        case .idle: return Theme.label
        case .ballDetected: return Theme.warning
        case .armed: return Theme.good
        case .shot, .tracking: return Theme.accent
        case .result: return .white
        }
    }
}
