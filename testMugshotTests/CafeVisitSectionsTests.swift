import Foundation
import Testing
@testable import testMugshot

struct CafeVisitSectionsTests {
    private let viewer = UUID()
    private let friend = UUID()
    private let stranger = UUID()
    private let cafe = UUID()

    private func sip(_ owner: UUID, _ audience: String, id: UUID = UUID(),
                     context: String? = "Cafe", state: String = "complete") -> RemoteVisitSummary {
        let row = SupabaseVisitRow(
            id: id, userId: owner, cafeId: cafe, drinkType: "Coffee",
            drinkTypeCustom: nil, drinkSubtype: "Cortado", caption: "", notes: nil,
            visibility: audience, uploadState: state, ratings: [:], overallScore: 4.3,
            posterPhotoURL: nil, contextType: context, locationName: nil, cityState: nil,
            brewMethod: nil, createdAt: "2026-12-01T10:00:00Z"
        )
        return RemoteVisitSummary(visit: row, cafe: nil)
    }

    @Test func syncedSipsCountOnceAndLocalOnlySipsStayInChronologicalOrder() {
        let synced = Visit(cafeId: cafe, userId: viewer, drinkType: .coffee)
        let older = Visit(cafeId: cafe, userId: viewer, createdAt: .distantPast, drinkType: .coffee)
        let newer = Visit(cafeId: cafe, userId: viewer, createdAt: .distantFuture, drinkType: .coffee)
        let copy = sip(viewer, "private", id: synced.id, context: nil)
        let history = CafeVisitHistory(
            local: [older, synced, newer, older, Visit(cafeId: cafe, userId: stranger, drinkType: .coffee),
                    Visit(cafeId: cafe, userId: viewer, drinkType: .coffee, context: .home)],
            remote: [copy, copy, sip(viewer, "friends", context: "Home"), sip(friend, "everyone")],
            viewerID: viewer
        )
        #expect(history.remote.map(\.id) == [synced.id])
        #expect(Set(history.local.map(\.id)) == [newer.id, older.id])
        #expect(history.timeline.map(\.visitID) == [newer.id, synced.id, older.id])
    }

    @Test func onlyEligiblePostsAppearOnceInTheirOwnSection() {
        let friendsOnly = sip(friend, "friends")
        let sharedByFriend = sip(friend, "everyone")
        let sharedByStranger = sip(stranger, "everyone")
        let posts = [
            friendsOnly, sharedByFriend, sharedByStranger, friendsOnly, sharedByStranger,
            sip(viewer, "everyone"), sip(stranger, "friends"), sip(friend, "private"),
            sip(stranger, "private"), sip(stranger, "unknown"), sip(friend, "unknown"),
            sip(friend, "everyone", state: "uploading"), sip(stranger, "everyone", context: "Home")
        ]
        let groups = CafeSharedSips(remote: posts, viewerID: viewer, friendIDs: [friend])
        #expect(groups.friends.map(\.id) == [friendsOnly.id, sharedByFriend.id])
        #expect(groups.publicSips.map(\.id) == [sharedByStranger.id])
        let unconfirmed = CafeSharedSips(remote: posts, viewerID: viewer, friendIDs: [])
        #expect(unconfirmed.friends.isEmpty)
        #expect(unconfirmed.publicSips.map(\.id) == [sharedByFriend.id, sharedByStranger.id])
    }

    @Test func losingTheViewerHidesCachedRows() {
        let local = Visit(cafeId: cafe, userId: viewer, drinkType: .coffee)
        let posts = [sip(viewer, "private"), sip(friend, "friends"), sip(stranger, "everyone")]
        let history = CafeVisitHistory(local: [local], remote: posts, viewerID: nil)
        let groups = CafeSharedSips(remote: posts, viewerID: nil, friendIDs: [friend])
        #expect(history.timeline.isEmpty)
        #expect(groups.friends.isEmpty)
        #expect(groups.publicSips.isEmpty)
    }
}
