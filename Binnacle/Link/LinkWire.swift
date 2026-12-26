import CryptoKit
import Foundation
import Network

/// What the iPhone sends to the dashboard, as one JSON object per line.
enum LinkMessage: Codable {
    case hello(String)
    case fix(Fix)
    case destination(SavedPlace)
    case sightings([Sighting])
}

/// Turns an arbitrary stream of bytes back into whole lines.
struct LineFramer {
    static let newline = UInt8(ascii: "\n")

    /// A peer that never ends its line must not be able to fill memory.
    private static let largestLine = 1_000_000

    private var buffer = Data()

    mutating func push(_ data: Data) -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let end = buffer.firstIndex(of: Self.newline) {
            lines.append(buffer[buffer.startIndex..<end])
            buffer = Data(buffer[(end + 1)...])
        }
        if buffer.count > Self.largestLine { buffer = Data() }
        return lines
    }
}

/// The connection settings both sides share.
enum LinkWire {
    static let serviceType = "_binnacle._tcp"

    /// The code as it is compared: capitals and digits only.
    static func clean(_ code: String) -> String {
        code.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    /// The code as people read it, "ABCD EFGH".
    static func pretty(_ code: String) -> String {
        let cleaned = clean(code)
        return cleaned.count > 4 ? "\(cleaned.prefix(4)) \(cleaned.dropFirst(4))" : cleaned
    }

    /// TLS keyed by the pairing code: devices without it can neither connect nor read your location.
    static func parameters(code: String) -> NWParameters {
        let secret = HMAC<SHA256>.authenticationCode(
            for: Data("binnacle-link-v1".utf8),
            using: SymmetricKey(data: Data(clean(code).utf8))
        )
        let key = secret.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("binnacle".utf8).withUnsafeBytes { DispatchData(bytes: $0) }

        let tls = NWProtocolTLS.Options()
        sec_protocol_options_add_pre_shared_key(
            tls.securityProtocolOptions,
            key as __DispatchData,
            identity as __DispatchData
        )
        sec_protocol_options_append_tls_ciphersuite(
            tls.securityProtocolOptions,
            tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!
        )

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 3

        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }
}
