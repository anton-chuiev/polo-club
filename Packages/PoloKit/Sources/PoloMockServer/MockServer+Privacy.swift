import Foundation
import PoloData
import PoloDomain

/// POPIA routes: consent history, withdrawal of club access, data export and account deletion.
extension MockServer {
    // MARK: - Consent

    func consent(memberId: UUID) -> MockResponse {
        guard let record = consents[memberId]?.last else {
            return .error(status: 404, code: "consent_not_found", message: "No consent recorded yet.")
        }
        return .encoding(ConsentRecordDTO(record))
    }

    /// Records any choice for the current version. Leaving out a required purpose withdraws club access;
    /// granting it again replaces the pass that withdrawal revoked.
    func acceptConsent(_ request: MockRequest, memberId: UUID) -> MockResponse {
        guard let body = decode(ConsentAcceptRequestDTO.self, from: request),
              let purposes = try? body.purposes()
        else { return .badRequest }
        guard body.version == consentPolicy.version else {
            return .error(status: 409, code: "consent_version_outdated", message: "The consent policy has changed.")
        }
        let record = ConsentRecord(version: body.version, grantedPurposes: purposes, recordedAt: now())
        consents[memberId, default: []].append(record)
        if consentPolicy.requiredPurposes.isSubset(of: purposes) {
            restoreAccess(of: memberId)
        } else {
            withdrawAccess(of: memberId)
        }
        return .encoding(ConsentRecordDTO(record))
    }

    // MARK: - Account

    /// Everything held about the member, pretty-printed for a person to read.
    func exportData(memberId: UUID) -> MockResponse {
        guard let member = members[memberId] else { return .unauthorized }
        let revoked = Set(revocations.map(\.passId))
        let ownPasses = passes.filter { $0.memberId == memberId }
        let ownPassIds = Set(ownPasses.map(\.id))
        let passDTOs = ownPasses.map {
            DataExportDTO.PassDTO(id: $0.id, validFrom: $0.validFrom, validUntil: $0.validUntil, revoked: revoked.contains($0.id))
        }
        let guestDTOs = sponsorships.filter { $0.sponsorId == memberId }.map {
            DataExportDTO.GuestDTO(
                id: $0.sponsorship.id,
                guestName: $0.sponsorship.guestName,
                visitDate: ClubDay.string(from: $0.sponsorship.visitDate),
                cancelled: $0.isCancelled
            )
        }
        let scans = storedScanEvents.filter { $0.passId.map(ownPassIds.contains) == true }
        let export = DataExportDTO(
            exportedAt: now(),
            member: DataExportDTO.MemberDTO(
                id: member.id,
                fullName: member.fullName,
                tier: member.tier.rawValue,
                phone: phones.first { $0.value == memberId }?.key
            ),
            consents: (consents[memberId] ?? []).map { ConsentRecordDTO($0) },
            passes: passDTOs,
            guests: guestDTOs,
            gateScans: scans.map { ScanEventDTO($0) }
        )
        guard let body = try? Self.exportEncoder.encode(export) else {
            return .error(status: 500, code: "encoding_failed", message: "The export couldn't be created.")
        }
        return MockResponse(status: 200, headers: ["Content-Type": "application/json"], body: body)
    }

    /// Erases the member's personal data. Their passes are revoked first, so offline gates deny them after a sync;
    /// gate scans stay — they hold only a pass id, the gate and the time.
    func deleteAccount(memberId: UUID) -> MockResponse {
        withdrawAccess(of: memberId)
        passesRevokedByWithdrawal[memberId] = nil
        consents[memberId] = nil
        sponsorships.removeAll { $0.sponsorId == memberId }
        for (phone, id) in phones where id == memberId {
            phones[phone] = nil
            otpRequested.remove(phone)
        }
        // Last: from here on the member's tokens get 401.
        members[memberId] = nil
        return .noContent
    }

    // MARK: - Access

    /// Revokes the active pass and every guest pass whose visit day hasn't ended.
    private func withdrawAccess(of memberId: UUID) {
        let revoked = Set(revocations.map(\.passId))
        if let pass = passes.first(where: { $0.memberId == memberId && $0.kind == .member && !revoked.contains($0.id) }) {
            revoke(passId: pass.id)
            passesRevokedByWithdrawal[memberId] = pass
        }
        let now = now()
        for index in sponsorships.indices {
            let record = sponsorships[index]
            guard record.sponsorId == memberId, !record.isCancelled, record.sponsorship.pass.validUntil > now else { continue }
            sponsorships[index].isCancelled = true
            revoke(passId: record.sponsorship.pass.id)
        }
    }

    /// A fresh pass id: the revoked one stays revoked at every gate.
    private func restoreAccess(of memberId: UUID) {
        guard let old = passesRevokedByWithdrawal.removeValue(forKey: memberId) else { return }
        passes.append(Pass(id: UUID(), memberId: memberId, kind: .member, validFrom: old.validFrom, validUntil: old.validUntil))
    }

    private static let exportEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()
}

/// The export document. Server-side only: the app passes it to the member without parsing it.
struct DataExportDTO: Encodable {
    struct MemberDTO: Encodable {
        let id: UUID
        let fullName: String
        let tier: String
        let phone: String?
    }

    struct PassDTO: Encodable {
        let id: UUID
        let validFrom: Date
        let validUntil: Date
        let revoked: Bool
    }

    struct GuestDTO: Encodable {
        let id: UUID
        let guestName: String
        /// `yyyy-MM-dd`, club time.
        let visitDate: String
        let cancelled: Bool
    }

    let exportedAt: Date
    let member: MemberDTO
    let consents: [ConsentRecordDTO]
    let passes: [PassDTO]
    let guests: [GuestDTO]
    let gateScans: [ScanEventDTO]
}
