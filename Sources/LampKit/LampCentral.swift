import CoreBluetooth
import Foundation

/// Finds the lamps, keeps them connected and routes Bluetooth events to them.
@MainActor
public final class LampCentral: NSObject, ObservableObject {
    @Published public private(set) var lamps: [Lamp] = []
    /// Lamps nearby that the user has not added. They may belong to somebody else.
    @Published public private(set) var candidates: [Candidate] = []
    @Published public private(set) var problem: String?

    public struct Candidate: Identifiable {
        public let id: UUID
        public let name: String
        let peripheral: CBPeripheral
    }

    private static let service = CBUUID(string: "F000AA60-0451-4000-B000-000000000000")
    private static let writeID = CBUUID(string: "F000AA61-0451-4000-B000-000000000000")
    private static let notifyID = CBUUID(string: "F000AA63-0451-4000-B000-000000000000")
    private static let knownLampsKey = "knownLamps"

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var scanTimeout: Task<Void, Never>?
    private var polling: Task<Void, Never>?

    public override init() {
        super.init()
        for (id, name) in knownLamps {
            if let id = UUID(uuidString: id) { insert(Lamp(id: id, name: Self.cleanName(name))) }
        }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    public func scan() {
        guard central.state == .poweredOn else { return }
        central.scanForPeripherals(withServices: nil)
        scanTimeout?.cancel()
        scanTimeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            self?.central.stopScan()
        }
    }

    public func startPolling() {
        scan()
        polling?.cancel()
        polling = Task { [weak self] in
            while !Task.isCancelled {
                self?.lamps.forEach { $0.refresh() }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    public func stopPolling() {
        polling?.cancel()
    }

    public func add(_ candidate: Candidate) {
        candidates.removeAll { $0.id == candidate.id }
        guard !lamps.contains(where: { $0.id == candidate.id }) else { return }
        insert(Lamp(id: candidate.id, name: candidate.name))
        knownLamps[candidate.id.uuidString] = candidate.name
        connect(candidate.peripheral)
    }

    public func forget(_ lamp: Lamp) {
        lamp.disconnected()
        lamps.removeAll { $0.id == lamp.id }
        knownLamps[lamp.id.uuidString] = nil
        if let peripheral = peripherals.removeValue(forKey: lamp.id) { central.cancelPeripheralConnection(peripheral) }
    }

    /// Names come from the radio, so they can hold anything, including terminal escape codes.
    nonisolated static func cleanName(_ name: String) -> String {
        let visible = name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let clean = String(String.UnicodeScalarView(visible)).prefix(40).trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? "Lamp" : clean
    }

    private var knownLamps: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: Self.knownLampsKey) as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: Self.knownLampsKey) }
    }

    private func insert(_ lamp: Lamp) {
        lamps.append(lamp)
        lamps.sort { $0.name < $1.name }
    }

    private func connect(_ peripheral: CBPeripheral) {
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        // A pending connection has no timeout: it completes when the lamp is switched on.
        central.connect(peripheral)
    }

    private func lamp(for peripheral: CBPeripheral) -> Lamp? {
        lamps.first { $0.id == peripheral.identifier }
    }
}

extension LampCentral: @preconcurrency CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            problem = nil
            central.retrievePeripherals(withIdentifiers: lamps.map(\.id)).forEach(connect)
            scan()
        case .unauthorized:
            problem = "Allow Bluetooth for LampBar in System Settings > Privacy & Security."
        case .poweredOff:
            problem = "Bluetooth is off."
        default:
            problem = "Bluetooth is not available."
        }
        if central.state != .poweredOn {
            peripherals = [:]
            candidates = []
            lamps.forEach { $0.disconnected() }
        }
    }

    public func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi: NSNumber
    ) {
        guard peripherals[peripheral.identifier] == nil else { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard name.uppercased().hasPrefix("YN") || services.contains(Self.service) else { return }
        if lamp(for: peripheral) != nil {
            connect(peripheral)
        } else if candidates.count < 8, !candidates.contains(where: { $0.id == peripheral.identifier }) {
            candidates.append(Candidate(id: peripheral.identifier, name: Self.cleanName(name), peripheral: peripheral))
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.service])
    }

    public func centralManager(
        _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
    ) {
        reconnect(peripheral)
    }

    public func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
    ) {
        lamp(for: peripheral)?.disconnected()
        reconnect(peripheral)
    }

    private func reconnect(_ peripheral: CBPeripheral) {
        Task {
            try? await Task.sleep(for: .seconds(1))
            guard central.state == .poweredOn, lamp(for: peripheral) != nil else { return }
            connect(peripheral)
        }
    }
}

extension LampCentral: @preconcurrency CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        peripheral.services?.forEach {
            peripheral.discoverCharacteristics([Self.writeID, Self.notifyID], for: $0)
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
    ) {
        if let notify = service.characteristics?.first(where: { $0.uuid == Self.notifyID }) {
            peripheral.setNotifyValue(true, for: notify)
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?
    ) {
        guard characteristic.isNotifying,
              let write = characteristic.service?.characteristics?.first(where: { $0.uuid == Self.writeID })
        else { return }
        lamp(for: peripheral)?.connected { [weak peripheral] data in
            peripheral?.writeValue(data, for: write, type: .withResponse)
        }
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        lamp(for: peripheral)?.writeFinished()
    }

    public func peripheral(
        _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
    ) {
        if let value = characteristic.value { lamp(for: peripheral)?.received(value) }
    }
}
