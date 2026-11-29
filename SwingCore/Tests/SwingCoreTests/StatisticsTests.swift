import XCTest
@testable import SwingCore

final class StatisticsTests: XCTestCase {
    func testMeanAndSampleStdDev() throws {
        let stat = try XCTUnwrap(Statistics.summarize([2, 4, 4, 4, 5, 5, 7, 9]))
        XCTAssertEqual(stat.mean, 5, accuracy: 1e-12)
        XCTAssertEqual(stat.stdDev, 2.1380899352993947, accuracy: 1e-12)
        XCTAssertEqual(stat.count, 8)
    }

    func testSingleValueHasZeroSpread() throws {
        let stat = try XCTUnwrap(Statistics.summarize([42]))
        XCTAssertEqual(stat.mean, 42)
        XCTAssertEqual(stat.stdDev, 0)
    }

    func testEmptyIsNil() {
        XCTAssertNil(Statistics.summarize([]))
    }

    func testByClubOrderAndCounts() throws {
        let shots = [
            Shot(club: .iron7, ballSpeed: 50, launchAngle: 16, carry: 130),
            Shot(club: .driver, ballSpeed: 70, launchAngle: 11, carry: 200),
            Shot(club: .iron7, ballSpeed: 54, launchAngle: 18, carry: 140),
            Shot(club: nil, ballSpeed: 40, launchAngle: 20),
        ]
        let summaries = SessionStats.byClub(shots)
        XCTAssertEqual(summaries.map(\.club), [.driver, .iron7, nil])
        XCTAssertEqual(summaries.map(\.shotCount), [1, 2, 1])

        let iron = summaries[1]
        XCTAssertEqual(try XCTUnwrap(iron.stats[.ballSpeed]).mean, 52, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(iron.stats[.carry]).mean, 135, accuracy: 1e-12)
        XCTAssertNil(summaries[2].stats[.carry], "no carry values for the untagged shot")
    }

    func testSpinDependentMetrics() {
        XCTAssertFalse(ShotMetric.ballSpeed.dependsOnSpin)
        XCTAssertFalse(ShotMetric.launchAngle.dependsOnSpin)
        XCTAssertTrue(ShotMetric.carry.dependsOnSpin)
    }
}

final class ShotCSVTests: XCTestCase {
    func testHeaderAndRows() {
        let shots = [
            Shot(timestamp: Date(timeIntervalSince1970: 0), club: .iron7, ballSpeed: 44.704, launchAngle: 16.26,
                 carry: 91.44, apexHeight: 30, spinRate: 7000, confidence: 0.9, trackedPoints: 14),
            Shot(timestamp: Date(timeIntervalSince1970: 60), ballSpeed: 50, launchAngle: 12),
        ]
        let csv = ShotCSV.make(shots, speedUnit: .mph, distanceUnit: .yards)
        let lines = csv.split(separator: "\n").map(String.init)

        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[0].hasPrefix("shot,time,club,ball_speed_mph,launch_angle_deg,carry_yd,apex_yd"))
        XCTAssertTrue(lines[1].hasPrefix("1,1970-01-01T00:00:00Z,7i,100.0,16.3,100.0,"), lines[1])
        XCTAssertTrue(lines[2].hasPrefix("2,1970-01-01T00:01:00Z,,"), lines[2])

        let columns = lines[0].split(separator: ",", omittingEmptySubsequences: false).count
        for line in lines {
            XCTAssertEqual(line.split(separator: ",", omittingEmptySubsequences: false).count, columns)
        }
    }
}
