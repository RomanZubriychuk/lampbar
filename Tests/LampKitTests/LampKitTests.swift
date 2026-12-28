import XCTest
@testable import LampKit

/// Answers like a real lamp and can ignore the first writes.
@MainActor
final class FakeLamp {
    let lamp = Lamp(id: UUID(), name: "YN150WY", settleDelay: .milliseconds(10))
    var state = LampSetting(isOn: true, kelvin: 5600, brightness: 100)
    var playing: UInt8?
    var ignoredWrites = 0
    var sent: [Data] = []

    func connect() async {
        lamp.connected { [unowned self] data in
            sent.append(data)
            Task { @MainActor in self.handle([UInt8](data)) }
        }
        while !lamp.isReady { await Task.yield() }
        sent = []
    }

    private func handle(_ b: [UInt8]) {
        lamp.writeFinished()
        if b[1] == 0x22 {
            lamp.received(frame(state))
        } else if ignoredWrites > 0 {
            ignoredWrites -= 1
        } else if b[1] == 0x01 {
            state.isOn = b[4] == 1
        } else if b[1] == 0x09 {
            playing = b[5] == 0 ? b[4] : nil
        } else if b[1] == 0x03 {
            state.kelvin = Int(b[4]) << 8 | Int(b[5])
            state.brightness = Int(b[6])
            playing = nil
        }
    }
}

func frame(_ s: LampSetting) -> Data {
    Data([0xAE, 0x23, 0x14, 0x04, 0x16, 0x01, 0x0B, s.isOn ? 1 : 0, UInt8(s.kelvin >> 8), UInt8(s.kelvin & 0xFF),
          0x0A, 0x8C, 0x19, 0x64, UInt8(s.brightness), 0x00, 0xF0, 0x64, 0x01, 0x56])
}

@MainActor
final class LampKitTests: XCTestCase {
    func testReadsStatusCapturedFromYN360Mini() throws {
        let bytes: [UInt8] = [0xAE, 0x23, 0x14, 0x00, 0xEB, 0x01, 0x01, 0x01, 0x11, 0xF8, 0x0A, 0x8C, 0x1D, 0x4C,
                              0x34, 0x00, 0x0D, 0x28, 0x64, 0x56]
        let status = try XCTUnwrap(LampStatus(frame: Data(bytes)))
        XCTAssertEqual(status.channel, 1)
        XCTAssertEqual(status.setting, LampSetting(isOn: true, kelvin: 4600, brightness: 52))
        XCTAssertEqual(status.kelvinRange, 2700...7500)
        XCTAssertNil(LampStatus(frame: Data(bytes.dropLast())))
    }

    func testWhiteCommandMatchesFrameAcceptedByYN150() {
        let setting = LampSetting(isOn: true, kelvin: 3200, brightness: 40)
        XCTAssertEqual(
            LampCommand.white(channel: 11, setting: setting, range: 2700...6500),
            Data([0xAE, 0x03, 0x0A, 0x0B, 0x0C, 0x80, 0x28, 0x05, 0x23, 0x56]))
    }

    func testDraggingSendsOnlyTheLatestValue() async {
        let fake = FakeLamp()
        await fake.connect()
        for brightness in 1...50 {
            fake.lamp.set(LampSetting(isOn: true, kelvin: 5600, brightness: brightness))
        }
        let settled = await fake.lamp.settle()
        XCTAssertTrue(settled)
        XCTAssertEqual(fake.state.brightness, 50)
        XCTAssertEqual(fake.sent.filter { $0[1] == 0x03 }.count, 2)
    }

    func testSendsAgainWhenTheLampIgnoresAWrite() async {
        let fake = FakeLamp()
        await fake.connect()
        fake.ignoredWrites = 1
        fake.lamp.set(LampSetting(isOn: true, kelvin: 3200, brightness: 30))
        let settled = await fake.lamp.settle()
        XCTAssertTrue(settled)
        XCTAssertEqual(fake.state, LampSetting(isOn: true, kelvin: 3200, brightness: 30))
    }

    func testReportsFailureAndShowsTheRealState() async {
        let fake = FakeLamp()
        await fake.connect()
        fake.ignoredWrites = .max
        fake.lamp.set(LampSetting(isOn: true, kelvin: 3200, brightness: 30))
        let settled = await fake.lamp.settle()
        XCTAssertFalse(settled)
        XCTAssertEqual(fake.lamp.setting, fake.state)
    }

    func testQuickOffAndOnEndsOn() async {
        let fake = FakeLamp()
        await fake.connect()
        fake.lamp.set(LampSetting(isOn: false, kelvin: 5600, brightness: 100))
        fake.lamp.set(LampSetting(isOn: true, kelvin: 4300, brightness: 70))
        let settled = await fake.lamp.settle()
        XCTAssertTrue(settled)
        XCTAssertEqual(fake.state, LampSetting(isOn: true, kelvin: 4300, brightness: 70))
    }

