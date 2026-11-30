import SwiftUI
import SwingCore

/// Shows what the speed / launch calculation is based on: the ball size at
/// address (meters per pixel), the camera roll from the accelerometer and an
/// optional manual scale correction.
struct CalibrationView: View {
    @ObservedObject var capture: CaptureController
    @ObservedObject var gravity: GravitySensor
    @Binding var scaleCorrection: Double
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let ball = capture.overlay.address {
                        row("Ball radius", String(format: "%.1f px", ball.radius))
                        row("Scale", String(format: "%.2f mm / px", mmPerPixel(ball.radius)))
                        if let fov = capture.fieldOfView,
                           let d = LaunchCalculator.cameraDistance(ballRadius: ball.radius, imageWidth: capture.overlay.imageWidth, horizontalFOV: fov) {
                            row("Camera to ball", String(format: "≈ %.2f m", d))
                        }
                        if ball.radius < 5 {
                            note("The ball is small in the image. Move the camera closer (about 1–1.5 m) for better accuracy.", Theme.warning)
                        }
                    } else {
                        note("No ball found. Place a ball inside the ROI and wait for BALL or ARMED.", Theme.label)
                    }
                } header: {
                    Text("Ball size")
                } footer: {
                    Text("A golf ball is 42.67 mm across, so its size in the image sets the scale. Speed is measured in the plane of the ball.")
                }

                Section {
                    if let roll = gravity.rollDegrees {
                        row("Camera roll", String(format: "%+.1f°", roll))
                        if abs(roll) > 3 {
                            note("Roll is corrected automatically, but a level camera keeps the ball longer in view.", Theme.label)
                        }
                    } else if gravity.isAvailable {
                        note("Hold the phone upright on the tripod (not flat).", Theme.warning)
                    } else {
                        note("No motion sensor: launch angles assume a level camera.", Theme.warning)
                    }
                } header: {
                    Text("Level")
                } footer: {
                    Text("Launch angle is measured from true horizontal using the accelerometer.")
                }

                Section {
                    HStack {
                        Text("Correction")
                        Spacer()
                        Text(String(format: "%.0f %%", scaleCorrection * 100)).monospacedDigit()
                    }
                    Slider(value: $scaleCorrection, in: 0.85...1.15, step: 0.01)
                    Button("Reset to 100 %") { scaleCorrection = 1 }
                        .disabled(scaleCorrection == 1)
                } header: {
                    Text("Speed scale")
                } footer: {
                    Text("Leave at 100 % unless speeds are consistently off against a reference (another launch monitor or a radar). Above 100 % makes all speeds higher by the same factor.")
                }

                Section("Setup") {
                    Label("Camera side-on, lens pointing at the ball, at right angles to the target line.", systemImage: "camera.viewfinder")
                    Label("Ball near the middle of the image height, flight to the left or right.", systemImage: "arrow.left.and.right")
                    Label("About 1–1.5 m from the ball, so the ball is 6–12 px in radius here.", systemImage: "ruler")
                    Label("Balls off the camera plane (toward or away from the lens) read slightly wrong.", systemImage: "exclamationmark.triangle")
                }
                .font(.footnote)
            }
            .navigationTitle("Calibration")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func mmPerPixel(_ radius: Double) -> Double {
        LaunchCalculator.ballDiameter * 1000 / 2 / radius * scaleCorrection
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.label)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func note(_ text: String, _ color: Color) -> some View {
        Text(text).font(.footnote).foregroundStyle(color)
    }
}
