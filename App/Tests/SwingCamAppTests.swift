import XCTest
import SwingCore
@testable import SwingCam

final class SwingCamAppTests: XCTestCase {
    func testBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "com.henrikohlsson.swingcam")
    }

    func testRoleRawValuesAreStable() {
        // Stored in UserDefaults; changing these would forget the user's choice.
        XCTAssertEqual(AppRole.camera.rawValue, "camera")
        XCTAssertEqual(AppRole.display.rawValue, "display")
    }

    func testServiceTypeMatchesBonjourServices() {
        let services = Bundle.main.object(forInfoDictionaryKey: "NSBonjourServices") as? [String] ?? []
        XCTAssertTrue(services.contains("_\(PeerConnection.serviceType)._tcp"))
        XCTAssertTrue(services.contains("_\(PeerConnection.serviceType)._udp"))
    }

    func testFakeStrobeIsJPEG() throws {
        let shot = FakeShotGenerator.makeShot(club: .iron7)
        let data = try XCTUnwrap(FakeStrobeRenderer.jpeg(for: shot))
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        XCTAssertLessThan(data.count, 200_000)
    }

    func testDeviceStatusSnapshot() {
        let status = DeviceStatus.snapshot(state: .idle, fps: 0, lightLevel: 0)
        XCTAssertEqual(status.state, .idle)
    }
}
