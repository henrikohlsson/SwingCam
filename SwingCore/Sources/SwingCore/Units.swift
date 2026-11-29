/// Display unit system. Values are always stored in SI units.
public enum UnitSystem: String, Codable, CaseIterable, Sendable {
    case metric
    case imperial
}

/// Speed display unit, chosen independently from distances
/// (many golfers use mph for speed and meters for distance).
public enum SpeedUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case mph
    case kmh

    public var id: String { rawValue }
    public var label: String { self == .mph ? "mph" : "km/h" }

    /// Converts a speed in m/s to this unit.
    public func convert(mps: Double) -> Double {
        self == .mph ? Units.mph(fromMps: mps) : Units.kmh(fromMps: mps)
    }
}

/// Distance display unit for carry and apex.
public enum DistanceUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case meters
    case yards

    public var id: String { rawValue }
    public var label: String { self == .meters ? "m" : "yd" }

    /// Converts a distance in meters to this unit.
    public func convert(meters: Double) -> Double {
        self == .meters ? meters : Units.yards(fromMeters: meters)
    }
}

/// Unit conversions from SI.
public enum Units {
    public static let metersPerYard = 0.9144
    public static let metersPerFoot = 0.3048
    public static let metersPerMile = 1609.344

    public static func kmh(fromMps value: Double) -> Double { value * 3.6 }
    public static func mph(fromMps value: Double) -> Double { value * 3600 / metersPerMile }
    public static func yards(fromMeters value: Double) -> Double { value / metersPerYard }
    public static func feet(fromMeters value: Double) -> Double { value / metersPerFoot }

    /// Speed in the unit system's speed unit (km/h or mph).
    public static func speed(_ mps: Double, in system: UnitSystem) -> Double {
        system == .metric ? kmh(fromMps: mps) : mph(fromMps: mps)
    }

    /// Distance in the unit system's distance unit (m or yd).
    public static func distance(_ meters: Double, in system: UnitSystem) -> Double {
        system == .metric ? meters : yards(fromMeters: meters)
    }

    /// Height in the unit system's height unit (m or ft).
    public static func height(_ meters: Double, in system: UnitSystem) -> Double {
        system == .metric ? meters : feet(fromMeters: meters)
    }

    public static func speedLabel(_ system: UnitSystem) -> String { system == .metric ? "km/h" : "mph" }
    public static func distanceLabel(_ system: UnitSystem) -> String { system == .metric ? "m" : "yd" }
    public static func heightLabel(_ system: UnitSystem) -> String { system == .metric ? "m" : "ft" }
}
