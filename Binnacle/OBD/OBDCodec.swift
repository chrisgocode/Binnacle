import Foundation

/// Turns the text an ELM327-style adapter sends (echo, spaces and headers off) into bytes and fault codes.
enum OBDCodec {
    private static let failures = [
        "NO DATA", "UNABLE TO CONNECT", "CAN ERROR", "BUS ERROR", "STOPPED", "BUS INIT: ...ERROR", "ERROR", "?",
    ]

    static func failed(_ raw: String) -> Bool {
        let text = raw.uppercased()
        return failures.contains { text.contains($0) }
    }

    /// One byte array per message.
    ///
    /// The adapter splits a long (ISO-TP) reply into a three-digit hex length followed by numbered lines,
    /// "00A", "0:4304…", "1:C123…". Those are joined and cut to the stated length.
    static func messages(_ raw: String) -> [[UInt8]] {
        var messages: [[UInt8]] = []
        var joined = ""
        var expectedLength: Int?

        func finishJoined() {
            if !joined.isEmpty {
                let bytes = hex(joined)
                messages.append(expectedLength.map { Array(bytes.prefix($0)) } ?? bytes)
            }
            joined = ""
            expectedLength = nil
        }

        for rawLine in raw.uppercased().components(separatedBy: CharacterSet(charactersIn: "\r\n>")) {
            let line =
                rawLine
                .replacingOccurrences(of: " ", with: "")
                .replacingOccurrences(of: "SEARCHING...", with: "")
            if line.isEmpty { continue }

            if let colon = line.firstIndex(of: ":"), line.distance(from: line.startIndex, to: colon) == 1 {
                // Line 0 again means a second control unit is answering.
                if line.first == "0", !joined.isEmpty {
                    let length = expectedLength
                    finishJoined()
                    expectedLength = length
                }
                joined += line[line.index(after: colon)...]
            } else if line.count == 3, let length = Int(line, radix: 16) {
                finishJoined()
                expectedLength = length
            } else {
                let bytes = hex(line)
                if !bytes.isEmpty { messages.append(bytes) }
            }
        }
        finishJoined()
        return messages
    }

    /// Empty unless the whole text is pairs of hex digits.
    static func hex(_ text: String) -> [UInt8] {
        let digits = Array(text)
        guard digits.count.isMultiple(of: 2) else { return [] }
        var bytes: [UInt8] = []
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(digits[index...index + 1]), radix: 16) else { return [] }
            bytes.append(byte)
        }
        return bytes
    }

    /// The data bytes answering one request. A reply repeats the mode with 0x40 added, then the PID.
    static func reply(_ raw: String, mode: UInt8, pid: UInt8) -> [UInt8]? {
        let match = messages(raw).first { $0.count > 2 && $0[0] == mode + 0x40 && $0[1] == pid }
        return match.map { Array($0.dropFirst(2)) }
    }

    /// Decodes the 32-bit mask that says which of the next 32 PIDs the car supports.
    static func supported(_ mask: [UInt8], base: UInt8) -> Set<UInt8> {
        var pids = Set<UInt8>()
        for (index, byte) in mask.prefix(4).enumerated() {
            for bit in 0..<8 where byte & (0x80 >> bit) != 0 {
                pids.insert(base + UInt8(index * 8 + bit) + 1)
            }
        }
        return pids
    }

    /// CAN replies carry a count byte after 0x43; older protocols don't, and pad with zeros.
    static func troubleCodes(_ raw: String, isCAN: Bool) -> [String] {
        var codes: [String] = []
        for message in messages(raw) where message.first == 0x43 {
            let bytes = Array(message.dropFirst(isCAN ? 2 : 1))
            for index in stride(from: 0, to: bytes.count - 1, by: 2) {
                let high = bytes[index]
                let low = bytes[index + 1]
                if high == 0, low == 0 { continue }
                let code = troubleCode(high, low)
                if !codes.contains(code) { codes.append(code) }
            }
        }
        return codes
    }

    /// Two bits of system letter, two bits of first digit, then three hex digits.
    private static func troubleCode(_ high: UInt8, _ low: UInt8) -> String {
        let system = ["P", "C", "B", "U"][Int(high >> 6)]
        return system + String(format: "%X%X%02X", (high >> 4) & 3, high & 15, low)
    }

    static func explain(_ code: String) -> String {
        if let known = explanations[code] { return known }
        switch code.first {
        case "P": return "Engine or transmission fault"
        case "C": return "Chassis fault, such as brakes or steering"
        case "B": return "Body system fault"
        default: return "Communication fault between car computers"
        }
    }

    private static let explanations = [
        "P0101": "Mass airflow sensor out of range",
        "P0113": "Intake air temperature sensor reads high",
        "P0128": "Coolant below thermostat temperature",
        "P0135": "Oxygen sensor heater, bank 1 sensor 1",
        "P0171": "Fuel mixture too lean, bank 1",
        "P0172": "Fuel mixture too rich, bank 1",
        "P0174": "Fuel mixture too lean, bank 2",
        "P0300": "Random or multiple cylinder misfire",
        "P0301": "Cylinder 1 misfire",
        "P0302": "Cylinder 2 misfire",
        "P0303": "Cylinder 3 misfire",
        "P0304": "Cylinder 4 misfire",
        "P0401": "Exhaust gas recirculation flow low",
        "P0420": "Catalytic converter efficiency low, bank 1",
        "P0430": "Catalytic converter efficiency low, bank 2",
        "P0440": "Evaporative emission system fault",
        "P0442": "Small evaporative emission leak",
        "P0455": "Large evaporative emission leak, often a loose fuel cap",
        "P0500": "Vehicle speed sensor fault",
        "P0505": "Idle control system fault",
        "P0562": "System voltage low",
        "P0700": "Transmission control system fault",
    ]
}
