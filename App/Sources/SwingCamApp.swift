import SwiftData
import SwiftUI

@main
struct SwingCamApp: App {
    init() {
        AppLog.shared.log("SwingCam \(AppInfo.versionString) launched")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
        .modelContainer(for: [SessionRecord.self, ShotRecord.self])
    }
}
