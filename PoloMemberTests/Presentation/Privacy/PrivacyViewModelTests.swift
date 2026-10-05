import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMember

@MainActor
struct PrivacyViewModelTests {
    nonisolated static let policy = ConsentPolicy(version: 2, items: [
        .init(purpose: .accessControl, title: "Club access", summary: "", isRequired: true),
        .init(purpose: .clubUpdates, title: "Updates", summary: "", isRequired: false),
    ])

    nonisolated static func record(version: Int = 2, _ purposes: Set<ConsentPurpose> = [.accessControl]) -> ConsentRecord {
        ConsentRecord(version: version, grantedPurposes: purposes, recordedAt: Date(timeIntervalSince1970: 0))
    }

    /// Everything the view model sent or handed to the coordinator.
    final class Calls {
        var accepted: [Set<ConsentPurpose>] = []
        var consentChanged: [ConsentRecord] = []
        var accessWithdrawn = 0
        var accountDeleted = 0
        var policyChanged = 0
        var unauthorized = 0
        var exportsRemoved = 0
    }

    let calls = Calls()

    /// The server echoes the choice back as the new record.
    func makeViewModel(
        record: ConsentRecord? = record(),
        loadError: APIError? = nil,
        accept: @escaping PrivacyViewModel.Accept = { purposes, version throws(APIError) in record(version: version, purposes) },
        exportData: @escaping PrivacyViewModel.ExportData = { () throws(APIError) in Data() },
        writeExport: @escaping PrivacyViewModel.WriteExport = { _ in URL(filePath: "/tmp/export.json") },
        deleteAccount: @escaping PrivacyViewModel.DeleteAccount = { () throws(APIError) in }
    ) -> PrivacyViewModel {
        let calls = calls
        return PrivacyViewModel(
            load: { () throws(APIError) in
                if let loadError { throw loadError }
                return (Self.policy, record)
            },
            accept: { purposes, version throws(APIError) in
                calls.accepted.append(purposes)
                return try await accept(purposes, version)
            },
            exportData: exportData,
            writeExport: writeExport,
            removeExport: { calls.exportsRemoved += 1 },
            deleteAccount: deleteAccount,
            onConsentChanged: { calls.consentChanged.append($0) },
            onAccessWithdrawn: { calls.accessWithdrawn += 1 },
            onAccountDeleted: { calls.accountDeleted += 1 },
            onPolicyChanged: { calls.policyChanged += 1 },
            onUnauthorized: { calls.unauthorized += 1 }
        )
    }

    func loadedViewModel(
        record: ConsentRecord = record(),
        accept: @escaping PrivacyViewModel.Accept = { purposes, version throws(APIError) in record(version: version, purposes) },
        exportData: @escaping PrivacyViewModel.ExportData = { () throws(APIError) in Data() },
        writeExport: @escaping PrivacyViewModel.WriteExport = { _ in URL(filePath: "/tmp/export.json") },
        deleteAccount: @escaping PrivacyViewModel.DeleteAccount = { () throws(APIError) in }
    ) async -> PrivacyViewModel {
        let viewModel = makeViewModel(
            record: record, accept: accept, exportData: exportData, writeExport: writeExport, deleteAccount: deleteAccount
        )
        await viewModel.loadConsent()
        return viewModel
    }

    // MARK: - Loading

    @Test("The recorded consent and the optional purposes are shown")
    func showsRecordedConsent() async {
        let record = Self.record([.accessControl, .clubUpdates])
        let viewModel = await loadedViewModel(record: record)

        #expect(viewModel.phase == .loaded(Self.policy, record))
        #expect(viewModel.optionalItems.map(\.purpose) == [.clubUpdates])
        #expect(viewModel.isGranted(.clubUpdates))
    }

    @Test("A record of an older version, or none, sends the member to the consent screen", arguments: [
        Optional(record(version: 1)),
        nil,
    ])
    func outdatedRecordAsksAgain(record: ConsentRecord?) async {
        let viewModel = makeViewModel(record: record)

        await viewModel.loadConsent()

        #expect(calls.policyChanged == 1)
        #expect(viewModel.phase == .loading)
    }

    @Test("A failed load shows why", arguments: [(APIError.offline, PrivacyError.offline), (.decoding, .unavailable)])
    func loadFailure(error: APIError, expected: PrivacyError) async {
        let viewModel = makeViewModel(loadError: error)

        await viewModel.loadConsent()

        #expect(viewModel.phase == .failed(expected))
    }

    @Test("A rejected session on load signs the member out")
    func loadUnauthorized() async {
        let viewModel = makeViewModel(loadError: .unauthorized)

        await viewModel.loadConsent()

        #expect(calls.unauthorized == 1)
    }

    // MARK: - Optional purposes

    @Test("Turning an optional purpose on records it with the current version and hands the record on")
    func grantsOptionalPurpose() async {
        let viewModel = await loadedViewModel()

        await viewModel.setGranted(.clubUpdates, true)

        #expect(calls.accepted == [[.accessControl, .clubUpdates]])
        #expect(calls.consentChanged == [Self.record([.accessControl, .clubUpdates])])
        #expect(viewModel.isGranted(.clubUpdates))
        #expect(viewModel.operation == nil)
    }

