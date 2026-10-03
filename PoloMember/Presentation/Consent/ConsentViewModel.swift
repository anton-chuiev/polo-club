import Foundation
import Observation
import PoloData
import PoloDomain

/// POPIA consent: shows the current policy and records the member's choice per purpose.
/// Nothing is pre-ticked — every purpose, required ones included, needs an explicit "yes".
@Observable
final class ConsentViewModel {
    enum Phase: Equatable {
        case loading
        case loaded(ConsentPolicy)
        case failed(ConsentError)
    }

    typealias Load = () async throws(APIError) -> (policy: ConsentPolicy, record: ConsentRecord?)
    typealias Accept = (_ purposes: Set<ConsentPurpose>, _ version: Int) async throws(APIError) -> ConsentRecord

    private(set) var phase = Phase.loading
    private(set) var granted: Set<ConsentPurpose> = []
    private(set) var isSaving = false
    /// Why the last "Agree" didn't go through; the policy stays on screen.
    private(set) var saveError: ConsentError?

    private let load: Load
    private let accept: Accept
    private let onAccepted: (ConsentRecord) async -> Void
    private let onUnauthorized: () async -> Void

    init(
        load: @escaping Load,
        accept: @escaping Accept,
        onAccepted: @escaping (ConsentRecord) async -> Void,
        onUnauthorized: @escaping () async -> Void
    ) {
        self.load = load
        self.accept = accept
        self.onAccepted = onAccepted
        self.onUnauthorized = onUnauthorized
    }

    var canAccept: Bool {
        guard case .loaded(let policy) = phase, !isSaving else { return false }
        return policy.requiredPurposes.isSubset(of: granted)
    }

    func setGranted(_ purpose: ConsentPurpose, _ isGranted: Bool) {
        if isGranted {
            granted.insert(purpose)
        } else {
            granted.remove(purpose)
        }
    }

    /// A member who already agreed to the current version (e.g. on another device) goes straight on.
    func loadPolicy() async {
        phase = .loading
        do {
            let (policy, record) = try await load()
            if let record, policy.isSatisfied(by: record) {
                await onAccepted(record)
            } else {
                phase = .loaded(policy)
            }
        } catch .cancelled {
            return
        } catch .unauthorized {
            await onUnauthorized()
        } catch {
            phase = .failed(ConsentError(error))
        }
    }

    func agree() async {
        guard canAccept, case .loaded(let policy) = phase else { return }
        isSaving = true
        defer { isSaving = false }
        saveError = nil
        let purposes = granted.intersection(policy.items.map(\.purpose))
        do {
            let record = try await accept(purposes, policy.version)
            await onAccepted(record)
        } catch .conflict {
            // The policy changed while the member was reading it: show the new one, with nothing ticked.
            saveError = .policyChanged
            granted = []
            await loadPolicy()
        } catch .cancelled {
            return
        } catch .unauthorized {
            await onUnauthorized()
        } catch {
            saveError = ConsentError(error)
        }
    }
}

enum ConsentError: Error, Equatable, LocalizedError {
    case offline
    case unavailable
    case policyChanged

    init(_ error: APIError) {
        self = error == .offline ? .offline : .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No connection. Your consent needs to reach the club, so try again when you're online."
        case .unavailable: "The club server isn't responding. Try again in a moment."
        case .policyChanged: "The privacy notice was just updated. Please review it again."
        }
    }
}
