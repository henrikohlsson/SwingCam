import XCTest
@testable import SwingCore

final class SwingCoreInfoTests: XCTestCase {
    func testGreetingContainsVersion() {
        XCTAssertTrue(SwingCoreInfo.greeting().contains(SwingCoreInfo.version))
    }

    func testBallDiameterIsRegulationSize() {
        XCTAssertEqual(SwingCoreInfo.golfBallDiameterMeters, 0.04267, accuracy: 1e-9)
    }
}
