import Foundation

public struct EffectSetting: Codable, Equatable, Sendable {
    public var number: Int
    public var speed: Int

    public init(number: Int, speed: Int = 5) {
        self.number = number
        self.speed = speed
    }
}

public struct LampSetting: Codable, Equatable, Sendable {
    public var isOn: Bool
    public var kelvin: Int
    public var brightness: Int
    public var effect: EffectSetting?

    public init(isOn: Bool, kelvin: Int, brightness: Int, effect: EffectSetting? = nil) {
        self.isOn = isOn
        self.kelvin = kelvin
        self.brightness = brightness
        self.effect = effect
    }

    func clamped(to range: ClosedRange<Int>) -> LampSetting {
        LampSetting(
            isOn: isOn,
            kelvin: min(max(kelvin, range.lowerBound), range.upperBound),
            brightness: min(max(brightness, 1), 100),
            effect: isOn ? effect.map { EffectSetting(number: $0.number, speed: min(max($0.speed, 1), 10)) } : nil
        )
    }

    /// Whether a reported state shows that the wanted one was taken. Lamps do not report effects,
    /// and the colour of a lamp that is off does not matter.
    func confirms(_ wanted: LampSetting) -> Bool {
        isOn == wanted.isOn && (!isOn || wanted.effect != nil || self == wanted)
    }
}

struct LampStatus: Equatable {
    let channel: UInt8
    let setting: LampSetting
    let kelvinRange: ClosedRange<Int>

    init?(frame: Data) {
        let b = [UInt8](frame)
        guard b.count == 20, b[0] == 0xAE, b[1] == 0x23, b[19] == 0x56 else { return nil }
        func word(_ i: Int) -> Int { Int(b[i]) << 8 | Int(b[i + 1]) }
        guard word(10) >= 1000, word(10) < word(12), word(12) <= 20000, b[14] <= 100 else { return nil }
        channel = b[6]
        setting = LampSetting(isOn: b[7] == 1, kelvin: word(8), brightness: Int(b[14]))
        kelvinRange = word(10)...word(12)
    }
}

enum LampCommand {
    static let queryStatus = Data([0xAE, 0x22, 0x04, 0x56])

    static func power(channel: UInt8, isOn: Bool) -> Data {
        Data([0xAE, 0x01, 0x06, channel, isOn ? 1 : 0, 0x56])
    }

    /// The sixth byte pauses the effect when it is 1, which leaves the lamp dark.
    static func playEffect(channel: UInt8, number: Int) -> Data {
        Data([0xAE, 0x09, 0x07, channel, UInt8(number), 0, 0x56])
    }

    static func effectParameters(channel: UInt8, number: Int, speed: Int, brightness: Int) -> Data {
        Data([0xAE, 0x0D, 0x08, channel, UInt8(number), UInt8(speed), UInt8(brightness), 0x56])
    }

    static func white(channel: UInt8, setting: LampSetting, range: ClosedRange<Int>) -> Data {
        let position = Double(setting.kelvin - range.lowerBound) / Double(range.upperBound - range.lowerBound)
        let cool = Int((Double(setting.brightness) * position).rounded())
        return Data([
            0xAE, 0x03, 0x0A, channel,
            UInt8(setting.kelvin >> 8), UInt8(setting.kelvin & 0xFF),
            UInt8(setting.brightness), UInt8(cool), UInt8(setting.brightness - cool),
            0x56,
        ])
    }
}
