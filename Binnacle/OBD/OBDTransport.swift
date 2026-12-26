import Foundation
import Network

/// A pipe of text to an adapter. All callbacks arrive on the main queue.
@MainActor protocol OBDTransport: AnyObject {
    var onText: ((String) -> Void)? { get set }
    /// Whether the link is up and, when it isn't, why.
    var onState: ((Bool, String?) -> Void)? { get set }
    func open()
    func send(_ text: String)
    func close()
}

/// An adapter that runs its own Wi-Fi network and listens on a TCP port.
@MainActor final class WiFiTransport: OBDTransport {
    var onText: ((String) -> Void)?
    var onState: ((Bool, String?) -> Void)?
    private let connection: NWConnection

    init(host: String, port: Int) {
        let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)) ?? 35000
        connection = NWConnection(host: .init(host), port: port, using: .tcp)
    }

    func open() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready:
                    self?.onState?(true, nil)
                    self?.receive()
                case .failed(let error):
                    self?.onState?(false, error.localizedDescription)
                case .waiting:
                    self?.onState?(false, "Can’t reach the adapter. Join its Wi-Fi network first.")
                default:
                    break
                }
            }
        }
        connection.start(queue: .main)
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, finished, error in
            MainActor.assumeIsolated {
                if let data, let text = String(data: data, encoding: .ascii) { self?.onText?(text) }
                if finished || error != nil {
                    self?.onState?(false, "The adapter closed the connection.")
                } else {
                    self?.receive()
                }
            }
        }
    }

    func send(_ text: String) {
        connection.send(content: Data(text.utf8), completion: .idempotent)
    }

    func close() {
        connection.stateUpdateHandler = nil
        connection.cancel()
    }
}
