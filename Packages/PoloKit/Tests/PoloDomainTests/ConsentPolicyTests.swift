import Foundation
import PoloDomain
import Testing

struct ConsentPolicyTests {
    let policy = ConsentPolicy(version: 2, items: [
        .init(purpose: .accessControl, title: "Access", summary: "", isRequired: true),
        .init(purpose: .photo, title: "Photo", summary: "", isRequired: false),
    ])

    func record(version: Int = 2, _ purposes: Set<ConsentPurpose>) -> ConsentRecord {
        ConsentRecord(version: version, grantedPurposes: purposes, recordedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("Agreeing to the current version with every required purpose satisfies the policy")
    func currentRecordWithRequiredPurposes() {
        #expect(policy.isSatisfied(by: record([.accessControl])))
        #expect(policy.isSatisfied(by: record([.accessControl, .photo])))
    }

    @Test("No record doesn't satisfy the policy")
    func missingRecord() {
        #expect(!policy.isSatisfied(by: nil))
    }

    @Test("A record of another version doesn't satisfy the policy", arguments: [1, 3])
    func otherVersion(version: Int) {
        #expect(!policy.isSatisfied(by: record(version: version, [.accessControl, .photo])))
    }

    @Test("A record missing a required purpose doesn't satisfy the policy")
    func missingRequiredPurpose() {
        #expect(!policy.isSatisfied(by: record([.photo])))
    }
}
