import Foundation
import Testing
import Supabase
@testable import testMugshot

@MainActor
struct LinkedOrderIntentTests {
    private let owner = UUID(), cafeID = UUID(), source = UUID(), token = UUID()

    private func newDraft() -> SipDraft {
        var draft = SipDraft(ownerUserID: owner, cafe: Cafe(name: "Little Oak", remoteCafeId: cafeID),
                             visibility: .friends)
        draft.linkedOrderIntent = LinkedOrderIntent(
            draft: draft, ownerID: owner, action: .join(invitationID: token, sourceID: source, firstName: "Jules")
        )
        return draft
    }

    @Test func invitationDoesNotPopulateEitherJournalAndRemainsBoundToItsOwnerAndCafe() throws {
        var draft = newDraft()
        let plan = try #require(draft.linkedOrderIntent)
        #expect(draft.rawNoteVisibility == .private)
        #expect(draft.privateNotes.isEmpty && draft.contextNotes.isEmpty && draft.socialCaption.isEmpty)
        #expect(draft.contextScore == nil)
        #expect(draft.overallScore == 0)
        draft.privateNotes = "Honey."
        draft.contextNotes = "Window."
        draft.shareCafeRating = false
        let restored = try JSONDecoder().decode(SipDraft.self, from: JSONEncoder().encode(draft))
        #expect(restored.linkedOrderIntent == plan)
        #expect(restored.shareContextRating == false)
        #expect(plan.matches(restored, viewerID: owner))
        #expect(!plan.matches(restored, viewerID: UUID()))
        draft.visibility = .everyone
        #expect(!plan.matches(draft, viewerID: owner))
        draft.visibility = .friends
        draft.cafe?.remoteCafeId = UUID()
        #expect(!plan.matches(draft, viewerID: owner))
        let invite = LinkedOrderInvitation(id: token, groupID: UUID(), sourceVisitID: source, senderID: UUID(),
                                           recipientID: owner, expiresAt: .now.addingTimeInterval(120))
        #expect(plan.accepts(invite, now: .now))
        #expect(!plan.accepts(invite, now: invite.expiresAt))
    }

    @Test func existingOrderMustBeOwnCompleteFriendsPostAtSameCafeOutsideAnyGroup() {
        func row(_ id: UUID, cafe: UUID, visibility: String = "friends",
                 state: String = "complete", secondary: Bool = false) -> SupabaseVisitRow {
            .init(id: UUID(), userId: id, cafeId: cafe, drinkType: "Coffee", drinkTypeCustom: nil,
                  drinkSubtype: "Flat white", caption: "Fresh!", notes: nil, visibility: visibility,
                  uploadState: state, ratings: [:], overallScore: 4.5, posterPhotoURL: nil, contextType: "Cafe",
                  locationName: "Little Oak", cityState: nil, brewMethod: nil, createdAt: "2026-07-21T12:00:00Z",
                  cafeSessionID: secondary ? UUID() : nil, cafeSessionRole: secondary ? "secondary" : nil)
        }
        let friend = row(UUID(), cafe: cafeID)
        func eligible(_ candidate: SupabaseVisitRow, grouped: Bool = false) -> Bool {
            LinkedOrderEligibility.candidate(candidate, for: friend, viewerID: owner, grouped: grouped)
        }
        #expect(eligible(row(owner, cafe: cafeID)))
        #expect(!eligible(row(UUID(), cafe: cafeID)))
        #expect(!eligible(row(owner, cafe: UUID())))
        #expect(!eligible(row(owner, cafe: cafeID, visibility: "private")))
        #expect(!eligible(row(owner, cafe: cafeID, visibility: "everyone")))
        #expect(!eligible(row(owner, cafe: cafeID, state: "pending")))
        #expect(!eligible(row(owner, cafe: cafeID, secondary: true)))
        #expect(!eligible(row(owner, cafe: cafeID), grouped: true))
    }

