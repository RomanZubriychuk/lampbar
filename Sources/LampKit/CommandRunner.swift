import Foundation

public struct CommandReply: Codable, Equatable, Sendable {
    public var isOK: Bool
    public var text: String
}

/// Runs the commands of the `lamp` command line tool inside the app, which owns the Bluetooth connection.
@MainActor
public final class CommandRunner {
    public static let usage = """
    lamp status
    lamp set <lamp|all> [on|off] [brightness=1-100] [kelvin=3200-5600|preset=<name>]
    lamp set <lamp|all> effect=<name|off> [speed=1-10] [brightness=1-100]
    lamp presets
    lamp effects
    lamp scenes
    lamp scene <name>
    lamp save <name>
    <lamp> is any part of the lamp's name, for example 150.
    """

    private let lamps: () -> [Lamp]
    private let scenes: SceneStore

    public init(lamps: @escaping () -> [Lamp], scenes: SceneStore) {
        self.lamps = lamps
        self.scenes = scenes
    }

    public func run(_ arguments: [String]) async -> CommandReply {
        let rest = Array(arguments.dropFirst())
        switch arguments.first {
        case "status" where rest.isEmpty:
            return await status()
        case "set" where rest.count >= 2:
            return await set(rest[0], changes: Array(rest.dropFirst()))
        case "presets" where rest.isEmpty:
            let lines = WhitePreset.all.map { "\(slug($0.name)) \($0.kelvin)K" }
            return CommandReply(isOK: true, text: lines.joined(separator: "\n"))
        case "effects" where rest.isEmpty:
            let lines = lamps().map { "\($0.name): " + $0.effects.map { slug($0.name) }.joined(separator: ", ") }
            return CommandReply(isOK: true, text: lines.joined(separator: "\n"))
        case "scenes" where rest.isEmpty:
            let names = scenes.scenes.map(\.name)
            return CommandReply(isOK: true, text: names.isEmpty ? "No scenes yet." : names.joined(separator: "\n"))
        case "scene" where !rest.isEmpty:
            return await apply(rest.joined(separator: " "))
        case "save" where !rest.isEmpty:
            return save(rest.joined(separator: " "))
        default:
            return CommandReply(isOK: false, text: Self.usage)
        }
    }

    private func status() async -> CommandReply {
        lamps().forEach { $0.refresh() }
        try? await Task.sleep(for: .milliseconds(600))
        guard !lamps().isEmpty else { return CommandReply(isOK: false, text: "No lamps found.") }
        return CommandReply(isOK: true, text: lamps().map(describe).joined(separator: "\n"))
    }

    private func set(_ query: String, changes: [String]) async -> CommandReply {
        let matches = lamps().filter { query == "all" || $0.name.localizedCaseInsensitiveContains(query) }
        guard !matches.isEmpty else { return CommandReply(isOK: false, text: "No lamp matches \(query).") }
        guard query == "all" || matches.count == 1 else {
            return CommandReply(isOK: false, text: "Several lamps match \(query): " + matches.map(\.name).joined(separator: ", "))
        }

        var isOn: Bool?, brightness: Int?, kelvin: Int?, effectName: String?, speed: Int?
        for change in changes {
            let parts = change.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let value = parts.count == 2 ? parts[1] : nil
            let number = value.flatMap(Int.init) ?? 0
            switch parts[0] {
            case "on" where value == nil: isOn = true
            case "off" where value == nil: isOn = false
            case "brightness" where (1...100).contains(number): brightness = number
            case "kelvin" where (1000...20000).contains(number): kelvin = number
            case "speed" where (1...10).contains(number): speed = number
            case "effect" where value != nil: effectName = value
            case "preset":
                guard let preset = WhitePreset.all.first(where: { slug($0.name) == value }) else {
                    return CommandReply(isOK: false, text: "No such preset. See: lamp presets")
                }
                kelvin = preset.kelvin
            default: return CommandReply(isOK: false, text: "Cannot use \(change).\n\(Self.usage)")
            }
        }

        var effects: [UUID: LampEffect] = [:]
        if let effectName, effectName != "off" {
            for lamp in matches {
                guard let effect = lamp.effects.first(where: { slug($0.name) == effectName }) else {
                    return CommandReply(isOK: false, text: "\(lamp.name) has no effect \(effectName). See: lamp effects")
                }
                effects[lamp.id] = effect
            }
        }

        for lamp in matches {
            guard var new = lamp.setting else { continue }
            new.isOn = isOn ?? new.isOn
            new.brightness = brightness ?? new.brightness
            if let kelvin {
                new.kelvin = kelvin
                new.effect = nil
            }
            if let effect = effects[lamp.id] {
                new.effect = EffectSetting(number: effect.id, speed: new.effect?.speed ?? 5)
                new.isOn = isOn ?? true
            } else if effectName == "off" {
                new.effect = nil
            }
            if let speed { new.effect?.speed = speed }
            lamp.set(new)
        }
        return await settled(matches)
    }

    private func apply(_ name: String) async -> CommandReply {
        guard let scene = scenes.scene(named: name) else {
            return CommandReply(isOK: false, text: "No scene named \(name).")
        }
        let used = lamps().filter { scene.settings[$0.id.uuidString] != nil }
        scene.apply(to: used)
        return await settled(used)
    }

    private func save(_ name: String) -> CommandReply {
        scenes.save(name: name, lamps: lamps())
            ? CommandReply(isOK: true, text: "Saved \(name).")
            : CommandReply(isOK: false, text: scenes.problem ?? "No connected lamps to save.")
    }

    private func settled(_ lamps: [Lamp]) async -> CommandReply {
        var isOK = true
        for lamp in lamps where await !lamp.settle() { isOK = false }
        return CommandReply(isOK: isOK, text: lamps.map(describe).joined(separator: "\n"))
    }

    private func describe(_ lamp: Lamp) -> String {
        guard let setting = lamp.setting else { return "\(lamp.name): not connected" }
        let range = "\(lamp.kelvinRange.lowerBound)-\(lamp.kelvinRange.upperBound)K"
        let failure = lamp.didFail ? " (did not take the last change)" : ""
        let effect = setting.effect.map { ", effect \(slug(lamp.effects[$0.number].name)) speed \($0.speed)" } ?? ""
        return "\(lamp.name): \(setting.isOn ? "on" : "off"), brightness \(setting.brightness)%, \(setting.kelvin)K\(effect), range \(range)\(failure)"
    }

    private func slug(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: " ", with: "-")
    }
}
