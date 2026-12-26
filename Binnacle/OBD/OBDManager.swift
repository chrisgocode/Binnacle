import SwiftUI

/// Connects to an adapter, asks the car for readings in a loop, and reconnects when the link drops.
@MainActor @Observable final class OBDManager {
    enum Status: Equatable {
        case off
        case scanning
        case connecting
        case live
        case failed(String)
    }

    private(set) var status: Status = .off
    private(set) var telemetry = Telemetry()
    private(set) var found: [FoundAdapter] = []
    /// Nil until codes have been read; empty when there are none.
    private(set) var codes: [String]?
    private(set) var readingCodes = false
    private(set) var vin: String?
    /// Name of the adapter in use.
    private(set) var adapter = ""

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private var transport: OBDTransport?
    @ObservationIgnored private var session: Task<Void, Never>?
    @ObservationIgnored private var retry: Task<Void, Never>?
    /// False once the user disconnects, so a dropped link isn't retried.
    @ObservationIgnored private var shouldReconnect = false

    // The command in flight.
    @ObservationIgnored private var buffer = ""
    @ObservationIgnored private var waiter: CheckedContinuation<String?, Never>?
    @ObservationIgnored private var commandNumber = 0

    @ObservationIgnored private var supported: Set<UInt8> = []
    @ObservationIgnored private var isCAN = true
    /// Work to slip between readings, such as fault codes.
    @ObservationIgnored private var jobs: [() async -> Void] = []

    init(settings: Settings) { self.settings = settings }

    var live: Bool { status == .live }
}

// MARK: - Connecting

extension OBDManager {
    /// Reconnects to the adapter used last time, if any.
    func resume() {
        if settings.prefs.obdKind == "ble", let id = UUID(uuidString: settings.prefs.obdID) {
            connect(BluetoothTransport(target: id), name: "Bluetooth adapter")
        } else if settings.prefs.obdKind == "wifi" {
            connectWiFi()
        }
    }

    func scan() {
        disconnect(forget: false)
        found = []
        status = .scanning
        let bluetooth = BluetoothTransport()
        bluetooth.onFound = { [weak self] in self?.list($0) }
        bluetooth.onState = { [weak self] _, problem in
            if let problem { self?.status = .failed(problem) }
        }
        transport = bluetooth
        bluetooth.open()
    }

    private func list(_ adapter: FoundAdapter) {
        if let index = found.firstIndex(where: { $0.id == adapter.id }) {
            found[index] = adapter
        } else {
            found.append(adapter)
        }
        found.sort { ($0.likely ? 1 : 0, $0.name) > ($1.likely ? 1 : 0, $1.name) }
    }

    func pick(_ adapter: FoundAdapter) {
        guard let bluetooth = transport as? BluetoothTransport else { return }
        settings.prefs.obdKind = "ble"
        settings.prefs.obdID = adapter.id.uuidString
        attach(bluetooth, name: adapter.name)
        bluetooth.connect(adapter.id)
    }

    func connectWiFi() {
        settings.prefs.obdKind = "wifi"
        connect(WiFiTransport(host: settings.prefs.obdHost, port: settings.prefs.obdPort), name: "Wi-Fi adapter")
    }

    func connect(_ transport: OBDTransport, name: String) {
        disconnect(forget: false)
        attach(transport, name: name)
        transport.open()
    }

    private func attach(_ transport: OBDTransport, name: String) {
        self.transport = transport
        adapter = name
        status = .connecting
        shouldReconnect = true
        buffer = ""
        transport.onText = { [weak self] in self?.receive($0) }
        transport.onState = { [weak self] isUp, problem in
            guard let self else { return }
            if isUp {
                session?.cancel()
                session = Task { await self.runSession() }
            } else {
                drop(problem ?? "Disconnected.")
            }
        }
    }

    func disconnect(forget: Bool = true) {
        shouldReconnect = false
        retry?.cancel()
        endSession()
        transport?.close()
        transport = nil
        status = .off
        codes = nil
        vin = nil
        if forget {
            settings.prefs.obdKind = ""
            settings.prefs.obdID = ""
        }
    }

    private func drop(_ reason: String) {
        endSession()
        status = .failed(reason)
        guard shouldReconnect else { return }
        retry?.cancel()
        retry = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled, shouldReconnect { resume() }
        }
    }

    private func endSession() {
        session?.cancel()
        finishCommand(with: nil)
        telemetry = .init()
        jobs = []
        readingCodes = false
    }
}

// MARK: - Asking one thing at a time

/// An ELM327 handles one command at a time and ends every reply with ">".
extension OBDManager {
    private func receive(_ text: String) {
        buffer += text.replacingOccurrences(of: "\0", with: "")
        guard let prompt = buffer.firstIndex(of: ">") else { return }
        let reply = String(buffer[..<prompt])
        buffer = String(buffer[buffer.index(after: prompt)...])
        finishCommand(with: reply)
    }

