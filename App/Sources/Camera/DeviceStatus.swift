import Foundation
import SwingCore
import UIKit

/// Reads battery and thermal state for the heartbeat.
enum DeviceStatus {
    static func snapshot(state: CaptureState, fps: Double, lightLevel: Double) -> CameraStatus {
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        let charging = device.batteryState == .charging || device.batteryState == .full

        return CameraStatus(
            state: state,
            fps: fps,
            lightLevel: lightLevel,
            batteryLevel: level < 0 ? nil : Double(level),
            isCharging: charging,
            thermal: thermalLevel()
        )
    }

    static func thermalLevel() -> ThermalLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .nominal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .nominal
        }
    }
}
