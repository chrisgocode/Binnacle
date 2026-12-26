import Foundation
import Network
import Testing

@testable import Binnacle

@MainActor @Suite(.serialized) struct LinkTests {
    @Test func matchingCodeDeliversFixes() async {
        let host = LinkHost()
        let sender = LinkSender()
        var received: [Fix] = []
        host.onMessage = { if case .fix(let fix) = $0 { received.append(fix) } }
        host.start(code: "TESTAAAA")
        #expect(await until(5) { host.running })
        sender.start(code: "test aaaa", direct: .hostPort(host: "127.0.0.1", port: .init(rawValue: host.port!)!))
        #expect(await until(12) { sender.linked && host.peer != nil })
        sender.send(.fix(fix(origin, speed: 13, course: 45)))
        #expect(await until(3) { received.first?.speed == 13 })
        sender.stop()
        #expect(await until(4) { host.peer == nil })
        host.stop()
    }

    @Test func wrongCodeNeverLinks() async {
        let host = LinkHost()
        let sender = LinkSender()
        host.start(code: "TESTAAAA")
        #expect(await until(5) { host.running })
        sender.start(code: "TESTBBBB", direct: .hostPort(host: "127.0.0.1", port: .init(rawValue: host.port!)!))
        #expect(await until(6) { sender.linked } == false)
        #expect(host.peer == nil)
        sender.stop()
        host.stop()
    }
}
