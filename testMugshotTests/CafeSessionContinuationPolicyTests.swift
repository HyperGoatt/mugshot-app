import Foundation
import Testing
@testable import testMugshot

struct CafeSessionContinuationPolicyTests {
    @Test func resumedAdditionalSipRestoresOnlyItsDurableSession() throws {
        let (record, draft) = fixture(ownerID: UUID())
        let suite = "CafeSessionContinuationPolicyTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = CafeSessionContinuationStore(defaults: defaults)
        try store.save(record)
        let restored = try #require(store.load(ownerUserID: record.ownerUserID))

        #expect(restored.activeAdditionalSipSession(for: draft, ownerUserID: record.ownerUserID) == record.session)
        #expect(restored.session.sipDraftIDs.contains(draft.id))
        #expect(restored.session.primaryVisitID == record.session.primaryVisitID)
    }

    @Test func exactGuestContinuationRemainsInGuestScope() {
        let (record, draft) = fixture(ownerID: nil)
        #expect(record.activeAdditionalSipSession(for: draft, ownerUserID: nil) == record.session)
        #expect(record.activeAdditionalSipSession(for: draft, ownerUserID: UUID()) == nil)
    }

    @Test func knownRemoteCafeAliasDoesNotBreakExactSessionIdentity() {
        let (record, original) = fixture(ownerID: UUID())
        var draft = original
        draft.cafe = Cafe(name: "Resolved cafe", remoteCafeId: record.cafe.id)
        #expect(record.activeAdditionalSipSession(for: draft, ownerUserID: record.ownerUserID) == record.session)
    }

    enum Mismatch: CaseIterable, Sendable {
        case activeOwner, recordOwner, sessionOwner, draftOwner, completedStage
        case activeDraft, sessionReference, referenceOwner, referenceCafe
        case sessionMembership, cafe, primaryRole, homeContext
    }

    @Test(arguments: Mismatch.allCases)
    func mismatchedOrCompletedContinuationNeverAttaches(_ mismatch: Mismatch) {
        var (record, draft) = fixture(ownerID: UUID())
        var activeOwner = record.ownerUserID
        switch mismatch {
        case .activeOwner: activeOwner = UUID()
        case .recordOwner: record.ownerUserID = UUID()
        case .sessionOwner: record.session.ownerUserID = UUID()
        case .draftOwner: draft.ownerUserID = UUID()
        case .completedStage: record.stage = .completion
        case .activeDraft: record.activeDraftID = UUID()
        case .sessionReference, .referenceOwner, .referenceCafe:
            let old = record.session.reference
            draft.cafeSessionReference = CafeSessionReference(
                id: mismatch == .sessionReference ? UUID() : old.id,
                ownerUserID: mismatch == .referenceOwner ? UUID() : old.ownerUserID,
                cafeID: mismatch == .referenceCafe ? UUID() : old.cafeID,
                startedAt: old.startedAt, visibility: old.visibility,
                primaryVisitID: old.primaryVisitID, returnIntention: old.returnIntention
            )
        case .sessionMembership: record.session.sipDraftIDs.removeAll { $0 == draft.id }
        case .cafe: draft.cafe = Cafe(name: "Unrelated cafe")
        case .primaryRole: draft.cafeSessionSipRole = .primary
        case .homeContext: draft.context = .home
        }

        #expect(record.activeAdditionalSipSession(for: draft, ownerUserID: activeOwner) == nil)
    }

    @Test func freshCentralAddCannotReviveAnOlderCompletion() {
        var (record, _) = fixture(ownerID: UUID())
        record.stage = .completion
        record.activeDraftID = nil
        let fresh = SipDraft(ownerUserID: record.ownerUserID, context: .cafe)
        #expect(record.activeAdditionalSipSession(for: fresh, ownerUserID: record.ownerUserID) == nil)
    }

    private func fixture(ownerID: UUID?) -> (CafeSessionContinuationRecord, SipDraft) {
        // The durable store's ISO8601 contract has whole-second precision.
        // Use one instant so strict round-trip equality tests content, not
        // intentionally discarded fractions from several Date.now defaults.
        let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        let cafe = Cafe(name: "Continuation cafe")
        var session = CafeSessionDraft(
            ownerUserID: ownerID, cafeID: cafe.id, startedAt: now, updatedAt: now,
            status: .complete, primaryVisitID: UUID(), primarySipDraftID: UUID(),
            experienceDraft: CafeExperienceDraft(updatedAt: now)
        )
        var draft = SipDraft.additionalSip(in: &session, cafe: cafe, ownerUserID: ownerID, now: now)
        draft.drinkName = "Second espresso"
        draft.v3Step = .publish
        let summary = SipCompletionSnapshot(
            drinkName: "First espresso", locationName: cafe.name, context: .cafe,
            score: 4, visibility: .private, usedTastingLens: false, hasPhoto: false,
            hasThought: false, hasPrivateNote: false, hasBrewDetails: false,
            isCafeSession: true, cafeRating: 4, nextMove: .notSureYet
        )
        return (CafeSessionContinuationRecord(
            ownerUserID: ownerID, session: session, cafe: cafe, summary: summary,
            stage: .activeAdditionalSip, activeDraftID: draft.id, updatedAt: now
        ), draft)
    }
}
