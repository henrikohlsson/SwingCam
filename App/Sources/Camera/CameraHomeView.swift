import SwiftUI
import SwingCore

/// Camera mode: 240 fps preview with ROI, live HUD, shot detection and
/// measurement; every measured shot is sent to the display phone.
struct CameraHomeView: View {
    let onSwitchRole: () -> Void

    /// Shots measured while the display was not connected; sent on reconnect.
    private struct PendingShot {
        let shot: Shot
        let jpeg: Data?
    }

    private static let maxPendingShots = 20

    @StateObject private var peer = PeerConnection(mode: .camera)
    @StateObject private var capture = CaptureController()
    @StateObject private var bridge = PreviewBridge()
    @StateObject private var gravity = GravitySensor()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("roiJSON") private var roiJSON = ""
    @AppStorage("shutterDenominator") private var shutterDenominator = 2000.0
    @AppStorage("scaleCorrection") private var scaleCorrection = 1.0
    @State private var pendingShots: [PendingShot] = []
    @State private var showCalibration = false
    @State private var roi = NormalizedRect.defaultROI
    @State private var editingROI = false
    @State private var testClub: Club = .iron7
    @State private var showLog = false
    @State private var showClubPicker = false
    @State private var showDebugMask = false
    @State private var showVideoTest = false
    @State private var enlargedShot: CapturedShot?

    private let heartbeat = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let shutterOptions: [Double] = [1000, 2000, 3000, 4000]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch capture.authorization {
            case .denied:
                messageView(
                    icon: "camera.fill",
                    text: "Camera access is off.\nSettings → SwingCam → Camera."
                )
            default:
                CameraPreview(session: capture.session, bridge: bridge)
                    .ignoresSafeArea()
                ROIOverlay(roi: $roi, bridge: bridge, editing: editingROI)
                    .ignoresSafeArea()
                if !editingROI {
                    DetectionOverlayView(overlay: capture.overlay, bridge: bridge)
                        .ignoresSafeArea()
                }
            }

            VStack(spacing: 8) {
                topBar
                if let error = capture.errorText {
                    banner(error, color: Theme.bad)
                } else if capture.stats.isTooDark {
                    banner("Too dark for a 1/\(Int(shutterDenominator)) s shutter. Add light or use a slower shutter.", color: Theme.warning)
                } else if peer.remoteProtocolMismatch {
                    banner("Display runs a different build. Install the same .ipa on both phones.", color: Theme.warning)
                }
                HStack(alignment: .top) {
                    if showDebugMask, let mask = capture.overlay.mask {
                        Image(decorative: mask, scale: 1)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 200)
                            .border(Theme.accent)
                            .overlay(alignment: .topLeading) {
                                Text("mask ≥ \(capture.overlay.threshold)")
                                    .font(.caption2.monospacedDigit())
                                    .padding(2)
                                    .background(.black.opacity(0.6))
                            }
                    }
                    Spacer()
                    if let shot = capture.lastShot {
                        Button { enlargedShot = shot } label: {
                            VStack(alignment: .trailing, spacing: 2) {
                                if let image = shot.strobe {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 180)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                Text(shot.summaryText)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .padding(4)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
                Spacer()
                if editingROI {
                    banner("Drag the box over the ball and its first ~30 cm of flight. Drag the corner to resize.", color: Theme.accent)
                }
                bottomBar
            }
            .padding(10)
        }
        .statusBarHidden()
        .sheet(isPresented: $showLog) { LogView() }
        .sheet(isPresented: $showClubPicker) { ClubPickerSheet(selection: $testClub) }
        .sheet(isPresented: $showVideoTest) { VideoTestView(cameraROI: roi) }
        .sheet(item: $enlargedShot) { shot in StrobeDetailView(shot: shot) }
        .sheet(isPresented: $showCalibration) {
            CalibrationView(capture: capture, gravity: gravity, scaleCorrection: $scaleCorrection)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            roi = Self.decodeROI(roiJSON) ?? .defaultROI
            capture.roi = roi
            capture.shutterDenominator = shutterDenominator
            capture.onShot = { shot in send(shot) }
            updateGeometry()
            gravity.start()
            capture.start()
            peer.start()
        }
        .onDisappear {
            capture.stop()
            gravity.stop()
            peer.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                capture.start()
                peer.restartDiscovery()
            case .background:
                capture.stop()
            default:
                break
            }
        }
        .onChange(of: roi) { _, newValue in
            capture.roi = newValue
            roiJSON = Self.encodeROI(newValue)
        }
        .onChange(of: editingROI) { _, editing in
            if !editing { capture.resetDetection() }
        }
        .onChange(of: showDebugMask) { _, enabled in
            capture.setDebugMask(enabled)
        }
        .onReceive(capture.$device) { device in
            bridge.follow(device: device)
        }
        .onReceive(gravity.$up) { _ in updateGeometry() }
        .onReceive(capture.$fieldOfView) { _ in updateGeometry() }
        .onChange(of: scaleCorrection) { _, _ in updateGeometry() }
        .onChange(of: peer.connectedPeers) { _, peers in
            if !peers.isEmpty { flushPendingShots() }
        }
        .onReceive(heartbeat) { _ in
            guard peer.isConnected else { return }
            let stats = capture.stats
            peer.send(.status(DeviceStatus.snapshot(state: capture.overlay.state, fps: stats.fps, lightLevel: stats.lightLevel)))
        }
    }

    // MARK: - HUD

