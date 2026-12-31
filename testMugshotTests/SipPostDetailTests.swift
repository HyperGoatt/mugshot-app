import Foundation
import Testing
@testable import testMugshot

struct SipPostDetailTests {
    @Test func originalWeightsMapToTheThreeApprovedArrows() {
        #expect(SipCriterionImportance.less.postArrow == "arrow.down")
        #expect(SipCriterionImportance.normal.postArrow == nil)
        #expect(SipCriterionImportance.more.postArrow == "arrow.up.right")
        #expect(SipCriterionImportance.most.postArrow == "arrow.up")
        #expect(SipDetailRatingItem(name: "Legacy", score: 4).importance == nil)
        #expect(SipDetailRatingItem(name: "Unknown", score: 5, weight: 1.9).importance == nil)
    }

    @Test func socialJournalUsesTheSavedOrderAndExcludesUnratedAndIrrelevantRows() {
        let items = SipDetailRatingItem.saved([
            .init(name: "Coffee presence", score: 5, weight: 1, sortOrder: 1),
            .init(name: "Texture", score: 5, sortOrder: 2, relevanceOverride: false),
            .init(name: "Milk integration", score: 5, weight: 1.5, sortOrder: 0),
            .init(name: "Temperature", score: 0, sortOrder: 3),
            .init(name: "Unusable", score: 6, sortOrder: 4),
            .init(name: "  ", score: 4, sortOrder: 5),
            .init(name: "Flavor balance", score: 4.5, sortOrder: 6)
        ])
        #expect(items.map(\.name) == ["Milk integration", "Coffee presence", "Flavor balance"])
        #expect(items.map(\.score) == [5, 5, 4.5])
        #expect(items.map(\.importance) == [.more, .normal, .normal])
    }

    @Test func hidingCafeScoreDoesNotDiscardAnIndependentlySharedNote() {
        let item = SipPostJournalEntry(
            side: .cafe, label: "Cafe", subject: "Sunday Cafe",
            score: nil, note: "Our old window seat.", ratings: [.init(name: "Service", score: 4.5)]
        )
        #expect(item?.note == "Our old window seat.")
        #expect(item?.score == nil)
        #expect(item?.ratings.isEmpty == true)
        #expect(SipPostJournalEntry(
            side: .cafe, label: "Cafe", subject: "Sunday Cafe",
            score: nil, note: "  ", ratings: [.init(name: "Service", score: 4.5)]
        ) == nil)
    }

    @Test func localLegacyJournalKeepsPrivateWritingAndActionsOffTheSharedPost() {
        let user = User(username: "author", location: "")
        let visit = Visit(
            cafeId: UUID(), userId: user.id, drinkType: .coffee, caption: "After the walk.",
            notes: "Save the corner seat for Mom.", context: .home, visibility: .private
        )
        let local = SipDetailPresentationAdapter.local(
            visit: visit, cafe: nil, user: user, comments: [], isCafeSaved: false
        )
        let journal = local.postReading(fromFeed: false)
        #expect(journal.entries.map(\.side) == [.sip])
        #expect(journal.entries.first?.note == visit.notes)
        #expect(journal.noteAudience == .owner)
        #expect(local.postReading(fromFeed: true).entries.isEmpty)
        #expect(local.content.sharePayload.publicCaption == visit.caption)
        #expect(local.capabilities.dockActions == [.edit])
        #expect(local.capabilities.menuActions.contains(.share))
        #expect(!local.capabilities.canComment)
        let stranger = SipDetailPresentationAdapter.local(
            visit: visit, cafe: nil, user: nil, comments: [], isCafeSaved: false
        )
        #expect(stranger.postReading(fromFeed: false).entries.isEmpty)
        #expect(!stranger.capabilities.menuActions.contains(.edit))
    }

    @Test func aDirectScoreAloneDoesNotCreateAnEmptyDisclosure() {
        #expect(SipPostJournalEntry(
            side: .sip, label: "Sip", subject: "Flat white", score: 4.9, note: nil, ratings: []
        ) == nil)
    }
}


