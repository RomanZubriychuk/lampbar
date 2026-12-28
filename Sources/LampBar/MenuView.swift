import LampKit
import SwiftUI

struct MenuView: View {
    @ObservedObject var central: LampCentral
    @ObservedObject var scenes: SceneStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = central.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
            } else if central.lamps.isEmpty, central.candidates.isEmpty {
                Text("Looking for lamps. Switch them on and close the YONGNUO app on your phone.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(central.lamps) { lamp in
                LampRow(lamp: lamp)
                    .contextMenu { Button("Forget \(lamp.name)") { central.forget(lamp) } }
                Divider()
            }
            ForEach(central.candidates) { candidate in
                HStack {
                    Text("Found \(candidate.name)")
                    Spacer()
                    Button("Add") { central.add(candidate) }
                }
            }
            ScenesSection(scenes: scenes, lamps: central.lamps)
            Divider()
            HStack {
                Button("All On") { setAll(on: true) }
                Button("All Off") { setAll(on: false) }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { central.startPolling() }
        .onDisappear { central.stopPolling() }
    }

    private func setAll(on: Bool) {
        for lamp in central.lamps {
            guard var setting = lamp.setting else { continue }
            setting.isOn = on
            lamp.set(setting)
        }
    }
}

private struct LampRow: View {
    @ObservedObject var lamp: Lamp

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lamp.name).font(.headline)
                Spacer()
                if let setting = lamp.setting {
                    Toggle(lamp.name, isOn: Binding(
                        get: { setting.isOn },
                        set: { isOn in change { $0.isOn = isOn } }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                } else {
                    Text("Not connected").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let setting = lamp.setting {
                Group {
                    row("Brightness", icon: "sun.max", value: setting.brightness, in: 1...100, unit: "%") { value in
                        change { $0.brightness = Int(value.rounded()) }
                    }
                    if let effect = setting.effect {
                        row("Speed", icon: "speedometer", value: effect.speed, in: 1...10, unit: "") { value in
                            change { $0.effect?.speed = Int(value.rounded()) }
                        }
                    } else {
                        row("Temperature", icon: "thermometer.medium", value: setting.kelvin, in: lamp.kelvinRange, unit: "K") { value in
                            change { $0.kelvin = Int((value / 100).rounded()) * 100 }
                        }
                    }
                }
                .disabled(!setting.isOn)
                HStack {
                    Menu("Presets") {
                        ForEach(WhitePreset.all) { preset in
                            Button("\(preset.name), \(String(clamped(preset.kelvin)))K") {
                                change {
                                    $0.kelvin = preset.kelvin
                                    $0.effect = nil
                                    $0.isOn = true
                                }
                            }
                        }
                    }
                    if !lamp.effects.isEmpty {
                        Menu(setting.effect.map { lamp.effects[$0.number].name } ?? "Effects") {
                            ForEach(lamp.effects) { effect in
                                Button(effect.name) {
                                    change {
                                        $0.effect = EffectSetting(number: effect.id, speed: $0.effect?.speed ?? 5)
                                        $0.isOn = true
                                    }
                                }
                            }
                        }
                    }
                    if setting.effect != nil {
                        Button("Stop") { change { $0.effect = nil } }
                    }
                }
            }
            if lamp.didFail {
                Text("The lamp did not take the last change.").font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func clamped(_ kelvin: Int) -> Int {
        min(max(kelvin, lamp.kelvinRange.lowerBound), lamp.kelvinRange.upperBound)
    }

    private func change(_ edit: (inout LampSetting) -> Void) {
        guard var setting = lamp.setting else { return }
        edit(&setting)
        if setting != lamp.setting { lamp.set(setting) }
    }

    private func row(
        _ title: String, icon: String, value: Int, in range: ClosedRange<Int>, unit: String,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        HStack {
            Image(systemName: icon).frame(width: 18).foregroundStyle(.secondary)
            Slider(
                value: Binding(get: { Double(value) }, set: onChange),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .accessibilityLabel("\(lamp.name) \(title)")
            Text("\(String(value))\(unit)")
                .monospacedDigit()
                .frame(width: 50, alignment: .trailing)
        }
    }
}

private struct ScenesSection: View {
    @ObservedObject var scenes: SceneStore
    let lamps: [Lamp]
    @State private var newName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Scenes").font(.headline)
            ForEach(scenes.scenes) { scene in
                HStack {
                    Button(scene.name) { scene.apply(to: lamps) }
                    Spacer()
                    Menu {
                        Button("Update to Current Light") { scenes.save(name: scene.name, lamps: lamps) }
                        Button("Delete", role: .destructive) { scenes.delete(scene) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("\(scene.name) options")
                }
            }
            HStack {
                TextField("Name for the current light", text: $newName).onSubmit(save)
                Button("Save", action: save)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let problem = scenes.problem {
                Text(problem).font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private func save() {
        if scenes.save(name: newName, lamps: lamps) { newName = "" }
    }
}
