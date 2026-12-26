import Network
import SwiftUI
import UIKit

/// The dashboard's side of the link: advertises itself and receives from one iPhone at a time.
@MainActor @Observable final class LinkHost {
    /// Name of the linked iPhone.
    private(set) var peer: String?
    private(set) var running = false
    private(set) var problem: String?

    @ObservationIgnored var onMessage: ((LinkMessage) -> Void)?
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var connection: NWConnection?
    /// Holds connections through their handshake; nothing else keeps them alive.
    @ObservationIgnored private var pending: [NWConnection] = []
    @ObservationIgnored private var framer = LineFramer()

    private static let mostPending = 5

    var port: UInt16? { listener?.port?.rawValue }

    /// Port 0 lets the system choose one.
    func start(code: String, port: UInt16 = 0) {
        stop()
        let parameters = LinkWire.parameters(code: code)
        guard let listener = try? NWListener(using: parameters, on: .init(rawValue: port) ?? .any) else {
            problem = "Couldn’t start the link."
            return
        }
        listener.service = .init(name: UIDevice.current.name, type: LinkWire.serviceType)
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.listenerChanged(to: state) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(connection) }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
        for connection in pending { connection.cancel() }
        pending = []
        connection?.cancel()
        connection = nil
        peer = nil
        running = false
    }

    private func listenerChanged(to state: NWListener.State) {
        switch state {
        case .ready:
            running = true
            problem = nil
        case .failed, .waiting:
            running = false
            problem = "Allow Local Network access in Settings, then try again."
        default:
            break
        }
    }

    private func accept(_ candidate: NWConnection) {
        if pending.count >= Self.mostPending { pending.removeFirst().cancel() }
        pending.append(candidate)
        candidate.stateUpdateHandler = { [weak self, weak candidate] state in
            MainActor.assumeIsolated {
                guard let self, let candidate else { return }
                self.connection(candidate, changedTo: state)
            }
        }
        candidate.start(queue: .main)
    }

    private func connection(_ candidate: NWConnection, changedTo state: NWConnection.State) {
        switch state {
        case .ready:
            // The handshake passed, so it knows the code. The newest iPhone replaces the previous one.
            pending.removeAll { $0 === candidate }
            connection?.cancel()
            connection = candidate
            framer = .init()
            receive(from: candidate)
        case .failed, .cancelled:
            pending.removeAll { $0 === candidate }
            if connection === candidate {
                connection = nil
                peer = nil
            }
        default:
            break
        }
    }

    private func receive(from source: NWConnection) {
        source.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, finished, error in
            MainActor.assumeIsolated {
                guard let self, self.connection === source else { return }
                if let data { self.handle(data) }
                if finished || error != nil {
                    source.cancel()
                } else {
                    self.receive(from: source)
                }
            }
        }
    }

    private func handle(_ data: Data) {
        for line in framer.push(data) {
            // A newer app version may send messages this one doesn't know. Skip them.
            guard let message = try? JSONDecoder().decode(LinkMessage.self, from: line) else { continue }
            if case .hello(let name) = message { peer = name }
            onMessage?(message)
        }
    }
}