    private func finishCommand(with reply: String?) {
        let current = waiter
        waiter = nil
        current?.resume(returning: reply)
    }

    /// The adapter's reply, or nil when it stays silent.
    private func ask(_ command: String, timeout: Double = 2) async -> String? {
        guard let transport, waiter == nil else { return nil }
        commandNumber += 1
        let number = commandNumber
        buffer = ""
        return await withCheckedContinuation { continuation in
            waiter = continuation
            transport.send(command + "\r")
            Task {
                try? await Task.sleep(for: .seconds(timeout))
                if self.commandNumber == number { self.finishCommand(with: nil) }
            }
        }
    }
}

// MARK: - Session

extension OBDManager {
    private func runSession() async {
        guard await ask("ATZ", timeout: 4) != nil else { return drop("The adapter didn’t answer.") }
        // Echo, line feeds, spaces and headers off; adaptive timing on; find the protocol automatically.
        for command in ["ATE0", "ATL0", "ATS0", "ATH0", "ATAT1", "ATSP0"] { _ = await ask(command) }

        guard await findSupportedPIDs() else {
            return drop("Adapter found, but the car didn’t answer. Turn the ignition on.")
        }
        await identifyProtocol()
        await readVIN()
        status = .live
        await pollReadings()
    }

    private func findSupportedPIDs() async -> Bool {
        // The first request makes the adapter search for the car's protocol, which is slow.
        guard let raw = await ask("0100", timeout: 12), let mask = OBDCodec.reply(raw, mode: 1, pid: 0) else {
            return false
        }
        supported = OBDCodec.supported(mask, base: 0)
        for base in [UInt8(0x20), 0x40] where supported.contains(base) {
            if let raw = await ask(String(format: "01%02X", base)),
                let mask = OBDCodec.reply(raw, mode: 1, pid: base)
            {
                supported.formUnion(OBDCodec.supported(mask, base: base))
            }
        }
        return true
    }

    private func identifyProtocol() async {
        guard let digit = await ask("ATDPN")?.trimmingCharacters(in: .whitespacesAndNewlines).last,
            let number = Int(String(digit), radix: 16)
        else { return }
        isCAN = number >= 6
    }

    private func readVIN() async {
        guard let raw = await ask("0902", timeout: 4) else { return }
        let bytes = OBDCodec.messages(raw)
            .filter { $0.count > 3 && $0[0] == 0x49 }
            .flatMap { $0.dropFirst(3) }
        let text = String(decoding: bytes.filter { $0 > 32 && $0 < 127 }, as: UTF8.self)
        if text.count == 17 { vin = text }
    }

    /// Reads revs and speed every round, plus one slower-changing value in turn.
    private func pollReadings() async {
        let fast = [PID.rpm, .speed].filter { supported.contains($0.rawValue) }
        let slow = PID.allCases.filter { supported.contains($0.rawValue) && !fast.contains($0) }
        var round = 0
        var silentRounds = 0

        while !Task.isCancelled {
            while !jobs.isEmpty { await jobs.removeFirst()() }

            var reading = telemetry
            var heard = false
            for pid in fast + (slow.isEmpty ? [] : [slow[round % slow.count]]) {
                if Task.isCancelled { return }
                if let raw = await ask(pid.command),
                    let bytes = OBDCodec.reply(raw, mode: 1, pid: pid.rawValue)
                {
                    pid.apply(bytes, to: &reading)
                    heard = true
                }
            }
            round += 1
            if Task.isCancelled { return }

            if heard {
                reading.time = .now
                telemetry = reading
                silentRounds = 0
            } else {
                silentRounds += 1
                if silentRounds > 5 { return drop("Lost contact with the car.") }
            }
            if !supported.contains(PID.volts.rawValue), round % 40 == 1 { await readAdapterVoltage() }
            try? await Task.sleep(for: .milliseconds(40))
        }
    }

    /// The adapter measures the battery itself, for cars that don't report it.
    private func readAdapterVoltage() async {
        guard let raw = await ask("ATRV"), let volts = Double(raw.filter { "0123456789.".contains($0) }) else {
            return
        }
        telemetry.volts = volts
    }
}

// MARK: - Fault codes

extension OBDManager {
    func readCodes() {
        guard live, !readingCodes else { return }
        readingCodes = true
        jobs.append { [weak self] in
            guard let self else { return }
            if let raw = await ask("03", timeout: 5) {
                // Some cars answer "NO DATA" when nothing is stored. Any other failure means we don't know.
                let unknown = OBDCodec.failed(raw) && !raw.uppercased().contains("NO DATA")
                codes = unknown ? nil : OBDCodec.troubleCodes(raw, isCAN: isCAN)
            }
            readingCodes = false
        }
    }

    func clearCodes() {
        guard live else { return }
        jobs.append { [weak self] in
            _ = await self?.ask("04", timeout: 5)
            self?.readCodes()
        }
    }
}
