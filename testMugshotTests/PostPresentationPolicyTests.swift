import Foundation
import Testing
import UIKit
@testable import testMugshot

struct PostPresentationPolicyTests {
    @MainActor @Test func countsAgreeInVisibleAndSpokenLabels() {
        #expect(MugshotCount.publicList(followers: 4, cafes: 1) == "4 followers · 1 cafe")
        #expect(MugshotCount.publicList(followers: 1, cafes: 2) == "1 follower · 2 cafes")
        #expect(MugshotCount.publicList(followers: 0, cafes: 0) == "0 followers · 0 cafes")
        #expect(MugshotCount.sips(1) == "1 sip")
        #expect(MugshotCount.memories(1) == "1 memory")
        #expect(MugshotCount.memories(2) == "2 memories")
        #expect(MugshotCount.comments(0) == "0 comments")
        #expect(MugshotCount.comments(1) == "1 comment")
        #expect(MugshotCount.reactions(1) == "1 reaction")
        #expect(MugshotCount.reactions(2) == "2 reactions")
        #expect(MugshotCount.likes(1) == "1 like")
    }

    @MainActor @Test func attachmentDisclosureUsesTheApprovalsInTheDraft() {
        func attachment(_ audience: String, approved: Bool = true) -> HomeRecipePostAttachment {
            HomeRecipePostAttachment(versionID: UUID(), audience: audience, acknowledgesSharing: approved)
        }
        #expect(HomeRecipeAttachmentDisclosure(nil) == nil)
        #expect(HomeRecipeAttachmentDisclosure([]) == nil)
        #expect(HomeRecipeAttachmentDisclosure([attachment("friends")]) == .friends)
        #expect(HomeRecipeAttachmentDisclosure([attachment("everyone")]) == .everyone)
        #expect(HomeRecipeAttachmentDisclosure([attachment("everyone"), attachment("friends")]) == .unverified)
        #expect(HomeRecipeAttachmentDisclosure([attachment("everyone", approved: false)]) == .unverified)
        #expect(HomeRecipeAttachmentDisclosure([attachment("private")]) == .unverified)
    }

    @Test func supportedAspectRatiosRemainUnchangedAndExtremesClamp() {
        #expect(abs(MugshotPostAspectRatioPolicy.clamped(1) - 1) < 0.0001)
        #expect(abs(MugshotPostAspectRatioPolicy.clamped(1.5) - 1.5) < 0.0001)
        #expect(abs(MugshotPostAspectRatioPolicy.clamped(0.3) - 0.75) < 0.0001)
        #expect(abs(MugshotPostAspectRatioPolicy.clamped(3.2) - 1.91) < 0.0001)
        #expect(abs(MugshotPostAspectRatioPolicy.ratio(for: .zero) - 0.75) < 0.0001)
    }

    @Test func carouselAspectRatioAlwaysUsesTheFirstImage() {
        let sizes = [
            CGSize(width: 900, height: 1_200),
            CGSize(width: 1_200, height: 600),
            CGSize(width: 400, height: 1_200)
        ]

        #expect(abs(MugshotPostAspectRatioPolicy.carouselRatio(for: sizes) - 0.75) < 0.0001)
        #expect(abs(MugshotPostAspectRatioPolicy.carouselRatio(for: []) - 0.75) < 0.0001)
    }

