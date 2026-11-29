import SwingCore
import UIKit

/// Draws a fake strobe image for test shots, so the image transfer path
/// can be tested before real capture exists.
enum FakeStrobeRenderer {
    static func jpeg(for shot: Shot, size: CGSize = CGSize(width: 640, height: 360)) -> Data? {
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let cg = ctx.cgContext
            UIColor(white: 0.07, alpha: 1).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            // Ground line.
            let groundY = size.height - 50
            UIColor(white: 0.3, alpha: 1).setStroke()
            cg.setLineWidth(2)
            cg.move(to: CGPoint(x: 0, y: groundY))
            cg.addLine(to: CGPoint(x: size.width, y: groundY))
            cg.strokePath()

            // Ball positions along the launch direction.
            let angle = shot.launchAngle * .pi / 180
            let step = 38.0
            let radius = 9.0
            for i in 0..<14 {
                let d = Double(i) * step
                let x = 50 + d * cos(angle)
                let y = groundY - radius - d * sin(angle)
                let alpha = i == 0 ? 1.0 : 0.85
                UIColor(white: 1, alpha: alpha).setFill()
                cg.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                UIColor.orange.setStroke()
                cg.setLineWidth(1.5)
                cg.strokeEllipse(in: CGRect(x: x - radius - 3, y: y - radius - 3, width: radius * 2 + 6, height: radius * 2 + 6))
            }

            let text = String(format: "TEST SHOT  %.1f km/h  %.1f°", Units.kmh(fromMps: shot.ballSpeed), shot.launchAngle)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 16, weight: .semibold),
                .foregroundColor: UIColor.orange,
            ]
            (text as NSString).draw(at: CGPoint(x: 16, y: 14), withAttributes: attrs)
        }
        return image.jpegData(compressionQuality: 0.7)
    }
}