    private var topBar: some View {
        HStack(spacing: 10) {
            ConnectionBadge(peers: peer.connectedPeers, isSearching: peer.isRunning)
            Spacer(minLength: 0)
            hudPill {
                Text(String(format: "%.0f fps", capture.stats.fps))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(fpsColor)
                if capture.stats.droppedFrames > 0 {
                    Text("drop \(capture.stats.droppedFrames)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.label)
                }
            }
            hudPill {
                Image(systemName: "sun.max.fill")
                    .foregroundStyle(capture.stats.isTooDark ? Theme.warning : .white)
                Text("\(Int(capture.stats.lightLevel * 100))%")
                    .font(.caption.monospacedDigit())
            }
            hudPill {
                Text(String(format: "%.1f ms", capture.overlay.processingMs))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(capture.overlay.processingMs > 3.5 ? Theme.bad : .white)
            }
            hudPill {
                Text(exposureText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(capture.stats.isLocked ? .white : Theme.warning)
            }
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if capture.stats.isRunning {
                StateBadge(state: capture.overlay.state)
            } else {
                hudPill {
                    Text("STARTING")
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Theme.warning)
                }
            }
            Spacer(minLength: 0)

            Button {
                editingROI.toggle()
            } label: {
                Label(editingROI ? "Done" : "ROI", systemImage: "viewfinder")
            }
            .buttonStyle(.borderedProminent)
            .tint(editingROI ? Theme.accent : Color(white: 0.2))

            Button {
                capture.relock()
            } label: {
                Label("Lock", systemImage: "lock.rotation")
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(white: 0.2))

            Menu {
                Picker("Shutter", selection: Binding(
                    get: { shutterDenominator },
                    set: { value in
                        shutterDenominator = value
                        capture.setShutter(denominator: value)
                    }
                )) {
                    ForEach(shutterOptions, id: \.self) { Text("1/\(Int($0)) s").tag($0) }
                }
                Section("Detection") {
                    Button { showCalibration = true } label: { Label("Calibration…", systemImage: "ruler") }
                    Button { showVideoTest = true } label: { Label("Video test…", systemImage: "film") }
                    Toggle(isOn: $showDebugMask) { Label("Debug mask", systemImage: "square.dashed") }
                    Button { capture.resetDetection() } label: { Label("Reset detection", systemImage: "arrow.counterclockwise") }
                }
                Section("Test") {
                    Button { showClubPicker = true } label: {
                        Label("Test club: \(testClub.shortName)", systemImage: "figure.golf")
                    }
                    Button { sendTestShot() } label: { Label("Send test shot", systemImage: "paperplane") }
                        .disabled(!peer.isConnected)
                }
                Button { showLog = true } label: { Label("Show log", systemImage: "doc.text.magnifyingglass") }
                Button(action: onSwitchRole) { Label("Switch role", systemImage: "arrow.left.arrow.right") }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
                    .padding(8)
                    .background(Color(white: 0.2), in: Circle())
            }
            .accessibilityLabel("Menu")
        }
        .foregroundStyle(.white)
    }

    private func hudPill<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 6, content: content)
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.black.opacity(0.6), in: Capsule())
    }

    private func banner(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(color, in: RoundedRectangle(cornerRadius: 10))
    }

    private func messageView(icon: String, text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 44))
            Text(text).multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.label)
    }

    private var fpsColor: Color {
        let fps = capture.stats.fps
        if fps >= 230 { return Theme.good }
        if fps >= 180 { return Theme.warning }
        return Theme.bad
    }

    private var exposureText: String {
        let s = capture.stats
        guard s.exposureSeconds > 0 else { return "AE" }
        let lock = s.isLocked ? (s.isoLimited ? " MAX" : "") : " AUTO"
        return String(format: "1/%.0f ISO %.0f", 1 / s.exposureSeconds, s.iso) + lock
    }

    // MARK: - Actions

    private func updateGeometry() {
        let up = gravity.up ?? (x: 0, y: -1)
        capture.geometry = CameraGeometry(
            upX: up.x,
            upY: up.y,
            scaleCorrection: scaleCorrection,
            horizontalFOV: capture.fieldOfView
        )
    }

    /// Sends a measured shot to the display, or keeps it until the display connects.
    private func send(_ captured: CapturedShot) {
        guard let shot = captured.shot else {
            AppLog.shared.log("Shot not sent: no speed / launch measurement")
            return
        }
        if peer.isConnected, peer.send(.shot(shot, strobeJPEG: captured.strobeJPEG)) { return }
        pendingShots.append(PendingShot(shot: shot, jpeg: captured.strobeJPEG))
        if pendingShots.count > Self.maxPendingShots {
            pendingShots.removeFirst(pendingShots.count - Self.maxPendingShots)
        }
        AppLog.shared.log("Display not connected: \(pendingShots.count) shot(s) waiting")
    }

    private func flushPendingShots() {
        guard !pendingShots.isEmpty else { return }
        AppLog.shared.log("Sending \(pendingShots.count) waiting shot(s)")
        var remaining: [PendingShot] = []
        for item in pendingShots where !peer.send(.shot(item.shot, strobeJPEG: item.jpeg)) {
            remaining.append(item)
        }
        pendingShots = remaining
    }

    private func sendTestShot() {
        let shot = FakeShotGenerator.makeShot(club: testClub)
        peer.send(.shot(shot, strobeJPEG: FakeStrobeRenderer.jpeg(for: shot)))
    }

    static func encodeROI(_ roi: NormalizedRect) -> String {
        guard let data = try? JSONEncoder().encode(roi) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func decodeROI(_ json: String) -> NormalizedRect? {
        guard !json.isEmpty else { return nil }
        return try? JSONDecoder().decode(NormalizedRect.self, from: Data(json.utf8))
    }
}
