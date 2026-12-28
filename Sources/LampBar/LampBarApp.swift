import LampKit
import SwiftUI

@main
struct LampBarApp: App {
    @StateObject private var central: LampCentral
    @StateObject private var scenes: SceneStore

    init() {
        let central = LampCentral()
        let scenes = SceneStore()
        _central = StateObject(wrappedValue: central)
        _scenes = StateObject(wrappedValue: scenes)

        let runner = CommandRunner(lamps: { central.lamps }, scenes: scenes)
        do {
            try ControlSocket.serve { await runner.run($0) }
        } catch {
            NSLog("The lamp command is not available: \(error)")
        }
    }

    var body: some Scene {
        MenuBarExtra("LampBar", systemImage: "lightbulb") {
            MenuView(central: central, scenes: scenes)
        }
        .menuBarExtraStyle(.window)
    }
}
