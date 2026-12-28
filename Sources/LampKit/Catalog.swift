/// The light source presets of the YONGNUO app. The app does not document its temperatures,
/// so these are the usual values for each source.
public struct WhitePreset: Identifiable, Sendable {
    public let name: String
    public let kelvin: Int
    public var id: String { name }

    public static let all = [
        WhitePreset(name: "Sunrise", kelvin: 2800),
        WhitePreset(name: "Tungsten", kelvin: 3200),
        WhitePreset(name: "Halogen", kelvin: 3400),
        WhitePreset(name: "Fluorescent", kelvin: 4200),
        WhitePreset(name: "Outdoor", kelvin: 5500),
        WhitePreset(name: "HMI", kelvin: 5600),
        WhitePreset(name: "Xenon", kelvin: 6000),
    ]
}

public struct LampEffect: Identifiable, Equatable, Sendable {
    /// The position in the lamp's own effect list, starting from 0.
    public let id: Int
    public let name: String

    /// The order of the YN150 Ultra Bi manual.
    static let biColor = list([
        "Lightning", "Screen reflection", "Paparazzi", "Strobe", "SOS", "White breathing",
        "Explosion", "Fireworks", "Bad bulb", "Sunrise", "Yellow breathing", "Temperature cycle",
    ])

    /// The order of the effects screen in the YONGNUO app.
    static let color = list([
        "Lightning", "Screen reflection", "Candlelight", "Sunrise", "Fireworks", "RGB fast cycle",
        "RGB slow cycle", "Police car", "Ambulance", "Fire truck", "Paparazzi", "Strobe", "SOS",
        "Alpine SOS", "Party fast", "Party slow", "Fire scene", "Red flash", "Green flash",
        "Blue flash", "Yellow flash", "Purple flash", "Cyan flash", "Warm breathing",
        "Warm purple breathing", "Red breathing", "Green breathing", "Blue breathing",
        "White breathing", "Yellow breathing", "Temperature cycle",
    ])

    private static func list(_ names: [String]) -> [LampEffect] {
        names.enumerated().map { LampEffect(id: $0.offset, name: $0.element) }
    }
}
