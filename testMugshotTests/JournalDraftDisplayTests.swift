import Foundation
import Testing
@testable import testMugshot

@MainActor
struct JournalDraftDisplayTests {
    @Test func localCopyRequiresTheSameDraftVisitAndCurrentOwner() {
        let owner = UUID()
        let other = UUID()
        let draft = SipDraft(ownerUserID: owner, drinkType: .coffee, drinkName: "Cortado")
        let visit = Visit(id: draft.id, cafeId: UUID(), userId: owner, drinkType: .coffee)
        func matches(_ copy: SipDraft, _ user: UUID?, _ row: Visit) -> Bool {
            JournalTabView.hasSavedVersion(
                of: copy, signedInID: nil, localUserID: user, visits: [row], entries: []
            )
        }

        #expect(matches(draft, owner, visit))
        #expect(!matches(draft, nil, visit))
        #expect(!matches(draft, other, visit))
        let another = SipDraft(ownerUserID: owner, drinkType: .coffee, drinkName: "Cortado")
        #expect(!matches(another, owner, visit))
        var foreignRow = visit
        foreignRow.userId = other
        #expect(!matches(draft, owner, foreignRow))
        var anonymous = draft
        anonymous.ownerUserID = nil
        #expect(!matches(anonymous, nil, visit))
    }

    @Test func localRowsCannotLabelTheSignedInJournal() {
        let owner = UUID()
        let draft = SipDraft(ownerUserID: owner)
        let visit = Visit(id: draft.id, cafeId: UUID(), userId: owner, drinkType: .coffee)
        #expect(!JournalTabView.hasSavedVersion(
            of: draft, signedInID: owner, localUserID: owner, visits: [visit], entries: []
        ))
    }

#if DEBUG
    @Test func accountMatchRequiresTheLoadedOwnerProjection() throws {
        let row = try #require(JournalHistoryFixture.entries().first)
        let owner = row.summary.visit.userId
        let other = UUID()
        let draft = SipDraft(id: row.id, ownerUserID: owner)
        func matches(_ copy: SipDraft, signedInID: UUID?) -> Bool {
            JournalTabView.hasSavedVersion(
                of: copy, signedInID: signedInID, localUserID: owner, visits: [], entries: [row]
            )
        }

        #expect(matches(draft, signedInID: owner))
        #expect(!matches(draft, signedInID: nil))
        #expect(!matches(draft, signedInID: other))
        #expect(!matches(SipDraft(id: row.id, ownerUserID: other), signedInID: other))
        #expect(!matches(SipDraft(ownerUserID: owner), signedInID: owner))
    }
#endif
}
