import PoloData
import Testing

struct SessionFenceTests {
    let fence = SessionFence()

    @Test("Within the same session the write runs")
    func savesInSameSession() {
        let generation = fence.current()
        var written = false

        let saved = fence.save(ifStill: generation) { written = true }

        #expect(saved)
        #expect(written)
    }

    @Test("After sign-out a write from the old session is refused and never runs")
    func refusesAfterEndSession() {
        let generation = fence.current()
        fence.endSession()
        var written = false

        let saved = fence.save(ifStill: generation) { written = true }

        #expect(!saved)
        #expect(!written)
    }

    @Test("A refresh started after sign-out belongs to the new session")
    func newSessionSaves() {
        fence.endSession()
        let generation = fence.current()

        #expect(fence.save(ifStill: generation) {})
    }
}
