import Foundation
import SwiftData
import SwingCore

/// State of display mode: the peer link, the camera heartbeat and the
/// current session in SwiftData.
final class DisplayModel: ObservableObject {
    static let currentSessionKey = "currentSessionID"
    static let selectedClubKey = "selectedClub"

    let peer = PeerConnection(mode: .display)

    @Published private(set) var status: CameraStatus?
    @Published private(set) var lastStatusAt: Date?
    @Published private(set) var currentSession: SessionRecord?
    /// Highlighted with the accent color in the table.
    @Published private(set) var latestShotID: UUID?

    private var context: ModelContext?
    private let log = AppLog.shared

    /// Club chosen in the toolbar; tags incoming camera shots.
    var selectedClub: Club {
        Club(rawValue: UserDefaults.standard.string(forKey: Self.selectedClubKey) ?? "") ?? .iron7
    }

    // MARK: - Lifecycle

    func attach(_ context: ModelContext) {
        guard self.context == nil else { return }
        self.context = context
        currentSession = loadCurrentSession() ?? makeSession()
        latestShotID = currentSession?.sortedShots.last?.id
        peer.onMessage = { [weak self] message in self?.handle(message) }
        peer.start()
    }

    func handle(_ message: WireMessage) {
        switch message {
        case .shot(let shot, let jpeg):
            addShot(shot, strobe: jpeg)
        case .status(let status):
            self.status = status
            lastStatusAt = Date()
        case .hello:
            break
        }
    }

    // MARK: - Shots

    func addShot(_ shot: Shot, strobe: Data?) {
        guard let context else { return }
        if currentSession == nil { currentSession = makeSession() }

        var tagged = shot
        // Test shots keep the club they were generated for; real shots get the selected club.
        if !(shot.isSimulated && shot.club != nil) {
            tagged.club = selectedClub
        }
        // Camera shots carry only ball speed and launch; spin (estimated from the club)
        // and carry / apex / descent / flight time come from the flight model here.
        if tagged.carry == nil {
            tagged = FlightModel.complete(tagged)
        }
        let record = ShotRecord(shot: tagged, strobeJPEG: strobe)
        context.insert(record)
        record.session = currentSession
        save()
        latestShotID = record.id
        log.log("Shot saved: \(tagged.club?.shortName ?? "-") \(String(format: "%.1f", tagged.ballSpeed)) m/s")
    }

    /// Lets the display UI be tested without the camera phone.
    func addFakeShot() {
        let shot = FakeShotGenerator.makeShot(club: selectedClub)
        addShot(shot, strobe: FakeStrobeRenderer.jpeg(for: shot))
    }

    func toggleExcluded(_ record: ShotRecord) {
        record.isExcluded.toggle()
        save()
    }

    func delete(_ record: ShotRecord) {
        context?.delete(record)
        save()
    }

    // MARK: - Sessions

    func startNewSession() {
        currentSession = makeSession()
        latestShotID = nil
    }

    func select(_ session: SessionRecord) {
        currentSession = session
        latestShotID = session.sortedShots.last?.id
        UserDefaults.standard.set(session.id.uuidString, forKey: Self.currentSessionKey)
        log.log("Session selected: \(session.title)")
    }

    func delete(_ session: SessionRecord) {
        let wasCurrent = session.id == currentSession?.id
        context?.delete(session)
        save()
        if wasCurrent { startNewSession() }
    }

    private func makeSession() -> SessionRecord {
        let session = SessionRecord()
        context?.insert(session)
        UserDefaults.standard.set(session.id.uuidString, forKey: Self.currentSessionKey)
        save()
        log.log("New session: \(session.title)")
        return session
    }

    private func loadCurrentSession() -> SessionRecord? {
        guard let context,
              let raw = UserDefaults.standard.string(forKey: Self.currentSessionKey),
              let id = UUID(uuidString: raw) else { return nil }
        let descriptor = FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    private func save() {
        do {
            try context?.save()
        } catch {
            log.log("SwiftData save failed: \(error)")
        }
    }
}