    @Test func postLocationLineAddsOneCompactLocality() {
        #expect(
            MugshotPostLocationLine.displayName(
                name: "Uptown Coffee",
                locality: MugshotPostLocationLine.locality(from: "Pittsburgh, PA")
            ) == "Uptown Coffee | Pittsburgh, PA"
        )
        #expect(
            MugshotPostLocationLine.locality(
                from: "723 Washington Rd, Mt Lebanon, PA 15228"
            ) == "Mt Lebanon, PA"
        )
        #expect(
            MugshotPostLocationLine.locality(
                from: "Cannon St, 11, Charleston, SC"
            ) == "Charleston, SC"
        )
        #expect(MugshotPostLocationLine.locality(from: "11 Cannon St") == nil)
        #expect(
            MugshotPostLocationLine.displayName(name: "Home", locality: nil) == "Home"
        )
    }

    @Test func captionPolicyAcceptsOneThousandScalarsAndRejectsOneThousandOne() throws {
        let maximumASCII = String(repeating: "a", count: 1_000)
        let overLimitASCII = maximumASCII + "b"
        let maximumDecomposedUnicode = String(repeating: "e\u{301}", count: 500)
        let overLimitDecomposedUnicode = maximumDecomposedUnicode + "e\u{301}"

        #expect(try SipCaptionPolicy.validateAndNormalize("  \(maximumASCII)\n") == maximumASCII)
        #expect(try SipCaptionPolicy.validateAndNormalize(maximumDecomposedUnicode) == maximumDecomposedUnicode)
        #expect(
            SipCaptionPolicy.validationError(for: overLimitASCII)
                == .tooLong(maximum: 1_000)
        )
        #expect(
            SipCaptionPolicy.validationError(for: overLimitDecomposedUnicode)
                == .tooLong(maximum: 1_000)
        )
    }

    @Test func emptyAndWhitespaceCaptionsRemainInvalid() {
        #expect(SipCaptionPolicy.validationError(for: "") == .required)
        #expect(SipCaptionPolicy.validationError(for: " \n\t ") == .required)
    }

    @Test @MainActor func twoLineCaptionOnlyShowsMoreWhenActuallyTruncated() {
        let font = UIFont.systemFont(ofSize: 15)
        let short = MugshotCaptionTruncation.truncatedText(
            "Bright, balanced, and worth another visit.",
            width: 320,
            font: font
        )
        let longCaption = String(
            repeating: "Bright citrus, silky texture, and a finish worth remembering. ",
            count: 12
        )
        let long = MugshotCaptionTruncation.truncatedText(
            longCaption,
            width: 320,
            font: font
        )

        #expect(short == nil)
        #expect(long?.hasSuffix(MugshotCaptionTruncation.suffix) == true)
        #expect(long != longCaption)
    }

    @Test func localAndRemoteRoutesKeepTheTappedUUIDAfterFeedReordering() {
        let amandaID = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!
        let joeID = UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!
        var remoteFeed = [makeRemoteVisit(id: amandaID), makeRemoteVisit(id: joeID)]
        let tappedRemoteRoute = FeedPostRoute.remote(remoteFeed[0])
        remoteFeed.reverse()

        let localAmanda = Visit(
            id: amandaID,
            cafeId: UUID(),
            userId: UUID(),
            drinkType: .coffee,
            caption: "Amanda caption"
        )
        let localJoe = Visit(
            id: joeID,
            cafeId: UUID(),
            userId: UUID(),
            drinkType: .coffee,
            caption: "Joe caption"
        )
        var localFeed = [localAmanda, localJoe]
        let tappedLocalRoute = FeedPostRoute.local(localFeed[0])
        localFeed.reverse()

        #expect(tappedRemoteRoute.visitID == amandaID)
        #expect(tappedLocalRoute.visitID == amandaID)
        #expect(remoteFeed.first?.id == joeID)
        #expect(localFeed.first?.id == joeID)
        #expect(tappedRemoteRoute.id != tappedLocalRoute.id)
    }

    @MainActor @Test func additionalSipDistinguishesTheVisitAudienceFromItsOwnChoice() {
        let owner = UUID()
        let cafe = Cafe(name: "Maple")
        var visit = CafeSessionDraft(
            ownerUserID: owner, cafeID: cafe.id, status: .complete, visibility: .everyone,
            primaryVisitID: UUID(), primarySipDraftID: UUID()
        )
        var draft = SipDraft.additionalSip(in: &visit, cafe: cafe, ownerUserID: owner)
        draft.visibility = .private
        #expect(CafeVisitAudienceDisclosure(draft: draft, signedInID: nil) == nil)
        for audience in VisitVisibility.allCases {
            draft.visibility = audience
            let disclosure = CafeVisitAudienceDisclosure(draft: draft, signedInID: owner)
            #expect(disclosure?.previousAudience == .everyone)
        }
        let other = CafeVisitAudienceDisclosure(draft: draft, signedInID: UUID())
        #expect(other != nil && other?.previousAudience == nil)

        // Recovery can rebuild the reference from the sip's requested audience.
        // It has no primary visit ID and cannot vouch for the original audience.
        visit.primaryVisitID = nil
        draft.cafeSessionReference = visit.reference
        let restored = CafeVisitAudienceDisclosure(draft: draft, signedInID: owner)
        #expect(restored != nil && restored?.previousAudience == nil)
        draft.cafeSessionSipRole = .primary
        #expect(CafeVisitAudienceDisclosure(draft: draft, signedInID: owner) == nil)
        draft.context = .elsewhere
        #expect(CafeVisitAudienceDisclosure(draft: draft, signedInID: owner) == nil)
    }

    @MainActor @Test func remoteReceiptRequiresTheSameVisitAndSignedInOwner() {
        let id = UUID()
        let row = makeRemoteVisit(id: id, visibility: "private")
        let owner = row.visit.userId
        let local = Visit(id: id, cafeId: UUID(), userId: owner, drinkType: .coffee)
        func read(_ visitID: UUID, _ userID: UUID?, _ visit: RemoteVisitSummary?) -> VisitVisibility? {
            MugshotShareHubView.savedAudience(
                visitID: visitID, isRemote: true, signedInID: userID, localUserID: owner,
                remote: visit, local: local
            )
        }

        #expect(read(id, owner, row) == .private)
        #expect(read(id, nil, row) == nil)
        #expect(read(id, UUID(), row) == nil)
        #expect(read(UUID(), owner, row) == nil)
        #expect(read(id, owner, nil) == nil)
        for (value, expected) in [("Friends", VisitVisibility.friends), ("everyone", .everyone)] {
            let visit = makeRemoteVisit(id: id, visibility: value)
            #expect(read(id, visit.visit.userId, visit) == expected)
        }
        let unknown = makeRemoteVisit(id: id, visibility: "unexpected")
        #expect(read(id, unknown.visit.userId, unknown) == nil)
    }

    @MainActor @Test func localReceiptNeedsTheActiveLocalAccountAndItsVisit() {
        let id = UUID()
        let owner = UUID()
        var local = Visit(id: id, cafeId: UUID(), userId: owner, drinkType: .coffee)
        local.visibility = .friends
        func read(_ visitID: UUID, _ localID: UUID?, _ signedInID: UUID? = nil) -> VisitVisibility? {
            MugshotShareHubView.savedAudience(
                visitID: visitID, isRemote: false, signedInID: signedInID, localUserID: localID,
                remote: nil, local: local
            )
        }

        #expect(read(id, owner) == .friends)
        #expect(read(id, nil) == nil)
        #expect(read(id, UUID()) == nil)
        #expect(read(UUID(), owner) == nil)
        #expect(read(id, owner, UUID()) == nil)
    }

    private func makeRemoteVisit(id: UUID, visibility: String = "friends") -> RemoteVisitSummary {
        RemoteVisitSummary(
            visit: SupabaseVisitRow(
                id: id,
                userId: UUID(),
                cafeId: nil,
                drinkType: "Coffee",
                drinkTypeCustom: nil,
                drinkSubtype: "Latte",
                caption: "Route contract",
                notes: nil,
                visibility: visibility,
                ratings: ["Taste": 4],
                overallScore: 4,
                posterPhotoURL: nil,
                contextType: "Home",
                locationName: "Kitchen",
                cityState: nil,
                brewMethod: nil,
                createdAt: "2026-07-31T12:00:00Z"
            ),
            cafe: nil
        )
    }
}
