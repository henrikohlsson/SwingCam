import SwiftData
import XCTest
import SwingCore
@testable import SwingCam

final class PersistenceTests: XCTestCase {
    private func makeContext() throws -> ModelContext {
        let container = try ModelContainer(
            for: SessionRecord.self, ShotRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        return ModelContext(container)
    }

    func testShotRecordRoundTrip() throws {
        let context = try makeContext()
        let session = SessionRecord()
        context.insert(session)

        let shot = FakeShotGenerator.makeShot(club: .driver)
        let record = ShotRecord(shot: shot, strobeJPEG: Data([1, 2, 3]))
        context.insert(record)
        record.session = session
        try context.save()

        XCTAssertEqual(session.shots.count, 1)
        XCTAssertEqual(record.shot, shot)
        XCTAssertEqual(record.strobeJPEG, Data([1, 2, 3]))
    }

    func testExcludedShotsLeftOutOfStats() throws {
        let context = try makeContext()
        let session = SessionRecord()
        context.insert(session)

        for (i, speed) in [50.0, 52.0, 90.0].enumerated() {
            let shot = Shot(timestamp: Date(timeIntervalSince1970: Double(i)), club: .iron7, ballSpeed: speed, launchAngle: 16)
            let record = ShotRecord(shot: shot, strobeJPEG: nil)
            context.insert(record)
            record.session = session
            if speed == 90 { record.isExcluded = true }
        }
        try context.save()

        XCTAssertEqual(session.sortedShots.count, 3)
        XCTAssertEqual(session.includedShots.count, 2)
        let summary = try XCTUnwrap(SessionStats.byClub(session.includedShots).first)
        XCTAssertEqual(try XCTUnwrap(summary.stats[.ballSpeed]).mean, 51, accuracy: 1e-9)
    }

    func testDeletingSessionDeletesShots() throws {
        let context = try makeContext()
        let session = SessionRecord()
        context.insert(session)
        let record = ShotRecord(shot: Shot(ballSpeed: 60, launchAngle: 12), strobeJPEG: nil)
        context.insert(record)
        record.session = session
        try context.save()

        context.delete(session)
        try context.save()
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ShotRecord>()), 0)
    }

    func testCSVExportUsesIncludedShots() throws {
        let context = try makeContext()
        let session = SessionRecord()
        context.insert(session)
        for i in 0..<3 {
            let record = ShotRecord(shot: Shot(timestamp: Date(timeIntervalSince1970: Double(i)), ballSpeed: 60, launchAngle: 12), strobeJPEG: nil)
            context.insert(record)
            record.session = session
            record.isExcluded = i == 0
        }
        try context.save()

        let export = CSVExport(session: session, speedUnit: .mph, distanceUnit: .meters)
        XCTAssertEqual(export.csv.split(separator: "\n").count, 3, "header + 2 included shots")
        XCTAssertTrue(export.fileName.hasPrefix("SwingCam-"))
        XCTAssertTrue(export.fileName.hasSuffix(".csv"))
    }
}
