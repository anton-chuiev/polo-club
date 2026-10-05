import Foundation
import Observation
import PoloData
import PoloDomain

/// The member's POPIA rights in one place: what they agreed to, changing optional purposes, withdrawing club access,
/// a copy of their data and deleting the account. Everything here needs the server; nothing changes locally offline.
@Observable
final class PrivacyViewModel {
    enum Phase: Equatable {
        case loading
        case loaded(ConsentPolicy, ConsentRecord)
        case failed(PrivacyError)
    }

    /// One request at a time: the screen disables every action while one is running.
    enum Operation: Equatable {
        case savingConsent(ConsentPurpose)
        case exporting
        case withdrawing
        case deleting
    }

    typealias Load = () async throws(APIError) -> (policy: ConsentPolicy, record: ConsentRecord?)
    typealias Accept = (_ purposes: Set<ConsentPurpose>, _ version: Int) async throws(APIError) -> ConsentRecord
    typealias ExportData = () async throws(APIError) -> Data
    typealias DeleteAccount = () async throws(APIError) -> Void
    /// Writes the export somewhere `ShareLink` can read it.
    typealias WriteExport = (Data) throws -> URL

    private(set) var phase = Phase.loading
    private(set) var operation: Operation?
    /// Why the last action failed; shown as an alert, nothing changed.
    private(set) var actionError: PrivacyError?
    /// The prepared export, ready to share.
    private(set) var exportFile: URL?

    /// Drives the alert; dismissing it forgets the error.
    var isShowingActionError: Bool {
        get { actionError != nil }
        set { if !newValue { actionError = nil } }
    }

    private let load: Load
    private let accept: Accept
    private let fetchExport: ExportData
    private let writeExport: WriteExport
    private let removeExport: () -> Void
    private let deleteAccountRequest: DeleteAccount
    private let onConsentChanged: (ConsentRecord) async -> Void
    private let onAccessWithdrawn: () async -> Void
    private let onAccountDeleted: () async -> Void
    private let onPolicyChanged: () async -> Void
    private let onUnauthorized: () async -> Void

    init(
        load: @escaping Load,
        accept: @escaping Accept,
        exportData: @escaping ExportData,
        writeExport: @escaping WriteExport,
        removeExport: @escaping () -> Void,
        deleteAccount: @escaping DeleteAccount,
        onConsentChanged: @escaping (ConsentRecord) async -> Void,
        onAccessWithdrawn: @escaping () async -> Void,
        onAccountDeleted: @escaping () async -> Void,
        onPolicyChanged: @escaping () async -> Void,
        onUnauthorized: @escaping () async -> Void
    ) {
        self.load = load
        self.accept = accept
        fetchExport = exportData
        self.writeExport = writeExport
        self.removeExport = removeExport
        deleteAccountRequest = deleteAccount
        self.onConsentChanged = onConsentChanged
        self.onAccessWithdrawn = onAccessWithdrawn
        self.onAccountDeleted = onAccountDeleted
        self.onPolicyChanged = onPolicyChanged
        self.onUnauthorized = onUnauthorized
    }

    var optionalItems: [ConsentPolicy.Item] {
        guard case .loaded(let policy, _) = phase else { return [] }
        return policy.items.filter { !$0.isRequired }
    }

    func isGranted(_ purpose: ConsentPurpose) -> Bool {
        guard case .loaded(_, let record) = phase else { return false }
        return record.grantedPurposes.contains(purpose)
    }

    // MARK: - Loading

    /// A record that no longer satisfies the current policy means the member has to agree again first.
    func loadConsent() async {
        phase = .loading
        do {
            let (policy, record) = try await load()
            guard let record, policy.isSatisfied(by: record) else {
                await onPolicyChanged()
                return
            }
            phase = .loaded(policy, record)
        } catch .cancelled {
            return
        } catch .unauthorized {
            await onUnauthorized()
        } catch {
            phase = .failed(PrivacyError(error))
        }
    }

    // MARK: - Consent

    /// Saved right away; the toggle follows the recorded consent, so a failure leaves it as it was.
    func setGranted(_ purpose: ConsentPurpose, _ isGranted: Bool) async {
        guard operation == nil, case .loaded(let policy, let record) = phase else { return }
        var purposes = record.grantedPurposes
        if isGranted {
            purposes.insert(purpose)
        } else {
            purposes.remove(purpose)
        }
        await run(.savingConsent(purpose)) { () throws(APIError) in
            let updated = try await accept(purposes, policy.version)
            phase = .loaded(policy, updated)
            await onConsentChanged(updated)
        }
    }

    /// Keeps the optional purposes; the server revokes the pass and upcoming guest passes.
    func withdrawAccess() async {
        guard operation == nil, case .loaded(let policy, let record) = phase else { return }
        let purposes = record.grantedPurposes.subtracting(policy.requiredPurposes)
        await run(.withdrawing) { () throws(APIError) in
            _ = try await accept(purposes, policy.version)
            await onAccessWithdrawn()
        }
    }

    // MARK: - Data

    func exportData() async {
        guard operation == nil else { return }
        await run(.exporting) { () throws(APIError) in
            let data = try await fetchExport()
            do {
                exportFile = try writeExport(data)
            } catch {
                actionError = .exportNotSaved
            }
        }
    }

    /// The screen closed: the file holds personal data, so it doesn't stay behind.
    func discardExport() {
        exportFile = nil
        removeExport()
    }

    func deleteAccount() async {
        guard operation == nil else { return }
        await run(.deleting) { () throws(APIError) in
            try await deleteAccountRequest()
            await onAccountDeleted()
        }
    }

    // MARK: - Helpers

    private func run(_ operation: Operation, _ body: () async throws(APIError) -> Void) async {
        self.operation = operation
        defer { self.operation = nil }
        actionError = nil
        do {
            try await body()
        } catch .conflict {
            // The policy changed while the screen was open: the member reviews the new one first.
            await onPolicyChanged()
        } catch .cancelled {
            return
        } catch .unauthorized {
            await onUnauthorized()
        } catch {
            actionError = PrivacyError(error)
        }
    }
}

enum PrivacyError: Error, Equatable, LocalizedError {
    case offline
    case unavailable
    case exportNotSaved

    init(_ error: APIError) {
        self = error == .offline ? .offline : .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No connection. Privacy changes go straight to the club, so try again when you're online."
        case .unavailable: "The club server isn't responding. Try again in a moment."
        case .exportNotSaved: "Your data arrived but couldn't be saved on this phone. Try again."
        }
    }
}
