import Foundation

/// Shot detection state machine states (implemented in milestone 5).
public enum CaptureState: String, Codable, CaseIterable, Sendable {
    case idle
    case ballDetected
    case armed
    case shot
    case tracking
    case result

    /// Big label shown in the camera UI and the display status bar.
    public var label: String {
        switch self {
        case .idle: return "NO BALL"
        case .ballDetected: return "BALL FOUND"
        case .armed: return "READY"
        case .shot: return "SHOT DETECTED"
        case .tracking: return "TRACKING"
        case .result: return "RESULT"
        }
    }
}

/// Device thermal state, mirrors ProcessInfo.ThermalState without depending on it.
public enum ThermalLevel: String, Codable, CaseIterable, Sendable {
    case nominal
    case fair
    case serious
    case critical
}

/// Heartbeat sent from the camera phone to the display phone every second.
public struct CameraStatus: Codable, Equatable, Sendable {
    public var state: CaptureState
    /// Measured capture frame rate.
    public var fps: Double
    /// Scene brightness estimate, 0 (dark) ... 1 (bright).
    public var lightLevel: Double
    /// Battery level 0...1, nil if unknown.
    public var batteryLevel: Double?
    public var isCharging: Bool
    public var thermal: ThermalLevel
    public var timestamp: Date

    public init(
        state: CaptureState,
        fps: Double,
        lightLevel: Double,
        batteryLevel: Double?,
        isCharging: Bool,
        thermal: ThermalLevel,
        timestamp: Date = Date()
    ) {
        self.state = state
        self.fps = fps
        self.lightLevel = lightLevel
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
        self.thermal = thermal
        self.timestamp = timestamp
    }
}