    @Test func pendingScreeningRetriesTheOriginalPostWhileADenialFinishesSeparately() async throws {
        let suite = "OrderScreening.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let store = PendingVisitSubmissionStore(defaults: defaults, baseDirectory: directory)
        let draft = newDraft()
        var record = try store.prepare(
            visitId: draft.id, userId: owner, cafe: draft.cafe, drinkType: .coffee, customDrinkType: nil,
            drinkSubtype: "Coffee", caption: "At Little Oak.", notes: nil, visibility: .friends, ratings: [:],
            ratingTemplate: RatingTemplate(), linkedOrderIntent: draft.linkedOrderIntent, images: [], posterPhotoIndex: 0
        )
        record.remoteFinalizedAt = .now
        let transport = PublicationTransport()
        transport.account = owner
        transport.rejection = "MS001"
        let links = LinkedOrderStore(transport: transport)
        await #expect(throws: PostgrestError.self) {
            try await SipPostPublicationSetupWorker.finishLinkedOrder(record, using: links)
        }
        #expect(record.needsLinkedOrderCompletion)
        transport.rejection = nil
        let retry = try await SipPostPublicationSetupWorker.finishLinkedOrder(record, using: links)
        #expect(retry == .linked)
        #expect(transport.attempts == [.accept(token, draft.id), .accept(token, draft.id)])

        transport.rejection = "42501"
        transport.switchOnError = true
        await #expect(throws: LinkedOrderError.self) {
            try await SipPostPublicationSetupWorker.finishLinkedOrder(record, using: links)
        }
        transport.account = owner
        transport.switchOnError = false
        let declined = try await SipPostPublicationSetupWorker.finishLinkedOrder(record, using: links)
        #expect(declined == .unavailable)
    }

    @Test func interruptedLinkReplaysExactOrderOnlyForOriginalAccountAndKeepsDurableReceipt() async throws {
        let suite = "LinkedOrderIntentTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let store = PendingVisitSubmissionStore(defaults: defaults, baseDirectory: directory)
        var draft = newDraft()
        let intent = try #require(draft.linkedOrderIntent)
        var submission = try store.prepare(
            visitId: draft.id, userId: owner, cafe: draft.cafe, drinkType: .coffee, customDrinkType: nil,
            drinkSubtype: "Coffee", caption: "Our table.", notes: nil, visibility: .friends, ratings: [:],
            ratingTemplate: RatingTemplate(), linkedOrderIntent: intent, images: [], posterPhotoIndex: 0
        )
        let transport = PublicationTransport()
        let links = LinkedOrderStore(transport: transport)
        #expect(!intent.canCommit(submission))
        #expect(submission.canResume(with: draft, authenticatedUserID: owner))
        draft.linkedOrderIntent = nil
        #expect(!submission.canResume(with: draft, authenticatedUserID: owner))
        submission.remoteFinalizedAt = .now
        try store.save(submission)
        let relaunched = PendingVisitSubmissionStore(defaults: defaults, baseDirectory: directory)
        var restored = try #require(relaunched.load(visitId: draft.id, userId: owner))
        #expect(!restored.isPostPublicationSetupComplete)
        #expect(intent.canCommit(restored))
        await #expect(throws: LinkedOrderError.self) {
            try await SipPostPublicationSetupWorker.finishLinkedOrder(restored, using: links)
        }
        #expect(transport.attempts.isEmpty)
        transport.account = owner
        await #expect(throws: URLError.self) {
            try await SipPostPublicationSetupWorker.finishLinkedOrder(restored, using: links)
        }
        restored.linkedOrderReceipt = try await SipPostPublicationSetupWorker.finishLinkedOrder(restored, using: links)
        #expect(restored.linkedOrderReceipt == .linked)
        #expect(transport.attempts == [.accept(token, draft.id), .accept(token, draft.id)])
        try relaunched.save(restored)
        try relaunched.save(submission)
        let final = try #require(relaunched.load(visitId: draft.id, userId: owner))
        #expect(final.isPostPublicationSetupComplete)
        #expect(!intent.canCommit(final))
    }
}

@MainActor
private final class PublicationTransport: LinkedOrderTransport {
    var account = UUID()
    var attempts: [LinkedOrderChange] = []
    var rejection: String?
    var switchOnError = false
    func matches(_ viewerID: UUID) -> Bool { viewerID == account }
    func read(_ ids: [UUID], viewerID: UUID) async throws -> LinkedOrderSnapshot { .init(groups: [], invitations: []) }
    func change(_ action: LinkedOrderChange, viewerID: UUID) async throws {
        attempts.append(action)
        if let rejection {
            if switchOnError { account = UUID() }
            throw PostgrestError(code: rejection, message: "Link not ready")
        }
        if attempts.count == 1 { throw URLError(.timedOut) }
    }
}
