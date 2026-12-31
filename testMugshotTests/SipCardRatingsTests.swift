import Foundation
import Testing
@testable import testMugshot

struct SipCardRatingsTests {
    private let visitID = UUID()
    private let ownerID = UUID()
    private let cafeID = UUID()

    private func entry(reflection: JournalReflectionFields? = nil, context: String = "cafe") -> JournalEntryProjection {
        let row = SupabaseVisitRow(
            id: visitID, userId: ownerID, cafeId: context == "cafe" ? cafeID : nil,
            drinkType: "Coffee", drinkTypeCustom: nil, drinkSubtype: "Maple cortado",
            caption: "Back for a second cup.", notes: nil, visibility: "everyone",
            ratings: [:], overallScore: 4.8, posterPhotoURL: nil, contextType: context,
            locationName: nil, cityState: nil, brewMethod: nil, createdAt: "2026-12-30T09:00:00Z"
        )
        let projected = RemoteVisitV3FeedProjection(visitID: visitID, mugshotScore: 4.2, photoFallbackValue: nil)
        return JournalEntryProjection(
            summary: RemoteVisitSummary(visit: row, cafe: nil, v3FeedProjection: projected),
            privateNote: nil, isBookmarked: false, reflection: reflection
        )
    }

    @Test func independentScoresNeverUseTheRoundTripOfTheCombinedRating() {
        let summary = entry().summary
        #expect(SipCardRatings(summary: summary).sip == 4.8)
        #expect(SipCardRatings(summary: summary).cafe == nil)
        #expect(SipCardRatings(summary: summary, cafeScore: 3.5).cafe == 3.5)
        #expect(SipCardRatings(summary: entry(context: "home").summary, cafeScore: 3.5).cafe == nil)
    }

    @Test func sharedProjectionBeatsStaleLookupsAndNeverLeaksHiddenCafeScore() {
        func ratings(_ visible: Bool, _ score: Double?) -> SipCardRatings {
            let projection = RemoteVisitV3FeedProjection(
                visitID: visitID, mugshotScore: 4.8, photoFallbackValue: nil,
                shareContextRating: visible, sipScore: 4.9, contextScore: score
            )
            let summary = RemoteVisitSummary(visit: entry().summary.visit, cafe: nil, v3FeedProjection: projection)
            return SipCardRatings(summary: summary, cafeScore: 3.5)
        }
        #expect(ratings(true, 4.7).sip == 4.9)
        #expect(ratings(true, 4.7).cafe == 4.7)
        #expect(ratings(true, nil).cafe == nil)
        #expect(ratings(false, 4.7).cafe == nil)
    }

    @Test func ownerSearchDoesNotPutNotesIntoTheSocialSummary() throws {
        let json = """
        {"user_id":"\(ownerID)", "visit_id":"\(visitID)", "context_score":3.5,
        "sip_raw_note":"Honeycomb", "context_raw_note":"Bookshelf"}
        """
        let fields = try JSONDecoder().decode(JournalReflectionFields.self, from: Data(json.utf8))
        let owner = entry(reflection: fields)
        #expect(owner.matches("honeycomb"))
        #expect(owner.matches("Bookshelf"))
        #expect(owner.summary == entry().summary)
        #expect(SipCardRatings(entry: owner).cafe == 3.5)
        #expect(SipCardRatings(entry: entry(reflection: fields, context: "home")).cafe == nil)
    }

    @Test func rejectAnotherAccountOrAnotherSipEvenWhenTheTextMatches() {
        for (id, user) in [(visitID, UUID()), (UUID(), ownerID)] {
            let fields = JournalReflectionFields(visitID: id, userID: user, contextScore: 4.7,
                                                  sipNote: "Honeycomb", contextNote: "Bookshelf")
            let mismatched = entry(reflection: fields)
            #expect(!mismatched.matches("Honeycomb"))
            #expect(!mismatched.matches("Bookshelf"))
            #expect(SipCardRatings(entry: mismatched).cafe == nil)
        }
    }
}
