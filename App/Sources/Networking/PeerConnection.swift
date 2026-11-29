import Foundation
import MultipeerConnectivity
import SwingCore

/// MultipeerConnectivity link between the camera phone and the display phone.
///
/// The camera advertises, the display browses and invites. Both sides restart
/// discovery when the link drops, so they reconnect on their own.
final class PeerConnection: NSObject, ObservableObject {
    enum Mode: String {
        case camera
        case display
    }

    /// Must match NSBonjourServices (_swingcam._tcp / _swingcam._udp) in Info.plist.
    static let serviceType = "swingcam"

    @Published private(set) var connectedPeers: [String] = []
    @Published private(set) var isRunning = false
    @Published private(set) var remoteProtocolMismatch = false

    /// Called on the main thread for every decoded message.
    var onMessage: ((WireMessage) -> Void)?

    let mode: Mode
    private let myPeerID: MCPeerID
    private let session: MCSession
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private let log = AppLog.shared

    init(mode: Mode) {
        self.mode = mode
        myPeerID = PeerConnection.persistentPeerID(for: mode)
        session = MCSession(peer: myPeerID, securityIdentity: nil, encryptionPreference: .required)
        super.init()
        session.delegate = self
    }

    var isConnected: Bool { !connectedPeers.isEmpty }

    // MARK: - Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        log.log("Peer[\(mode.rawValue)] start as '\(myPeerID.displayName)'")
        startDiscovery()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        log.log("Peer[\(mode.rawValue)] stop")
        stopDiscovery()
        session.disconnect()
        connectedPeers = []
    }

    /// Restart advertising/browsing, e.g. after a disconnect or when returning to foreground.
    func restartDiscovery() {
        guard isRunning else { return }
        log.log("Peer[\(mode.rawValue)] restart discovery")
        stopDiscovery()
        startDiscovery()
    }

    private func startDiscovery() {
        switch mode {
        case .camera:
            let adv = MCNearbyServiceAdvertiser(
                peer: myPeerID,
                discoveryInfo: ["v": String(WireCodec.protocolVersion)],
                serviceType: Self.serviceType
            )
            adv.delegate = self
            adv.startAdvertisingPeer()
            advertiser = adv
        case .display:
            let br = MCNearbyServiceBrowser(peer: myPeerID, serviceType: Self.serviceType)
            br.delegate = self
            br.startBrowsingForPeers()
            browser = br
        }
    }

    private func stopDiscovery() {
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil
        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil
    }

    // MARK: - Sending

    /// Sends to all connected peers. Returns false if nobody is connected or sending failed.
    @discardableResult
    func send(_ message: WireMessage) -> Bool {
        let peers = session.connectedPeers
        guard !peers.isEmpty else { return false }
        do {
            let data = try WireCodec.encode(message)
            try session.send(data, toPeers: peers, with: .reliable)
            if case .status = message {} else {
                log.log("Peer[\(mode.rawValue)] sent \(Self.describe(message)) (\(data.count) bytes)")
            }
            return true
        } catch {
            log.log("Peer[\(mode.rawValue)] send failed: \(error.localizedDescription)")
            return false
        }
    }

    static func describe(_ message: WireMessage) -> String {
        switch message {
        case .hello(let v, let app): return "hello(v\(v), app \(app))"
        case .shot(let shot, let jpeg): return "shot(\(shot.club?.shortName ?? "-"), jpeg \(jpeg?.count ?? 0) B)"
        case .status(let s): return "status(\(s.state.rawValue))"
        }
    }

    // MARK: - Helpers

    private func publishPeers() {
        let names = session.connectedPeers.map(\.displayName)
        DispatchQueue.main.async { self.connectedPeers = names }
    }

    /// Apple recommends reusing the same MCPeerID across launches.
    private static func persistentPeerID(for mode: Mode) -> MCPeerID {
        let name = mode == .camera ? "SwingCam Camera" : "SwingCam Display"
        let key = "peerID.\(mode.rawValue)"
        if let data = UserDefaults.standard.data(forKey: key),
           let stored = try? NSKeyedUnarchiver.unarchivedObject(ofClass: MCPeerID.self, from: data),
           stored.displayName == name {
            return stored
        }
        let peer = MCPeerID(displayName: name)
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: peer, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: key)
        }
        return peer
    }
}

// MARK: - MCSessionDelegate

extension PeerConnection: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let stateText: String
        switch state {
        case .notConnected: stateText = "not connected"
        case .connecting: stateText = "connecting"
        case .connected: stateText = "connected"
        @unknown default: stateText = "unknown"
        }
        log.log("Peer[\(mode.rawValue)] \(peerID.displayName): \(stateText)")
        publishPeers()

        switch state {
        case .connected:
            send(.hello(protocolVersion: WireCodec.protocolVersion, appVersion: AppInfo.shortVersion))
        case .notConnected:
            // Auto-reconnect: restart discovery shortly after a drop.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                guard let self, self.isRunning, self.session.connectedPeers.isEmpty else { return }
                self.restartDiscovery()
            }
        default:
            break
        }
    }

    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        do {
            let message = try WireCodec.decode(data)
            if case .hello(let version, let app) = message {
                log.log("Peer[\(mode.rawValue)] hello from \(peerID.displayName): protocol v\(version), app \(app)")
                let mismatch = version != WireCodec.protocolVersion
                if mismatch {
                    log.log("WARNING: protocol mismatch (mine v\(WireCodec.protocolVersion)). Install the same build on both phones.")
                }
                DispatchQueue.main.async { self.remoteProtocolMismatch = mismatch }
            } else if case .status = message {
                // Heartbeats are too frequent to log.
            } else {
                log.log("Peer[\(mode.rawValue)] received \(Self.describe(message)) (\(data.count) bytes)")
            }
            DispatchQueue.main.async { self.onMessage?(message) }
        } catch {
            log.log("Peer[\(mode.rawValue)] could not decode \(data.count) bytes: \(error)")
        }
    }

    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}

    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}

    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    func session(_ session: MCSession, didReceiveCertificate certificate: [Any]?, fromPeer peerID: MCPeerID, certificateHandler: @escaping (Bool) -> Void) {
        certificateHandler(true)
    }
}

// MARK: - Advertiser (camera)

extension PeerConnection: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        log.log("Peer[camera] invitation from \(peerID.displayName), accepting")
        invitationHandler(true, session)
    }

    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        log.log("Peer[camera] advertising failed: \(error.localizedDescription). Check Local Network permission in Settings.")
    }
}

// MARK: - Browser (display)

extension PeerConnection: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        log.log("Peer[display] found \(peerID.displayName) \(info ?? [:])")
        guard !session.connectedPeers.contains(peerID) else { return }
        browser.invitePeer(peerID, to: session, withContext: nil, timeout: 15)
    }

    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        log.log("Peer[display] lost \(peerID.displayName)")
    }

    func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        log.log("Peer[display] browsing failed: \(error.localizedDescription). Check Local Network permission in Settings.")
    }
}
