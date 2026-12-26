import Network
import SwiftUI
import UIKit

/// The iPhone's side of the link: finds a dashboard, streams to it, and keeps trying when it drops.
@MainActor @Observable final class LinkSender {
    enum Status: Equatable {
        case off
        case looking
        case connecting(String)
        case linked(String)
    }

    private(set) var status: Status = .off
    private(set) var hint: String?
    /// How many messages have gone out.
    private(set) var sent = 0

    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private var connection: NWConnection?
    @ObservationIgnored private var code = ""
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var candidates: [NWEndpoint] = []

    private static let connectTimeout = Duration.seconds(8)
    private static let retryDelay = Duration.seconds(2)

    var linked: Bool {
        if case .linked = status { return true }
        return false
    }

    /// `direct` skips discovery. Tests use it over loopback, where the Mac firewall doesn’t interfere.
    func start(code: String, direct: NWEndpoint? = nil) {
        stop()
        self.code = code
        status = .looking
        hint = nil
        failures = 0
        if let direct {
            candidates = [direct]
            connectToNextCandidate()
        } else {
            candidates = []
            browse()
        }
    }

    func stop() {
        browser?.cancel()
        browser = nil
        // Cleared before cancelling, so the callback sees it's no longer the current connection.
        let old = connection
        connection = nil
        old?.cancel()
        status = .off
        sent = 0
    }

    func send(_ message: LinkMessage) {
        guard linked, let connection, var line = try? JSONEncoder().encode(message) else { return }
        line.append(LineFramer.newline)
        connection.send(content: line, completion: .contentProcessed { _ in })
        sent += 1
    }

    // MARK: Finding a dashboard

    private func browse() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: LinkWire.serviceType, domain: nil), using: parameters)
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                if case .waiting = state { self?.hint = "Allow Local Network access in Settings." }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated {
                self?.candidates = results.map(\.endpoint)
                self?.connectToNextCandidate()
            }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// Goes round the dashboards it can see, because only one of them knows the code.
    private func connectToNextCandidate() {
        guard connection == nil, !candidates.isEmpty else { return }
        let endpoint = candidates[failures % candidates.count]
        var name = "dashboard"
        if case .service(let serviceName, _, _, _) = endpoint { name = serviceName }

        let attempt = NWConnection(to: endpoint, using: LinkWire.parameters(code: code))
        connection = attempt
        status = .connecting(name)
        attempt.stateUpdateHandler = { [weak self, weak attempt] state in
            MainActor.assumeIsolated {
                guard let self, let attempt, self.connection === attempt else { return }
                switch state {
                case .ready: self.connected(attempt, to: name)
                case .waiting, .failed: self.lost(attempt)
                default: break
                }
            }
        }
        attempt.start(queue: .main)

        Task {
            try? await Task.sleep(for: Self.connectTimeout)
            if self.connection === attempt, !self.linked { self.lost(attempt) }
        }
    }

    // MARK: Connection

    private func connected(_ connection: NWConnection, to name: String) {
        failures = 0
        hint = nil
        status = .linked(name)
        send(.hello(UIDevice.current.name))
        watchForClose(connection)
    }

    /// The dashboard never sends anything, so a finished read means it hung up.
    private func watchForClose(_ watched: NWConnection) {
        watched.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] _, _, finished, error in
            MainActor.assumeIsolated {
                if finished || error != nil {
                    self?.lost(watched)
                } else {
                    self?.watchForClose(watched)
                }
            }
        }
    }

    private func lost(_ dropped: NWConnection) {
        guard connection === dropped else { return }
        dropped.cancel()
        connection = nil
        failures += 1
        status = .looking
        if failures >= 2 { hint = "Can’t link. Check that the code matches the one on your dashboard." }
        Task {
            try? await Task.sleep(for: Self.retryDelay)
            if self.status == .looking { self.connectToNextCandidate() }
        }
    }
}
