import SwiftUI
import SwingCore

/// Camera mode. Milestone 2: connection + fake test shots + heartbeat.
/// Real 240 fps capture arrives in milestone 4.
struct CameraHomeView: View {
    let onSwitchRole: () -> Void

    @StateObject private var peer = PeerConnection(mode: .camera)
    @Environment(\.scenePhase) private var scenePhase
    @State private var testClub: Club = .iron7
    @State private var sentCount = 0
    @State private var lastSendFailed = false
    @State private var showLog = false

    private let heartbeat = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 20) {
                    ConnectionBadge(peers: peer.connectedPeers, isSearching: peer.isRunning)

                    VStack(spacing: 6) {
                        Text("TEST MODE")
                            .font(.system(size: 44, weight: .heavy))
                            .foregroundStyle(Theme.accent)
                        Text("Camera capture comes in milestone 4")
                            .font(.footnote)
                            .foregroundStyle(Theme.label)
                    }
                    .padding(.vertical, 24)

                    if peer.remoteProtocolMismatch {
                        Text("Display runs a different build. Install the same .ipa on both phones.")
                            .font(.footnote)
                            .foregroundStyle(Theme.warning)
                            .multilineTextAlignment(.center)
                    }

                    VStack(spacing: 12) {
                        Picker("Club", selection: $testClub) {
                            ForEach(Club.allCases) { club in
                                Text(club.displayName).tag(club)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(.white)

                        Button {
                            sendTestShot()
                        } label: {
                            Label("Send test shot", systemImage: "paperplane.fill")
                                .font(.title3.bold())
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .disabled(!peer.isConnected)
                        .accessibilityIdentifier("camera.sendTestShot")

                        Text(statusText)
                            .font(.footnote)
                            .foregroundStyle(lastSendFailed ? Theme.bad : Theme.label)
                    }
                    .padding(20)
                    .background(Theme.tile, in: RoundedRectangle(cornerRadius: 16))

                    Spacer()
                }
                .padding(20)
            }
            .navigationTitle("Camera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Switch role", action: onSwitchRole)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showLog = true } label: { Image(systemName: "doc.text.magnifyingglass") }
                        .accessibilityLabel("Log")
                }
            }
            .sheet(isPresented: $showLog) { LogView() }
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            peer.start()
        }
        .onDisappear {
            peer.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { peer.restartDiscovery() }
        }
        .onReceive(heartbeat) { _ in
            guard peer.isConnected else { return }
            peer.send(.status(DeviceStatus.snapshot(state: .idle, fps: 0, lightLevel: 0)))
        }
    }

    private var statusText: String {
        if !peer.isConnected { return "Open SwingCam in Display mode on the other phone." }
        if lastSendFailed { return "Last send failed, see log." }
        return sentCount == 0 ? "Ready to send." : "Sent \(sentCount) test shot(s)."
    }

    private func sendTestShot() {
        let shot = FakeShotGenerator.makeShot(club: testClub)
        let jpeg = FakeStrobeRenderer.jpeg(for: shot)
        let ok = peer.send(.shot(shot, strobeJPEG: jpeg))
        lastSendFailed = !ok
        if ok { sentCount += 1 }
    }
}
