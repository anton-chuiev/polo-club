import Foundation
import PoloData
import PoloDesign
import Testing
@testable import PoloGuard

@MainActor
struct SyncBannerContentTests {
    func content(_ outcome: SyncReport.Outcome, pending: Int?) -> SyncBannerContent {
        SyncBannerContent(.init(outcome: outcome, pendingCount: pending, reportedAt: Demo.now))
    }

    @Test("A completed run with nothing pending reads as synced, with the time")
    func synced() {
        let banner = content(.completed, pending: 0)

        #expect(banner.chip == .allowed)
        #expect(banner.message.hasSuffix(Demo.now.formatted(date: .omitted, time: .shortened)))
    }

    @Test("Scans recorded during a completed run still show as waiting")
    func completedWithPending() {
        let banner = content(.completed, pending: 1)

        #expect(banner.chip == .pending)
        #expect(banner.message == "1 scan waiting to upload.")
    }

    @Test("Offline reads as a normal state with the pending count")
    func offline() {
        let banner = content(.offline, pending: 3)

        #expect(banner.chip == .offline)
        #expect(banner.chipTitle == "Offline · 3 pending")
        #expect(banner.message.hasPrefix("Scanning works offline."))
    }

    @Test("A failed run says it will retry", arguments: [SyncReport.Outcome.failed(.server(status: 500, code: nil)), .storageFailed])
    func failed(outcome: SyncReport.Outcome) {
        let banner = content(outcome, pending: 2)

        #expect(banner.chipTitle == "Sync failed")
        #expect(banner.message == "2 scans waiting to upload. Retrying automatically.")
    }

    @Test("Without a pending count the banner still states the outcome")
    func unknownCount() {
        #expect(content(.offline, pending: nil).chipTitle == "Offline")
        #expect(content(.failed(.decoding), pending: nil).message == "Retrying automatically.")
    }
}
