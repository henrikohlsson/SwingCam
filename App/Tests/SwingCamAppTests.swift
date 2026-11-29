import XCTest
import SwingCore
@testable import SwingCam

final class SwingCamAppTests: XCTestCase {
    func testAppLinksSwingCore() {
        XCTAssertFalse(SwingCoreInfo.greeting().isEmpty)
    }

    func testBundleIdentifier() {
        // Host app bundle is loaded when tests run inside the app.
        let id = Bundle.main.bundleIdentifier ?? ""
        XCTAssertEqual(id, "com.henrikohlsson.swingcam")
    }
}
