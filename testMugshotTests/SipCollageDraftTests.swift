import Foundation
import Testing
import UIKit
@testable import testMugshot

struct SipCollageDraftTests {
    @Test func warningOnlySkipsAnUnambiguouslyPublicSelection() {
        for proposed in VisitVisibility.allCases {
            for saved in VisitVisibility.allCases {
                let expected = proposed != .everyone || saved != .everyone
                #expect(SipCollageDraft.requiresWarning(requested: proposed, saved: saved, additional: []) == expected)
            }
            #expect(SipCollageDraft.requiresWarning(requested: proposed, saved: nil, additional: []))
        }
        let privateSip = source(.home, [UIImage()])
        #expect(SipCollageDraft.requiresWarning(requested: .everyone, saved: .everyone, additional: [privateSip]))
    }

    @Test func savedCoverLeadsWithoutDroppingOrDuplicatingAnyImage() {
        let images = (0..<10).map { _ in UIImage() }
        var draft = SipCollageDraft(source: source(.cafe, images, cover: images[7]))
        #expect(draft.style == .receipt)
        #expect(draft.output == .story)
        let expected = [images[7]] + Array(images.prefix(7)) + Array(images.suffix(2))
        #expect(draft.items.count == 10)
        for (index, item) in draft.items.enumerated() {
            #expect(item.image === expected[index])
        }
        draft.style = .prints
        draft.select([9, 1, 1, -1, 0, 10])
        #expect(draft.selected == [9, 1, 0])
        draft.select([])
        #expect(draft.selected == [9, 1, 0])
        draft.select([2])
        #expect(draft.style == .receipt)
        #expect(draft.items.first?.image === images[1])
    }

    @Test func aHiddenCafeRatingCannotBeRecoveredFromEitherExternalShareFormat() {
        var summary = LogASipV3PassportSummary(
            visitID: UUID(), visibility: .friends, isOwner: true, isRemote: true,
            displayName: "Luis", drinkName: "Flat white", contextName: "Sunday Cafe",
            createdAt: .now, sipScore: 4.9, contextScore: 4.7, mugshotScore: 4.8,
            identityTitle: "", identityDetail: "", memoryCount: 1, criteria: [],
            evidence: [], publicCaption: nil, photoImages: [], coverImage: nil,
            shareContextRating: false
        )
        #expect(summary.externalRating == 4.9)
        #expect(summary.externalCafeRating == nil)
        #expect(summary.contextScore == 4.7)
        #expect(summary.mugshotScore == 4.8)
        summary.shareContextRating = true
        #expect(summary.externalRating == 4.8)
        #expect(summary.externalCafeRating == 4.7)
    }

    @Test func addingALocalSipToACollageUsesItsSocialRatings() {
        var visit = Visit(cafeId: UUID(), userId: UUID(), drinkType: .coffee)
        visit.v3Reflection = V3VisitReflection(
            visitID: visit.id, sipScore: 4.9, contextScore: 4.7, contextCriteria: [],
            sipRawNote: nil, contextRawNote: nil, rawNoteVisibility: .private,
            photoFallback: nil, homeMakeAgain: nil
        )
        visit.v3Reflection?.shareContextRating = false
        #expect(SipCardRatings(visit: visit).cafe == 4.7)
        #expect(SipCardRatings(visit: visit, social: true).cafe == nil)
        #expect(SipCardRatings(visit: visit, social: true).sip == 4.9)
    }

    @Test func optionalPlaceAndRatingsAreExcludedBeforeRendering() {
        let photo = UIImage()
        var draft = SipCollageDraft(source: source(.cafe, [photo]))
        #expect(draft.items.first?.cafe == "Cafe name")
        #expect(draft.items.first?.sipRating == 4.5)
        #expect(draft.items.first?.cafeRating == 3.5)
        draft.showCafe = false
        #expect(draft.items.first?.cafe == "")
        #expect(draft.items.first?.cafeRating == nil)
        #expect(draft.items.first?.sipRating == 4.5)
        draft.ratings = false
        #expect(draft.items.first?.sipRating == nil)

        for context in [JournalEntryContext.home, .recipe, .elsewhere] {
            let item = SipCollageDraft(source: source(context, [])).items.first
            #expect(item?.cafe == (context == .elsewhere ? "" : "At home"))
            #expect(item?.cafeRating == nil)
            #expect(item?.image == nil)
        }
    }

