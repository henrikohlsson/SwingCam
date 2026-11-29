/// Basic information and physical constants shared by the whole app.
public enum SwingCoreInfo {
    /// Version of the core logic package.
    public static let version = "0.1.0"

    /// Official minimum golf ball diameter (USGA / R&A), in meters.
    public static let golfBallDiameterMeters = 0.04267

    /// Greeting used by the pipeline smoke test app.
    public static func greeting() -> String {
        "Hello SwingCam (core \(version))"
    }
}
