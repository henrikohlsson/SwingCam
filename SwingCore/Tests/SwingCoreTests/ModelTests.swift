import XCTest
@testable import SwingCore

final class ClubTests: XCTestCase {
    func testAllClubsPresent() {
        XCTAssertEqual(Club.allCases.count, 15)
        XCTAssertEqual(Club.allCases.first, .driver)
        XCTAssertEqual(Club.allCases.last, .lobWedge)
    }

    func testSpinTableMatchesSpec() {
        XCTAssertEqual(Club.driver.profile.spinRPM, 2700)
        XCTAssertEqual(Club.iron7.profile.spinRPM, 7000)
        XCTAssertEqual(Club.pitchingWedge.profile.spinRPM, 9000)
    }

    func testShortNamesAreUnique() {
        let names = Club.allCases.map(\.shortName)
        XCTAssertEqual(Set(names).count, names.count)
    }
}

final class UnitsTests: XCTestCase {
    func testSpeedConversions() {
        XCTAssertEqual(Units.kmh(fromMps: 10), 36, accuracy: 1e-9)
        XCTAssertEqual(Units.mph(fromMps: 44.704), 100, accuracy: 1e-6)
    }

    func testDistanceConversions() {
        XCTAssertEqual(Units.yards(fromMeters: 91.44), 100, accuracy: 1e-9)
        XCTAssertEqual(Units.feet(fromMeters: 0.3048), 1, accuracy: 1e-9)
    }

    func testSpeedAndDistanceUnits() {
        XCTAssertEqual(SpeedUnit.mph.convert(mps: 44.704), 100, accuracy: 1e-6)
        XCTAssertEqual(SpeedUnit.kmh.convert(mps: 10), 36, accuracy: 1e-9)
        XCTAssertEqual(DistanceUnit.yards.convert(meters: 91.44), 100, accuracy: 1e-9)
        XCTAssertEqual(DistanceUnit.meters.convert(meters: 150), 150, accuracy: 1e-9)
        XCTAssertEqual(SpeedUnit.mph.label, "mph")
        XCTAssertEqual(DistanceUnit.yards.label, "yd")
    }

    func testUnitSystemHelpers() {
        XCTAssertEqual(Units.speed(10, in: .metric), 36, accuracy: 1e-9)
        XCTAssertEqual(Units.distance(91.44, in: .imperial), 100, accuracy: 1e-9)
        XCTAssertEqual(Units.speedLabel(.imperial), "mph")
    }
}

final class WireCodecTests: XCTestCase {
    private let fixedDate = Date(timeIntervalSinceReferenceDate: 812_345_678.5)

    func testShotRoundTrip() throws {
        let shot = Shot(
            timestamp: fixedDate,
            club: .iron7,
            ballSpeed: 54.25,
            launchAngle: 16.5,
            carry: 135,
            apexHeight: 29,
            descentAngle: 50,
            flightTime: 6.5,
            spinRate: 7000,
            confidence: 0.9,
            trackedPoints: 14,
            isSimulated: true
        )
        let message = WireMessage.shot(shot, strobeJPEG: Data([0xFF, 0xD8, 0xFF, 0xD9]))
        let decoded = try WireCodec.decode(WireCodec.encode(message))
        XCTAssertEqual(decoded, message)
    }

    func testShotWithoutOptionalsRoundTrip() throws {
        let shot = Shot(timestamp: fixedDate, ballSpeed: 70, launchAngle: 12)
        let message = WireMessage.shot(shot, strobeJPEG: nil)
        XCTAssertEqual(try WireCodec.decode(WireCodec.encode(message)), message)
    }

    func testStatusRoundTrip() throws {
        let status = CameraStatus(
            state: .armed, fps: 239.8, lightLevel: 0.7,
            batteryLevel: 0.85, isCharging: true, thermal: .fair, timestamp: fixedDate
        )
        let message = WireMessage.status(status)
        XCTAssertEqual(try WireCodec.decode(WireCodec.encode(message)), message)
    }

    func testHelloRoundTrip() throws {
        let message = WireMessage.hello(protocolVersion: WireCodec.protocolVersion, appVersion: "0.2.0")
        XCTAssertEqual(try WireCodec.decode(WireCodec.encode(message)), message)
    }

    func testGarbageFailsToDecode() {
        XCTAssertThrowsError(try WireCodec.decode(Data("not json".utf8)))
    }
}

final class FakeShotGeneratorTests: XCTestCase {
    func testSameSeedGivesSameShot() {
        var a = SplitMix64(seed: 42)
        var b = SplitMix64(seed: 42)
        let date = Date(timeIntervalSinceReferenceDate: 0)
        var shotA = FakeShotGenerator.makeShot(club: .driver, timestamp: date, using: &a)
        var shotB = FakeShotGenerator.makeShot(club: .driver, timestamp: date, using: &b)
        shotB.id = shotA.id
        shotA.id = shotB.id
        XCTAssertEqual(shotA, shotB)
    }

    func testDriverShotsArePlausible() {
        var rng = SplitMix64(seed: 7)
        for _ in 0..<200 {
            let shot = FakeShotGenerator.makeShot(club: .driver, using: &rng)
            XCTAssertTrue((55...95).contains(shot.ballSpeed), "speed \(shot.ballSpeed)")
            XCTAssertTrue((3...20).contains(shot.launchAngle), "launch \(shot.launchAngle)")
            XCTAssertTrue((150...270).contains(shot.carry ?? 0), "carry \(shot.carry ?? 0)")
            XCTAssertTrue(shot.isSimulated)
            XCTAssertTrue(shot.spinIsEstimated)
            XCTAssertEqual(shot.club, .driver)
        }
    }

    func testWedgeCarriesShorterThanDriver() {
        var rng = SplitMix64(seed: 1)
        let driver = (0..<50).map { _ in FakeShotGenerator.makeShot(club: .driver, using: &rng).carry ?? 0 }
        let wedge = (0..<50).map { _ in FakeShotGenerator.makeShot(club: .pitchingWedge, using: &rng).carry ?? 0 }
        XCTAssertGreaterThan(driver.reduce(0, +) / 50, wedge.reduce(0, +) / 50 + 50)
    }
}
