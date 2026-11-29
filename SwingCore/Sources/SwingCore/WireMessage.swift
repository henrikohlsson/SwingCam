import Foundation

/// Everything sent between the camera phone and the display phone.
public enum WireMessage: Codable, Equatable, Sendable {
    /// First message after connecting, lets peers detect incompatible builds.
    case hello(protocolVersion: Int, appVersion: String)
    /// A finished shot plus an optional JPEG strobe image.
    case shot(Shot, strobeJPEG: Data?)
    /// Heartbeat from the camera.
    case status(CameraStatus)
}

/// JSON encoding for `WireMessage`.
public enum WireCodec {
    /// Bump when the message format changes incompatibly.
    public static let protocolVersion = 1

    public static func encode(_ message: WireMessage) throws -> Data {
        try JSONEncoder().encode(message)
    }

    public static func decode(_ data: Data) throws -> WireMessage {
        try JSONDecoder().decode(WireMessage.self, from: data)
    }
}
