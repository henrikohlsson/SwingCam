import Foundation
import SwiftData
import SwingCore

/// One practice session on the display phone.
@Model
final class SessionRecord {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    @Relationship(deleteRule: .cascade, inverse: \ShotRecord.session)
    var shots: [ShotRecord] = []

    init(id: UUID = UUID(), startedAt: Date = Date()) {
        self.id = id
        self.startedAt = startedAt
    }

    /// Oldest first, so the row number matches the shot number.
    var sortedShots: [ShotRecord] {
        shots.sorted { $0.timestamp < $1.timestamp }
    }

    /// Shots that count for averages and charts.
    var includedShots: [Shot] {
        sortedShots.filter { !$0.isExcluded }.map(\.shot)
    }

    var title: String {
        startedAt.formatted(date: .abbreviated, time: .shortened)
    }
}

/// Persistent copy of a `Shot` plus its strobe image.
@Model
final class ShotRecord {
    @Attribute(.unique) var id: UUID
    var timestamp: Date
    var clubRaw: String?
    var ballSpeed: Double
    var launchAngle: Double
    var carry: Double?
    var apexHeight: Double?
    var descentAngle: Double?
    var flightTime: Double?
    var spinRate: Double?
    var spinIsEstimated: Bool
    var clubSpeed: Double?
    var smashFactor: Double?
    var confidence: Double
    var trackedPoints: Int
    var isSimulated: Bool
    /// Swiped away as a bad shot: kept in the list but left out of stats.
    var isExcluded: Bool = false
    @Attribute(.externalStorage) var strobeJPEG: Data?
    var session: SessionRecord?

    init(shot: Shot, strobeJPEG: Data?) {
        id = shot.id
        timestamp = shot.timestamp
        clubRaw = shot.club?.rawValue
        ballSpeed = shot.ballSpeed
        launchAngle = shot.launchAngle
        carry = shot.carry
        apexHeight = shot.apexHeight
        descentAngle = shot.descentAngle
        flightTime = shot.flightTime
        spinRate = shot.spinRate
        spinIsEstimated = shot.spinIsEstimated
        clubSpeed = shot.clubSpeed
        smashFactor = shot.smashFactor
        confidence = shot.confidence
        trackedPoints = shot.trackedPoints
        isSimulated = shot.isSimulated
        self.strobeJPEG = strobeJPEG
    }

    var club: Club? {
        clubRaw.flatMap(Club.init(rawValue:))
    }

    var shot: Shot {
        Shot(
            id: id,
            timestamp: timestamp,
            club: club,
            ballSpeed: ballSpeed,
            launchAngle: launchAngle,
            carry: carry,
            apexHeight: apexHeight,
            descentAngle: descentAngle,
            flightTime: flightTime,
            spinRate: spinRate,
            spinIsEstimated: spinIsEstimated,
            clubSpeed: clubSpeed,
            smashFactor: smashFactor,
            confidence: confidence,
            trackedPoints: trackedPoints,
            isSimulated: isSimulated
        )
    }
}
