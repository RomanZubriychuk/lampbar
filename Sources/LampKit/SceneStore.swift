import Foundation

public struct LightScene: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var name: String
    /// Settings by lamp identifier.
    public var settings: [String: LampSetting]
}

@MainActor
public final class SceneStore: ObservableObject {
    @Published public private(set) var scenes: [LightScene] = []
    @Published public private(set) var problem: String?

    private let file: URL

    public init(folder: URL = AppFolder.url) {
        file = folder.appending(path: "scenes.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            scenes = try JSONDecoder().decode([LightScene].self, from: Data(contentsOf: file))
        } catch {
            // Keep the unreadable file: the next save would overwrite it.
            let backup = folder.appending(path: "scenes-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: backup)
            problem = "Saved scenes could not be read. Kept as \(backup.lastPathComponent)."
        }
    }

    public func scene(named name: String) -> LightScene? {
        scenes.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Saves the lamps that are connected now. An existing scene with this name is updated.
    @discardableResult
    public func save(name: String, lamps: [Lamp]) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let settings = Dictionary(uniqueKeysWithValues: lamps.compactMap { lamp in
            lamp.setting.map { (lamp.id.uuidString, $0) }
        })
        guard !name.isEmpty, !settings.isEmpty else { return false }
        if let index = scenes.firstIndex(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            scenes[index].settings.merge(settings) { _, new in new }
        } else {
            scenes.append(LightScene(name: name, settings: settings))
        }
        return write()
    }

    public func delete(_ scene: LightScene) {
        scenes.removeAll { $0.id == scene.id }
        write()
    }

    @discardableResult
    private func write() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(scenes).write(to: file, options: .atomic)
            problem = nil
            return true
        } catch {
            problem = "Scenes could not be saved: \(error.localizedDescription)"
            return false
        }
    }
}

extension LightScene {
    @MainActor
    public func apply(to lamps: [Lamp]) {
        for lamp in lamps {
            if let setting = settings[lamp.id.uuidString] { lamp.set(setting) }
        }
    }
}

public enum AppFolder {
    public static let url = URL.applicationSupportDirectory.appending(path: "LampBar")
}
