import Foundation

/// Which job this phone does. One app, two roles.
enum AppRole: String, CaseIterable, Identifiable {
    case camera
    case display

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: return "Camera"
        case .display: return "Display"
        }
    }

    var subtitle: String {
        switch self {
        case .camera: return "Films the ball at 240 fps on a tripod and sends shot data."
        case .display: return "Shows shot data, session table and stats."
        }
    }

    var systemImage: String {
        switch self {
        case .camera: return "camera.fill"
        case .display: return "chart.bar.xaxis"
        }
    }

    /// UserDefaults key for the remembered role.
    static let storageKey = "appRole"
}

enum AppInfo {
    static var versionString: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
    }
}
