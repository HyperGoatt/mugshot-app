import Foundation
import Testing
@testable import testMugshot

struct SharedPostsTests {
    let sender = UUID()
    let recipient = UUID()
    let author = UUID()
    let post = UUID()

    private func recommendation(status: String = "sent", kind: TrustedRecommendationKind = .visit) -> TrustedRecommendation {
        TrustedRecommendation(id: UUID(), senderID: sender, recipientID: recipient, targetKind: kind,
                              targetCafeID: nil, targetVisitID: post, targetRecipeVersionID: nil,
                              note: "Try this", status: status, createdAt: "2026-12-31T20:00:00Z", updatedAt: "")
    }

    @Test func onlyTheParticipantsSeeTheRightFolderAndTheDestinationIsTheOriginalSip() throws {
        let row = recommendation()
        let received = try #require(SharedPost(row, account: recipient, folder: .received))
        let sent = try #require(SharedPost(row, account: sender, folder: .sent))
        #expect(received.peerID == sender && sent.peerID == recipient)
        #expect(received.visitID == post && sent.visitID == post)
        #expect(received.note == "Try this")
        #expect(SharedPost(row, account: author, folder: .sent) == nil)
        #expect(SharedPost(row, account: author, folder: .received) == nil)
        #expect(SharedPost(row, account: sender, folder: .received) == nil)
        #expect(SharedPost(row, account: recipient, folder: .sent) == nil)
    }

    @Test func aHiddenRecommendationNeverReturnsToReceivedAndRecipeIDsAreNotVisitIDs() {
        let hidden = recommendation(status: "dismissed")
        #expect(SharedPost(hidden, account: recipient, folder: .received) == nil)
        #expect(SharedPost(hidden, account: sender, folder: .sent) != nil)
        #expect(SharedPost(recommendation(kind: .recipe), account: sender, folder: .sent) == nil)
        #expect(SharedPost(recommendation(kind: .cafe), account: recipient, folder: .received) == nil)
    }

    @Test func sentConfirmationRequiresTheExactSenderRecipientAndPost() {
        let row = recommendation()
        #expect(SharedPost.confirms(row, sender: sender, recipient: recipient, visit: post))
        #expect(!SharedPost.confirms(row, sender: recipient, recipient: sender, visit: post))
        #expect(!SharedPost.confirms(row, sender: sender, recipient: author, visit: post))
        #expect(!SharedPost.confirms(row, sender: sender, recipient: recipient, visit: UUID()))
        #expect(!SharedPost.confirms(recommendation(kind: .recipe), sender: sender, recipient: recipient, visit: post))
    }

    @Test func switchingAccountsOrFoldersIgnoresAStalePageEvenWhenTheSameAccountReturns() throws {
        var list = SharedPostList()
        let received = try #require(SharedPost(recommendation(), account: recipient, folder: .received))
        let old = list.begin(account: recipient, folder: .received)
        let other = list.begin(account: sender, folder: .sent)
        let latest = list.begin(account: recipient, folder: .received)
        list.finish(old, page: [received])
        list.finish(other, page: nil)
        #expect(list.rows.isEmpty && list.loading)
        list.finish(latest, page: [received])
        #expect(list.rows == [received])
        let sent = list.begin(account: recipient, folder: .sent)
        #expect(list.rows.isEmpty)
        list.finish(sent, page: [received])
        #expect(list.rows.isEmpty)
    }

    @Test func paginatedRetryDeduplicatesByShareAndPreservesSeparateSharesOfTheSameSip() throws {
        var list = SharedPostList()
        let first = try #require(SharedPost(recommendation(), account: recipient, folder: .received))
        let next = try #require(SharedPost(recommendation(), account: recipient, folder: .received))
        let initial = list.begin(account: recipient, folder: .received)
        list.finish(initial, page: [first])
        let failed = list.begin(account: recipient, folder: .received, append: true)
        list.finish(failed, page: nil)
        #expect(list.failed && list.rows == [first])
        let retry = list.begin(account: recipient, folder: .received, append: true)
        #expect(retry.offset == failed.offset)
        list.finish(retry, page: [first, next])
        #expect(!list.failed && list.rows == [first, next])
    }
}