    func testSceneSurvivesRestartAndRestoresTheLight() async {
        let folder = temporaryFolder()
        let fake = FakeLamp()
        await fake.connect()
        XCTAssertTrue(SceneStore(folder: folder).save(name: "Shoot", lamps: [fake.lamp]))
        fake.lamp.set(LampSetting(isOn: false, kelvin: 3500, brightness: 10))
        _ = await fake.lamp.settle()

        let runner = CommandRunner(lamps: { [fake.lamp] }, scenes: SceneStore(folder: folder))
        let reply = await runner.run(["scene", "shoot"])
        XCTAssertTrue(reply.isOK)
        XCTAssertEqual(fake.state, LampSetting(isOn: true, kelvin: 5600, brightness: 100))
    }

    func testUnreadableScenesFileIsKept() throws {
        let folder = temporaryFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("broken".utf8).write(to: folder.appending(path: "scenes.json"))
        XCTAssertNotNil(SceneStore(folder: folder).problem)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(files.contains { $0.hasPrefix("scenes-unreadable") })
    }

    func testYN150StaysInsideTheRangeItReallySupports() async {
        let fake = FakeLamp()
        await fake.connect()
        fake.lamp.set(LampSetting(isOn: true, kelvin: 6500, brightness: 50))
        let settled = await fake.lamp.settle()
        XCTAssertTrue(settled)
        XCTAssertEqual(fake.state.kelvin, 5600)
    }

    func testEffectPlaysIsSavedInASceneAndStops() async {
        let fake = FakeLamp()
        await fake.connect()
        let store = SceneStore(folder: temporaryFolder())
        let runner = CommandRunner(lamps: { [fake.lamp] }, scenes: store)

        let played = await runner.run(["set", "150", "effect=bad-bulb", "speed=7", "brightness=20"])
        XCTAssertTrue(played.isOK)
        XCTAssertEqual(fake.playing, 8)
        XCTAssertTrue(fake.sent.contains(Data([0xAE, 0x0D, 0x08, 0x0B, 8, 7, 20, 0x56])))
        XCTAssertEqual(fake.lamp.setting?.effect, EffectSetting(number: 8, speed: 7))
        _ = await runner.run(["save", "Horror"])

        let stopped = await runner.run(["set", "150", "preset=tungsten"])
        XCTAssertTrue(stopped.isOK)
        XCTAssertNil(fake.playing)
        XCTAssertEqual(fake.state.kelvin, 3200)

        _ = await runner.run(["scene", "horror"])
        XCTAssertEqual(fake.playing, 8)
        let wrong = await runner.run(["set", "150", "effect=police-car"])
        XCTAssertFalse(wrong.isOK)
    }

    func testEffectListsMatchTheLamps() {
        XCTAssertEqual(LampEffect.biColor.count, 12)
        XCTAssertEqual(LampEffect.color.count, 31)
    }

    func testReadsScenesSavedBeforeEffectsExisted() throws {
        let old = Data(#"{"isOn":true,"kelvin":5600,"brightness":100}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(LampSetting.self, from: old),
                       LampSetting(isOn: true, kelvin: 5600, brightness: 100))
    }

    func testRangeChangeDuringAPendingChangeDoesNotCrash() {
        let lamp = Lamp(id: UUID(), name: "YN360MiNi")
        var sent: [Data] = []
        lamp.connected { sent.append($0) }
        lamp.received(frame(LampSetting(isOn: true, kelvin: 5600, brightness: 50)))
        lamp.set(LampSetting(isOn: true, kelvin: 2700, brightness: 50))
        var narrow = frame(LampSetting(isOn: true, kelvin: 5600, brightness: 50))
        narrow.replaceSubrange(10...11, with: [0x13, 0x88])
        lamp.received(narrow)
        lamp.writeFinished()
        XCTAssertEqual(sent.last.map { Int($0[4]) << 8 | Int($0[5]) }, 5000)
    }

    func testRejectsImplausibleStatus() {
        XCTAssertNil(LampStatus(frame: frame(LampSetting(isOn: true, kelvin: 5600, brightness: 255))))
        var wide = frame(LampSetting(isOn: true, kelvin: 5600, brightness: 50))
        wide.replaceSubrange(10...13, with: [0x00, 0x00, 0xFF, 0xFF])
        XCTAssertNil(LampStatus(frame: wide))
    }

    func testLampNamesCannotCarryTerminalCodes() {
        XCTAssertEqual(LampCentral.cleanName("YN\u{1B}[2J\n150"), "YN[2J150")
        XCTAssertEqual(LampCentral.cleanName("\u{202E}\u{07}"), "Lamp")
        XCTAssertEqual(LampCentral.cleanName(String(repeating: "Y", count: 500)).count, 40)
    }

    func testSetCommandChangesOnlyWhatIsNamed() async {
        let fake = FakeLamp()
        await fake.connect()
        let runner = CommandRunner(lamps: { [fake.lamp] }, scenes: SceneStore(folder: temporaryFolder()))
        let good = await runner.run(["set", "150", "brightness=35"])
        XCTAssertTrue(good.isOK)
        XCTAssertEqual(fake.state, LampSetting(isOn: true, kelvin: 5600, brightness: 35))
        for bad in [["set", "150", "brightness=200"], ["set", "360", "on"], ["set", "150"], []] {
            let reply = await runner.run(bad)
            XCTAssertFalse(reply.isOK)
        }
        XCTAssertEqual(fake.state.brightness, 35)
    }

    private func temporaryFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}
