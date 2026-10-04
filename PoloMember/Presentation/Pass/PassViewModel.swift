import CoreGraphics
import Foundation
import Observation
import PoloData
import PoloDomain
import PoloSecurity

/// The member's pass: shows the cached pass straight away (offline included), refreshes it from the club,
/// and turns the credential into a QR code that changes every rotation window.
@Observable
final class PassViewModel {
    enum Phase: Equatable {
        case loading
        case ready(MemberPass)
        /// The club has no active pass for this member (e.g. it was revoked).
        case noActivePass
        case failed(PassLoadError)
    }

    enum Status: Equatable {
        case active
        case notYetValid
        case expired
    }

    typealias Refresh = () async throws(PassError) -> MemberPass?
    /// Signs `credential` for the window containing the date; `nil` when this device can't sign.
    typealias MakeCode = (_ credential: SignedCredential, _ date: Date) -> String?

    private(set) var phase: Phase
    /// The last refresh couldn't reach the club; the cached pass is still valid at the gate.
    private(set) var isOffline = false
    private(set) var isRefreshing = false
    private(set) var isInWallet = false
    private(set) var isAddingToWallet = false

    private let refreshPass: Refresh
    private let makeCode: MakeCode
    private let wallet: any WalletService
    private let window: RotationWindow
    private let onUnauthorized: () async -> Void
    private let qrGenerator = QRCodeGenerator()

    /// One code per window and credential: re-rendering the view every second must not re-sign or re-render the QR.
    @ObservationIgnored private var currentCode: (window: UInt64, credential: SignedCredential, payload: String?, image: CGImage?)?

    init(
        cached: MemberPass?,
        refresh: @escaping Refresh,
        makeCode: @escaping MakeCode,
        wallet: any WalletService,
        window: RotationWindow = RotationWindow(),
        onUnauthorized: @escaping () async -> Void
    ) {
        phase = cached.map(Phase.ready) ?? .loading
        refreshPass = refresh
        self.makeCode = makeCode
        self.wallet = wallet
        self.window = window
        self.onUnauthorized = onUnauthorized
        if let cached {
            isInWallet = wallet.contains(passId: cached.pass.id)
        }
    }

    var canAddToWallet: Bool {
        guard case .ready = phase else { return false }
        return wallet.isAvailable && !isInWallet
    }

    /// Offline or a server error keeps the pass on screen: it verifies at the gate without the club.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if case .failed = phase {
            phase = .loading
        }
        do {
            if let pass = try await refreshPass() {
                phase = .ready(pass)
                isInWallet = wallet.contains(passId: pass.pass.id)
            } else {
                phase = .noActivePass
            }
            isOffline = false
        } catch .api(.cancelled) {
            return
        } catch .api(.unauthorized) {
            await onUnauthorized()
        } catch {
            let failure = PassLoadError(error)
            if case .ready = phase {
                isOffline = failure == .offline
            } else {
                phase = .failed(failure)
            }
        }
    }

    func status(at date: Date) -> Status? {
        guard case .ready(let memberPass) = phase else { return nil }
        if date < memberPass.pass.validFrom { return .notYetValid }
        if date >= memberPass.pass.validUntil { return .expired }
        return .active
    }

    /// The QR payload for the window containing `date`; `nil` unless the pass is active.
    func qrPayload(at date: Date) -> String? {
        code(at: date)?.payload
    }

    func qrImage(at date: Date) -> CGImage? {
        code(at: date)?.image
    }

    /// Seconds until the QR changes, in `(0, window length]`.
    func secondsRemaining(at date: Date) -> TimeInterval {
        window.secondsRemaining(at: date)
    }

    var windowLength: TimeInterval {
        window.length
    }

    func addToWallet() async {
        guard canAddToWallet, !isAddingToWallet, case .ready(let memberPass) = phase else { return }
        isAddingToWallet = true
        defer { isAddingToWallet = false }
        await wallet.add(memberPass)
        isInWallet = wallet.contains(passId: memberPass.pass.id)
    }

    private func code(at date: Date) -> (payload: String?, image: CGImage?)? {
        guard case .ready(let memberPass) = phase, status(at: date) == .active else { return nil }
        let index = window.index(at: date)
        if let currentCode, currentCode.window == index, currentCode.credential == memberPass.credential {
            return (currentCode.payload, currentCode.image)
        }
        let payload = makeCode(memberPass.credential, date)
        let image = payload.flatMap { qrGenerator.cgImage(for: $0) }
        currentCode = (index, memberPass.credential, payload, image)
        return (payload, image)
    }
}

enum PassLoadError: Error, Equatable, LocalizedError {
    case offline
    case unavailable

    init(_ error: PassError) {
        self = error == .api(.offline) ? .offline : .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No connection. Your pass needs the club once to be set up on this phone — try again when you're online."
        case .unavailable: "Your pass couldn't be loaded. Try again in a moment."
        }
    }
}