    @Test("Turning an optional purpose off keeps club access")
    func withdrawsOptionalPurpose() async {
        let viewModel = await loadedViewModel(record: Self.record([.accessControl, .clubUpdates]))

        await viewModel.setGranted(.clubUpdates, false)

        #expect(calls.accepted == [[.accessControl]])
        #expect(!viewModel.isGranted(.clubUpdates))
        #expect(calls.accessWithdrawn == 0)
    }

    @Test("A failed save leaves the toggle as it was and says why")
    func failedSaveKeepsConsent() async {
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in throw .offline })

        await viewModel.setGranted(.clubUpdates, true)

        #expect(!viewModel.isGranted(.clubUpdates))
        #expect(viewModel.actionError == .offline)
        #expect(calls.consentChanged.isEmpty)
    }

    @Test("A policy published while the screen is open sends the member to review it")
    func conflictAsksAgain() async {
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in throw .conflict })

        await viewModel.setGranted(.clubUpdates, true)

        #expect(calls.policyChanged == 1)
        #expect(viewModel.actionError == nil)
    }

    @Test("A cancelled save isn't an error")
    func cancelledSave() async {
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in throw .cancelled })

        await viewModel.setGranted(.clubUpdates, true)

        #expect(viewModel.actionError == nil)
        #expect(viewModel.operation == nil)
    }

    // MARK: - Withdrawal

    @Test("Withdrawing club access drops only the required purposes and hands over to the coordinator")
    func withdrawsAccess() async {
        let viewModel = await loadedViewModel(record: Self.record([.accessControl, .clubUpdates]))

        await viewModel.withdrawAccess()

        #expect(calls.accepted == [[.clubUpdates]])
        #expect(calls.accessWithdrawn == 1)
        #expect(calls.consentChanged.isEmpty)
    }

    @Test("A withdrawal that didn't reach the club changes nothing")
    func failedWithdrawal() async {
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in throw .offline })

        await viewModel.withdrawAccess()

        #expect(calls.accessWithdrawn == 0)
        #expect(viewModel.actionError == .offline)
        #expect(viewModel.isGranted(.accessControl))
    }

    // MARK: - Export

    @Test("The export is written to a file that's offered for sharing")
    func exportsToFile() async {
        let document = Data(#"{"member":{}}"#.utf8)
        var written: [Data] = []
        let url = URL(filePath: "/tmp/PoloClub-data-2026-10-05.json")
        let viewModel = await loadedViewModel(
            exportData: { () throws(APIError) in document },
            writeExport: { data in
                written.append(data)
                return url
            }
        )

        await viewModel.exportData()

        #expect(written == [document])
        #expect(viewModel.exportFile == url)
        #expect(viewModel.operation == nil)
    }

    @Test("An export that couldn't be fetched or saved leaves nothing to share", arguments: [
        (APIError?.some(.offline), false, PrivacyError.offline),
        (nil, true, .exportNotSaved),
    ])
    func failedExport(fetchError: APIError?, writeFails: Bool, expected: PrivacyError) async {
        struct DiskFull: Error {}
        let viewModel = await loadedViewModel(
            exportData: { () throws(APIError) in
                if let fetchError { throw fetchError }
                return Data()
            },
            writeExport: { _ in
                if writeFails { throw DiskFull() }
                return URL(filePath: "/tmp/export.json")
            }
        )

        await viewModel.exportData()

        #expect(viewModel.exportFile == nil)
        #expect(viewModel.actionError == expected)
    }

    @Test("Closing the screen removes the export file")
    func discardsExport() async {
        let viewModel = await loadedViewModel()
        await viewModel.exportData()

        viewModel.discardExport()

        #expect(viewModel.exportFile == nil)
        #expect(calls.exportsRemoved == 1)
    }

    // MARK: - Deletion

    @Test("A deleted account hands over to the coordinator")
    func deletesAccount() async {
        let viewModel = await loadedViewModel()

        await viewModel.deleteAccount()

        #expect(calls.accountDeleted == 1)
    }

    @Test("A deletion that didn't reach the club keeps the member signed in")
    func failedDeletion() async {
        let viewModel = await loadedViewModel(deleteAccount: { () throws(APIError) in throw .offline })

        await viewModel.deleteAccount()

        #expect(calls.accountDeleted == 0)
        #expect(calls.unauthorized == 0)
        #expect(viewModel.actionError == .offline)
    }

    @Test("A rejected session during an action signs the member out")
    func actionUnauthorized() async {
        let viewModel = await loadedViewModel(deleteAccount: { () throws(APIError) in throw .unauthorized })

        await viewModel.deleteAccount()

        #expect(calls.unauthorized == 1)
        #expect(viewModel.actionError == nil)
    }

    // MARK: - One at a time

    @Test("While one request runs, other actions are ignored")
    func oneOperationAtATime() async {
        let gate = AsyncGate()
        var exports = 0
        let viewModel = await loadedViewModel(
            accept: { purposes, version throws(APIError) in
                await gate.wait()
                return Self.record(version: version, purposes)
            },
            exportData: { () throws(APIError) in
                exports += 1
                return Data()
            }
        )

        let saving = Task { await viewModel.setGranted(.clubUpdates, true) }
        while viewModel.operation == nil { await Task.yield() }
        await viewModel.exportData()
        await viewModel.deleteAccount()

        #expect(viewModel.operation == .savingConsent(.clubUpdates))
        await gate.open()
        await saving.value
        #expect(exports == 0)
        #expect(calls.accountDeleted == 0)
        #expect(viewModel.isGranted(.clubUpdates))
    }
}
