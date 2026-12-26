import CoreBluetooth

struct FoundAdapter: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    /// Its name or services look like an OBD adapter's.
    var likely: Bool
}

/// A Bluetooth LE adapter that carries serial text over a pair of characteristics.
/// Without a `target` it scans and reports what it finds.
@MainActor final class BluetoothTransport: NSObject, OBDTransport {
    var onText: ((String) -> Void)?
    var onState: ((Bool, String?) -> Void)?
    var onFound: ((FoundAdapter) -> Void)?

    private var central: CBCentralManager?
    private var target: UUID?
    private var discovered: [UUID: CBPeripheral] = [:]
    private var peripheral: CBPeripheral?
    private var writer: CBCharacteristic?
    private var ready = false

    /// Serial-style services used by common ELM327 clones, Veepeak, Vgate and OBDLink.
    private static let serialServices = Set(
        [
            "FFF0", "FFE0", "18F0", "FFE5",
            "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2",
            "49535343-FE7D-4AE5-8FA9-9FAFD205E455",
            "6E400001-B5A3-F393-E0A9-E50E24DCCA9E",
        ].map(CBUUID.init)
    )

    private static let adapterNames = [
        "OBD", "ELM", "VLINK", "VGATE", "VEEPEAK", "IOS-V", "CARISTA", "LELINK", "VIECAR",
    ]

    init(target: UUID? = nil) { self.target = target }

    func open() {
        if central == nil {
            // Scanning starts once Bluetooth reports that it's on.
            central = CBCentralManager(delegate: self, queue: .main)
        } else {
            connectOrScan()
        }
    }

    func connect(_ id: UUID) {
        target = id
        connectOrScan()
    }

    private func connectOrScan() {
        guard let central, central.state == .poweredOn else { return }
        guard let target else {
            central.scanForPeripherals(withServices: nil)
            return
        }
        let known = discovered[target] ?? central.retrievePeripherals(withIdentifiers: [target]).first
        guard let known else {
            onState?(false, "Adapter not found. Scan again.")
            return
        }
        central.stopScan()
        peripheral = known
        known.delegate = self
        central.connect(known)
    }

    func send(_ text: String) {
        guard let peripheral, let writer else { return }
        let type: CBCharacteristicWriteType =
            writer.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let data = Data(text.utf8)
        let chunk = max(20, peripheral.maximumWriteValueLength(for: type))
        for start in stride(from: 0, to: data.count, by: chunk) {
            let part = data.subdata(in: start..<min(data.count, start + chunk))
            peripheral.writeValue(part, for: writer, type: type)
        }
    }

    func close() {
        central?.stopScan()
        if let peripheral { central?.cancelPeripheralConnection(peripheral) }
        peripheral = nil
        onState = nil
        onText = nil
    }
}

extension BluetoothTransport: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn: connectOrScan()
            case .unauthorized: onState?(false, "Bluetooth access is off. Turn it on in Settings.")
            case .poweredOff: onState?(false, "Bluetooth is off.")
            case .unsupported: onState?(false, "Bluetooth isn’t available on this device.")
            default: break
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi: NSNumber
    ) {
        MainActor.assumeIsolated {
            let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
            guard let name = peripheral.name ?? advertisedName else { return }
            discovered[peripheral.identifier] = peripheral

            let services = Set(advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? [])
            let soundsRight = Self.adapterNames.contains { name.uppercased().contains($0) }
            onFound?(
                .init(
                    id: peripheral.identifier,
                    name: name,
                    rssi: rssi.intValue,
                    likely: soundsRight || !services.isDisjoint(with: Self.serialServices)
                )
            )
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(nil)
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didFailToConnect peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated { onState?(false, error?.localizedDescription ?? "Couldn’t connect.") }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            writer = nil
            ready = false
            onState?(false, "The adapter disconnected.")
        }
    }
}

extension BluetoothTransport: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            // Some adapters offer several serial services. Keep switching until one starts notifying.
            guard Self.serialServices.contains(service.uuid), writer == nil || !ready else { return }
            let characteristics = service.characteristics ?? []
            let notifier = characteristics.first { !$0.properties.isDisjoint(with: [.notify, .indicate]) }
            let writable = characteristics.first { !$0.properties.isDisjoint(with: [.write, .writeWithoutResponse]) }
            guard let notifier, let writable else { return }
            writer = writable
            peripheral.setNotifyValue(true, for: notifier)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateNotificationStateFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        MainActor.assumeIsolated {
            guard characteristic.isNotifying, !ready else { return }
            ready = true
            onState?(true, nil)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard let data = characteristic.value, let text = String(data: data, encoding: .ascii) else { return }
        MainActor.assumeIsolated { onText?(text) }
    }
}
