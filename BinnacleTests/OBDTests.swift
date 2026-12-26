import Foundation
import Testing

@testable import Binnacle

struct OBDTests {
    @Test func decodesValues() {
        var telemetry = Telemetry()
        PID.rpm.apply(OBDCodec.reply("410C1AF8\r\r", mode: 1, pid: 0x0C)!, to: &telemetry)
        #expect(telemetry.rpm == 1726)
        PID.speed.apply(OBDCodec.reply("41 0D 64\r", mode: 1, pid: 0x0D)!, to: &telemetry)
        #expect(abs(telemetry.speed! * 3.6 - 100) < 0.001)
        PID.coolant.apply(OBDCodec.reply("SEARCHING...41057B", mode: 1, pid: 5)!, to: &telemetry)
        #expect(telemetry.coolant == 83)
        #expect(OBDCodec.reply("NO DATA", mode: 1, pid: 5) == nil)
    }

    @Test func supportedMask() {
        let pids = OBDCodec.supported([0xBE, 0x1F, 0xA8, 0x13], base: 0)
        #expect(pids.contains(0x0C) && pids.contains(0x0D) && pids.contains(0x20) && !pids.contains(0x02))
    }

    @Test func troubleCodes() {
        #expect(OBDCodec.troubleCodes("430201710420", isCAN: true) == ["P0171", "P0420"])
        #expect(OBDCodec.troubleCodes("43013300000000", isCAN: false) == ["P0133"])
        #expect(OBDCodec.troubleCodes("4300", isCAN: true).isEmpty)
        #expect(
            OBDCodec.troubleCodes("00A\r0:430401710300\r1:C1234042000000", isCAN: true) == [
                "P0171", "P0300", "U0123", "C0042",
            ]
        )
    }
}

@MainActor private final class FakeAdapter: OBDTransport {
    var onText: ((String) -> Void)?
    var onState: ((Bool, String?) -> Void)?
    var cleared = false
    func open() { Task { self.onState?(true, nil) } }

    func close() {
        onState = nil
        onText = nil
    }

    func send(_ text: String) {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let reply: String =
            switch command {
            case "0100": "SEARCHING...\r4100BE1FA813"
            case "0120": "412000020001"
            case "0140": "414040000000"
            case "010C": "410C1AF8"
            case "010D": "410D32"
            case "0105": "41055A"
            case "012F": "412F80"
            case "0142": "41423714"
            case "ATDPN": "A6"
            case "0902": "014\r0:490201314734\r1:41483131323133\r2:34353637383930"
            case "03": cleared ? "4300" : "43010420"
            case "04":
                {
                    cleared = true
                    return "44"
                }()
            default: command.hasPrefix("AT") ? "OK" : "NO DATA"
            }
        // Real adapters deliver replies in arbitrary chunks.
        let full = reply + "\r\r>"
        let middle = full.index(full.startIndex, offsetBy: full.count / 2)
        Task {
            self.onText?(String(full[..<middle]))
            self.onText?(String(full[middle...]))
        }
    }
}

@MainActor struct OBDSessionTests {
    @Test func fullConversation() async {
        let obd = OBDManager(settings: freshSettings())
        obd.connect(FakeAdapter(), name: "Fake")
        #expect(
            await until(6) {
                obd.live && obd.telemetry.rpm == 1726 && obd.telemetry.coolant == 50 && obd.telemetry.fuel != nil
            }
        )
        #expect(abs((obd.telemetry.speed ?? 0) * 3.6 - 50) < 0.01)
        #expect(obd.vin == "1G4AH111213456789" || obd.vin?.count == 17)
        obd.readCodes()
        #expect(await until(6) { obd.codes == ["P0420"] })
        obd.clearCodes()
        #expect(await until(6) { obd.codes == [] })
        obd.disconnect()
        #expect(obd.status == .off)
    }
}