extension SipPostDetailTests {
    private func presentation(
        sharingRating: Bool = true,
        noteAudience: VisitVisibility = .everyone,
        asOwner: Bool = false,
        redactedFeed: Bool = false,
        mismatchedReflection: Bool = false
    ) -> SipDetailPresentation {
        let id = UUID()
        let author = UUID()
        let row = SupabaseVisitRow(
            id: id, userId: author, cafeId: UUID(), drinkType: "Coffee",
            drinkTypeCustom: nil, drinkSubtype: "Flat white", caption: "Our window seat.",
            notes: nil, visibility: "everyone", ratings: [:],
            categoryScores: [
                SupabaseVisitCategoryScore(name: "Milk integration", score: 5, weight: 1.5),
                SupabaseVisitCategoryScore(name: "Coffee presence", score: 5, weight: 1),
                SupabaseVisitCategoryScore(name: "Flavor balance", score: 4.5, weight: 1)
            ],
            overallScore: 4.9, posterPhotoURL: nil, contextType: "Cafe",
            locationName: "Sunday Cafe", cityState: nil, brewMethod: nil, createdAt: "2026-07-21T12:00:00Z"
        )
        var reflection = V3VisitReflection(
            visitID: mismatchedReflection ? UUID() : id, sipScore: 4.9, contextScore: 4.7,
            contextCriteria: [
                .init(name: "Atmosphere", score: 5, sortOrder: 0),
                .init(name: "Comfort", score: 4.5, sortOrder: 2),
                .init(name: "Service", score: 4.5, sortOrder: 1)
            ],
            sipRawNote: "Silky.", contextRawNote: "We got our old window seat.",
            rawNoteVisibility: noteAudience, photoFallback: nil, homeMakeAgain: nil
        )
        reflection.shareContextRating = sharingRating
        let projection = redactedFeed ? RemoteVisitV3FeedProjection(
            visitID: id, mugshotScore: 4.9, photoFallbackValue: nil, sipScore: 4.9, contextScore: nil
        ) : nil
        let detail = RemoteVisitDetail(
            summary: .init(visit: row, cafe: nil, v3FeedProjection: projection),
            photos: [], comments: [], likeCount: 0, currentUserHasLiked: false,
            v3Reflection: reflection
        )
        return SipDetailPresentationAdapter.remote(
            detail: detail, currentUserID: asOwner ? author : UUID(),
            reactions: [], isCafeSaved: false, canRecommend: false,
            canRepeat: false, replyingToUsername: nil
        )
    }

    @Test func redactedProjectionOverridesStaleCafeScoresAndCriteria() {
        let post = presentation(redactedFeed: true)
        #expect(post.content.contextScore == nil)
        #expect(post.content.sharePayload.contextRating == nil)
        #expect(post.content.contextRatings.isEmpty)
        #expect(post.content.score == 4.9)
        #expect(post.postReading(fromFeed: true).entries.last?.note == "We got our old window seat.")
    }

    @Test func aLinkedMembersReflectionCannotAppearOnTheWrongOrder() {
        let post = presentation(mismatchedReflection: true)
        #expect(post.content.sharedRawNote == nil)
        #expect(post.content.sharePayload.contextRating == nil)
        #expect(post.postReading(fromFeed: true).entries.map(\.side) == [.sip])
        #expect(post.postReading(fromFeed: true).entries.first?.note == nil)
    }

    @Test func publicEntriesPairTheExactSavedValues() {
        let post = presentation()
        #expect(post.postReading(fromFeed: true).entries.map(\.score) == [4.9, 4.7])
        #expect(post.postReading(fromFeed: true).entries.map(\.note) == ["Silky.", "We got our old window seat."])
        #expect(post.postReading(fromFeed: true).entries.first?.ratings.map(\.importance) == [.more, .normal, .normal])
        #expect(post.postReading(fromFeed: true).entries.last?.ratings.map(\.name) == ["Atmosphere", "Service", "Comfort"])
        #expect(post.content.sharePayload.rating == 4.9)
        #expect(post.content.sharePayload.contextRating == 4.7)
    }

    @Test func narrowerAudienceLeavesNoWritingAndStillShowsRatings() {
        let post = presentation(noteAudience: .private)
        #expect(post.postReading(fromFeed: true).entries.count == 2)
        #expect(post.postReading(fromFeed: true).entries.allSatisfy { $0.note == nil && $0.ratings.count == 3 })
        let owner = presentation(noteAudience: .private, asOwner: true)
        #expect(owner.content.journalSections(isOwner: true).count == 2)
        #expect(owner.postReading(fromFeed: true).entries.allSatisfy { $0.note == nil })
        #expect(owner.postReading(fromFeed: false).entries.map(\.note) == ["Silky.", "We got our old window seat."])
        #expect(owner.postReading(fromFeed: false).noteAudience == .owner)
        #expect(post.postReading(fromFeed: false).entries.allSatisfy { $0.note == nil })
    }

    @Test func aWithheldCafeRatingDropsItsEvidenceAndBlendedScoreFromTheSharedPayload() {
        let post = presentation(sharingRating: false)
        #expect(post.content.contextScore == nil)
        #expect(post.content.contextRatings.isEmpty)
        #expect(post.content.sharePayload.rating == 4.9)
        #expect(post.content.score == 4.9)
        #expect(post.postReading(fromFeed: true).entries.last?.note == "We got our old window seat.")
        let withoutNotes = presentation(sharingRating: false, noteAudience: .private)
        #expect(withoutNotes.postReading(fromFeed: true).entries.map(\.side) == [.sip])
        let owner = presentation(sharingRating: false, asOwner: true)
        #expect(owner.content.contextScore == 4.7)
        #expect(owner.content.contextRatings.count == 3)
        #expect(owner.content.sharePayload.rating == 4.9)
        #expect(owner.content.sharePayload.contextRating == nil)
        #expect(owner.postReading(fromFeed: true).entries.last?.score == nil)
        #expect(owner.postReading(fromFeed: true).entries.last?.ratings.isEmpty == true)
        let personal = owner.postReading(fromFeed: false)
        #expect(personal.contextScore == 4.7)
        #expect(personal.contextScoreIsPrivate)
        #expect(personal.entries.last?.ratings.map(\.name) == ["Atmosphere", "Service", "Comfort"])
        #expect(personal.noteAudience == .everyone)
        #expect(owner.postReading(fromFeed: true).contextScore == nil)
        #expect(post.postReading(fromFeed: false).contextScore == nil)
    }
}