    @Test func otherSipsRequireASeparateSelectionAndPreserveSinglePostEdits() {
        let photos = [UIImage(), UIImage(), UIImage()]
        var draft = SipCollageDraft(source: source(.cafe, photos))
        draft.select([2, 1])
        draft.format = .post
        let crop = SipCollageCrop(x: 0.3, y: 0.9, zoom: 1.6)
        draft.crops[2] = crop
        draft.crops[0] = SipCollageCrop(zoom: 2)
        #expect(!draft.grouped)
        let otherCover = UIImage()
        draft.additional = [source(.home, [otherCover])]
        #expect(draft.output == .story)
        #expect(draft.items.count == 2)
        #expect(draft.items.first?.image === photos[2])
        #expect(draft.items.first?.crop == crop)
        #expect(draft.items.last?.image === otherCover)
        #expect(draft.items.last?.crop == SipCollageCrop())
        #expect(draft.items.last?.cafe == "At home")
        draft.additional = []
        #expect(draft.items.first?.image === photos[2])
        #expect(draft.items.first?.crop == crop)
        #expect(draft.items.last?.image === photos[1])
        #expect(draft.output == .post)
    }

    @Test func groupedSipNeedsTheSameOwnerCoverAndAudienceWhenApplied() {
        let owner = UUID()
        let visit = Visit(cafeId: UUID(), userId: owner, drinkType: .coffee, photos: ["a", "b"])
        let selection = JournalSip.local(visit, nil)
        #expect(SipCollageCoverCheck.matches(selection, current: selection, owner: owner))
        #expect(!SipCollageCoverCheck.matches(selection, current: nil, owner: owner))
        #expect(!SipCollageCoverCheck.matches(selection, current: selection, owner: UUID()))
        var changed = visit
        changed.visibility = .private
        #expect(!SipCollageCoverCheck.matches(selection, current: .local(changed, nil), owner: owner))
        changed = visit
        changed.posterPhotoIndex = 1
        #expect(!SipCollageCoverCheck.matches(selection, current: .local(changed, nil), owner: owner))
        changed = visit
        changed.userId = UUID()
        #expect(!SipCollageCoverCheck.matches(selection, current: .local(changed, nil), owner: owner))
    }

    @Test func remoteCollageCoversRequireACompletedMatchingSip() {
        let owner = UUID(), id = UUID()
        func sip(_ cover: String = "a", audience: String = "everyone", status: String = "complete") -> JournalSip {
            let row = SupabaseVisitRow(
                id: id, userId: owner, cafeId: nil, drinkType: "Coffee", drinkTypeCustom: nil,
                drinkSubtype: nil, caption: "", notes: nil, visibility: audience, uploadState: status,
                ratings: [:], categoryScores: nil, overallScore: 4, posterPhotoURL: cover, contextType: "Cafe",
                locationName: nil, cityState: nil, brewMethod: nil, createdAt: "2026-12-01T12:00:00Z"
            )
            let summary = RemoteVisitSummary(visit: row, cafe: nil)
            return .account(JournalEntryProjection(summary: summary, privateNote: nil, isBookmarked: false))
        }
        let selection = sip()
        #expect(SipCollageCoverCheck.matches(selection, current: sip(), owner: owner))
        #expect(!SipCollageCoverCheck.matches(selection, current: sip("b"), owner: owner))
        #expect(!SipCollageCoverCheck.matches(selection, current: sip(audience: "friends"), owner: owner))
        #expect(!SipCollageCoverCheck.matches(selection, current: sip(status: "failed"), owner: owner))
        #expect(!SipCollageCoverCheck.matches(selection, current: sip(audience: "unknown"), owner: owner))
    }

    private func source(_ context: JournalEntryContext, _ images: [UIImage], cover: UIImage? = nil) -> SipCollageSource {
        SipCollageSource(
            id: UUID(), visibility: .private, context: context, drink: "Orange iced latte",
            place: context == .cafe ? "Cafe name" : "Personal location",
            sip: 4.5, cafe: 3.5, photos: images, cover: cover
        )
    }
}
