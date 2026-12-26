import Testing

@testable import Binnacle

@MainActor struct FrameLoopTests {
    @Test func slowsDownOnlyWhenItHelps() {
        #expect(FrameLoop.rate(for: .smooth, strained: false) == 60)
        #expect(FrameLoop.rate(for: .smooth, strained: true) == 30)
        #expect(FrameLoop.rate(for: .gentle, strained: true) == 30)
        #expect(FrameLoop.rate(for: .idle, strained: false) == 10)
    }
}
