import XCTest
@testable import SwingCore

final class FlightModelTests: XCTestCase {
    /// TrackMan PGA Tour averages: (mph, launch °, rpm) → carry yd, apex yd, land °.
    private let tour: [(name: String, mph: Double, launch: Double, rpm: Double, carry: Double, apex: Double, land: Double)] = [
        ("Driver", 167, 10.9, 2686, 275, 32, 37),
        ("3 wood", 158, 9.2, 3655, 243, 30, 43),
        ("5 iron", 132, 12.1, 5361, 194, 31, 47),
        ("7 iron", 120, 16.3, 7097, 172, 32, 50),
        ("PW", 102, 24.2, 9304, 136, 29, 52),
    ]

    func testPrintTourComparison() {
        for c in tour {
            let r = FlightModel.simulate(LaunchConditions(ballSpeed: c.mph * Units.metersPerMile / 3600, launchAngle: c.launch, spinRPM: c.rpm))
            print(String(format: "%@: carry %.0f yd (TM %.0f), apex %.0f yd (TM %.0f), land %.0f° (TM %.0f), %.1f s",
                         c.name, Units.yards(fromMeters: r.carry), c.carry, Units.yards(fromMeters: r.apexHeight), c.apex, r.descentAngle, c.land, r.flightTime))
        }
    }

    func testCarryMatchesTourAverages() {
        for c in tour {
            let r = FlightModel.simulate(LaunchConditions(ballSpeed: c.mph * Units.metersPerMile / 3600, launchAngle: c.launch, spinRPM: c.rpm))
            let carry = Units.yards(fromMeters: r.carry)
            XCTAssertEqual(carry, c.carry, accuracy: c.carry * 0.05, "\(c.name) carry")
            XCTAssertEqual(r.descentAngle, c.land, accuracy: 7, "\(c.name) descent")
            XCTAssertEqual(Units.yards(fromMeters: r.apexHeight), c.apex, accuracy: 5, "\(c.name) apex")
        }
    }

    func testVacuumLimitWithoutAir() {
        var env = FlightEnvironment()
        env.airDensity = 0
        let r = FlightModel.simulate(LaunchConditions(ballSpeed: 30, launchAngle: 45, spinRPM: 0), environment: env)
        // Range = v² sin(2θ) / g
        XCTAssertEqual(r.carry, 900 / 9.81, accuracy: 0.05)
        XCTAssertEqual(r.apexHeight, 900 * 0.5 / (2 * 9.81), accuracy: 0.05)
        XCTAssertEqual(r.descentAngle, 45, accuracy: 0.2)
    }

    func testMoreSpeedCarriesFarther() {
        let slow = FlightModel.simulate(LaunchConditions(ballSpeed: 50, launchAngle: 15, spinRPM: 6000))
        let fast = FlightModel.simulate(LaunchConditions(ballSpeed: 60, launchAngle: 15, spinRPM: 6000))
        XCTAssertGreaterThan(fast.carry, slow.carry)
    }

    func testCompleteFillsEstimatedSpinAndFlight() {
        let shot = Shot(club: .iron7, ballSpeed: 50, launchAngle: 17)
        let done = FlightModel.complete(shot)
        XCTAssertEqual(done.spinRate, 7000)
        XCTAssertTrue(done.spinIsEstimated)
        XCTAssertNotNil(done.carry)
        XCTAssertGreaterThan(done.carry ?? 0, 100)
        XCTAssertGreaterThan(done.flightTime ?? 0, 3)
    }

    func testSpinEstimateWithoutClubUsesLaunchAngle() {
        XCTAssertEqual(FlightModel.estimatedSpin(club: nil, launchAngle: 10.8), Club.driver.profile.spinRPM)
        XCTAssertEqual(FlightModel.estimatedSpin(club: nil, launchAngle: 30), Club.lobWedge.profile.spinRPM)
    }
}
