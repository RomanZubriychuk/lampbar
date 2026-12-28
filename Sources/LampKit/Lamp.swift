import Foundation

/// One lamp. Lamps can acknowledge a write and still ignore it, so every change
/// is read back and sent again if the lamp reports something else.
@MainActor
public final class Lamp: ObservableObject, Identifiable {
    public nonisolated let id: UUID
    public let name: String

    @Published public private(set) var setting: LampSetting?
    @Published public private(set) var kelvinRange = 2700...6500
    @Published public private(set) var didFail = false

    public var isReady: Bool { setting != nil }
    public let effects: [LampEffect]

    private static let effectsByName = ["YN150WY": LampEffect.biColor, "YN360MiNi": LampEffect.color]

    /// The YN150 reports 2700-6500K but snaps anything outside 3200-5600K to these limits.
    private static let realKelvinRanges = ["YN150WY": 3200...5600]

    private let settleDelay: Duration
    private var write: ((Data) -> Void)?
    private var isWriting = false
    private var frames: [Data] = []

    private var channel: UInt8 = 1
    private var assumedOn = false
    private var playing: Int?
    private var target: LampSetting?
    private var needsSend = false
    private var retriesLeft = 0
    private var awaitingConfirmation = false
    private var confirmation: Task<Void, Never>?

    init(id: UUID, name: String, settleDelay: Duration = .milliseconds(400)) {
        self.id = id
        self.name = name
        self.settleDelay = settleDelay
        effects = Self.effectsByName[name] ?? []
    }

    public func set(_ new: LampSetting) {
        guard isReady else { return }
        var new = new.clamped(to: kelvinRange)
        if let number = new.effect?.number, !effects.indices.contains(number) { new.effect = nil }
        target = new
        setting = new
        didFail = false
        retriesLeft = 2
        resend()
    }

    /// Reads the lamp again, so changes made with its own knobs show up.
    public func refresh() {
        guard write != nil, target == nil, !isWriting, setting?.effect == nil else { return }
        enqueue(LampCommand.queryStatus)
    }

    /// Waits until the last change is confirmed. Returns false if the lamp did not take it.
    public func settle() async -> Bool {
        while target != nil, isReady {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return isReady && !didFail
    }

    // MARK: - Connection

    func connected(write: @escaping (Data) -> Void) {
        self.write = write
        isWriting = false
        enqueue(LampCommand.queryStatus)
    }

    func disconnected() {
        confirmation?.cancel()
        write = nil
        isWriting = false
        frames = []
        target = nil
        needsSend = false
        awaitingConfirmation = false
        setting = nil
    }

    func writeFinished() {
        isWriting = false
        pump()
    }

    func received(_ frame: Data) {
        guard write != nil, let status = LampStatus(frame: frame) else { return }
        channel = status.channel
        let range = Self.realKelvinRanges[name] ?? status.kelvinRange
        if kelvinRange != range {
            kelvinRange = range
            target = target?.clamped(to: range)
        }

        guard let target else {
            accept(status)
            return
        }
        guard awaitingConfirmation else { return }
        awaitingConfirmation = false
        confirmation?.cancel()
        if status.setting.confirms(target) {
            self.target = nil
            if target.effect == nil { accept(status) }
        } else {
            retryOrFail(actual: status)
        }
    }

    // MARK: - Sending

    private func accept(_ status: LampStatus) {
        assumedOn = status.setting.isOn
        if setting != status.setting { setting = status.setting }
    }

    private func resend() {
        confirmation?.cancel()
        awaitingConfirmation = false
        needsSend = true
        pump()
    }

    private func retryOrFail(actual: LampStatus?) {
        if retriesLeft > 0 {
            retriesLeft -= 1
            if let actual { assumedOn = actual.setting.isOn }
            resend()
        } else {
            target = nil
            didFail = true
            if let actual { accept(actual) }
        }
    }

    private func enqueue(_ frame: Data) {
        frames.append(frame)
        pump()
    }

    private func pump() {
        guard let write, !isWriting else { return }
        if frames.isEmpty, needsSend, let target {
            needsSend = false
            frames = commands(for: target)
            assumedOn = target.isOn
            playing = target.effect?.number
        }
        if !frames.isEmpty {
            isWriting = true
            write(frames.removeFirst())
        } else if target != nil, !awaitingConfirmation {
            confirmAfterDelay()
        }
    }

    private func commands(for target: LampSetting) -> [Data] {
        guard target.isOn else { return [LampCommand.power(channel: channel, isOn: false)] }
        var commands = assumedOn ? [] : [LampCommand.power(channel: channel, isOn: true)]
        if let effect = target.effect {
            if playing != effect.number || !assumedOn {
                commands.append(LampCommand.playEffect(channel: channel, number: effect.number))
            }
            commands.append(LampCommand.effectParameters(
                channel: channel, number: effect.number, speed: effect.speed, brightness: target.brightness))
        } else {
            commands.append(LampCommand.white(channel: channel, setting: target, range: kelvinRange))
        }
        return commands
    }

    private func confirmAfterDelay() {
        confirmation?.cancel()
        confirmation = Task { [weak self, settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled, let self else { return }
            self.awaitingConfirmation = true
            self.enqueue(LampCommand.queryStatus)
            try? await Task.sleep(for: settleDelay * 4)
            guard !Task.isCancelled, self.awaitingConfirmation else { return }
            self.awaitingConfirmation = false
            self.retryOrFail(actual: nil)
        }
    }
}
