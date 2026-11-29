import SwiftUI
import SwingCore

/// Display mode. Milestone 2: receive shots and heartbeats, show the last shot.
/// The full TrackMan-style UI (table, stats, charts, persistence) is milestone 3.
struct DisplayHomeView: View {
    let onSwitchRole: () -> Void

    @StateObject private var peer = PeerConnection(mode: .display)
    @Environment(\.scenePhase) private var scenePhase
    @State private var lastShot: Shot?
    @State private var strobe: UIImage?
    @State private var shotCount = 0
    @State private var status: CameraStatus?
    @State private var lastStatusAt: Date?
    @State private var now = Date()
    @State private var showLog = false
    @AppStorage("speedUnit") private var speedUnit: SpeedUnit = .mph
    @AppStorage("distanceUnit") private var distanceUnit: DistanceUnit = .meters

    private let clock = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        ConnectionBadge(peers: peer.connectedPeers, isSearching: peer.isRunning)
                        statusBar

                        if let shot = lastShot {
                            HStack {
                                Text("SHOT \(shotCount)")
                                    .font(.headline)
                                    .foregroundStyle(Theme.accent)
                                Spacer()
                                Text(shot.club?.displayName ?? "No club")
                                    .font(.headline)
                                    .foregroundStyle(.white)
                                if shot.isSimulated {
                                    Text("TEST")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Theme.accent, in: Capsule())
                                        .foregroundStyle(.black)
                                }
                            }
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(tiles(for: shot)) { tile in
                                    ShotTileView(tile: tile)
                                }
                            }
                            if let strobe {
                                Image(uiImage: strobe)
                                    .resizable()
                                    .scaledToFit()
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.system(size: 48))
                                    .foregroundStyle(Theme.label)
                                Text(peer.isConnected ? "Waiting for the first shot…" : "Waiting for the camera phone…")
                                    .foregroundStyle(Theme.label)
                            }
                            .padding(.top, 80)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Display")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Switch role", action: onSwitchRole)
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("Speed", selection: $speedUnit) {
                            ForEach(SpeedUnit.allCases) { Text($0.label).tag($0) }
                        }
                        Picker("Distance", selection: $distanceUnit) {
                            ForEach(DistanceUnit.allCases) { Text($0.label).tag($0) }
                        }
                    } label: {
                        Image(systemName: "ruler")
                    }
                    .accessibilityLabel("Units")
                    Button { showLog = true } label: { Image(systemName: "doc.text.magnifyingglass") }
                        .accessibilityLabel("Log")
                }
            }
            .sheet(isPresented: $showLog) { LogView() }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            peer.onMessage = { message in handle(message) }
            peer.start()
        }
        .onDisappear {
            peer.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { peer.restartDiscovery() }
        }
        .onReceive(clock) { now = $0 }
    }

    // MARK: - Status bar

    @ViewBuilder
    private var statusBar: some View {
        if let status, let lastStatusAt {
            let stale = now.timeIntervalSince(lastStatusAt) > 3
            HStack(spacing: 12) {
                Label(stale ? "NO SIGNAL" : status.state.label, systemImage: "camera")
                    .foregroundStyle(stale ? Theme.bad : .white)
                Text(String(format: "%.0f fps", status.fps))
                if let battery = status.batteryLevel {
                    Label("\(Int(battery * 100))%", systemImage: status.isCharging ? "battery.100.bolt" : "battery.50")
                }
                Label(status.thermal.rawValue, systemImage: "thermometer.medium")
                    .foregroundStyle(status.thermal == .serious || status.thermal == .critical ? Theme.bad : .white)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Theme.tile, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Messages

    private func handle(_ message: WireMessage) {
        switch message {
        case .shot(let shot, let jpeg):
            lastShot = shot
            shotCount += 1
            strobe = jpeg.flatMap { UIImage(data: $0) }
        case .status(let s):
            status = s
            lastStatusAt = Date()
        case .hello:
            break
        }
    }

    // MARK: - Tiles

    private func tiles(for s: Shot) -> [ShotTile] {
        let est = s.spinIsEstimated
        return [
            ShotTile(title: "BALL SPEED", value: fmt(speedUnit.convert(mps: s.ballSpeed), 1), unit: speedUnit.label, estimated: false),
            ShotTile(title: "LAUNCH ANGLE", value: fmt(s.launchAngle, 1), unit: "deg", estimated: false),
            ShotTile(title: "CARRY", value: fmt(s.carry.map { distanceUnit.convert(meters: $0) }, 1), unit: distanceUnit.label, estimated: est),
            ShotTile(title: "APEX HEIGHT", value: fmt(s.apexHeight.map { distanceUnit.convert(meters: $0) }, 1), unit: distanceUnit.label, estimated: est),
            ShotTile(title: "DESCENT ANGLE", value: fmt(s.descentAngle, 1), unit: "deg", estimated: est),
            ShotTile(title: "FLIGHT TIME", value: fmt(s.flightTime, 1), unit: "s", estimated: est),
            ShotTile(title: "SPIN RATE", value: fmt(s.spinRate, 0), unit: "rpm", estimated: est),
        ]
    }

    private func fmt(_ value: Double?, _ decimals: Int) -> String {
        guard let value else { return "–" }
        return String(format: "%.\(decimals)f", value)
    }
}

struct ShotTile: Identifiable {
    var id: String { title }
    let title: String
    let value: String
    let unit: String
    let estimated: Bool
}

struct ShotTileView: View {
    let tile: ShotTile

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tile.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.label)
                Spacer()
                if tile.estimated {
                    Text("est.")
                        .font(.caption2.bold())
                        .foregroundStyle(Theme.warning)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(tile.value)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text(tile.unit)
                    .font(.footnote)
                    .foregroundStyle(Theme.label)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 12))
    }
}
