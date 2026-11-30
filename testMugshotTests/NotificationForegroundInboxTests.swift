import Foundation
import Testing
@testable import testMugshot

@MainActor
@Suite(.serialized)
struct NotificationForegroundInboxTests {
    private let owner = UUID(uuidString: "00000000-0000-4000-8000-000000008301")!
    private let otherOwner = UUID(uuidString: "00000000-0000-4000-8000-000000008302")!
    private let now = Date(timeIntervalSince1970: 1_795_600_000)

    @Test func validMugsyRefreshesTheBoundInboxAndRemainsQuiet() async {
        let signal = AccountBoundActivityUpdateSignal()
        var refreshCount = 0
        signal.activate(accountID: owner) { refreshCount += 1 }

        let handled = await NotificationForegroundInboxUpdate.resolve(
            userInfo: mugsyPayload(accountID: owner), now: now
        ).refreshIfHandled(
            acceptsAccount: { $0 == owner },
            refresh: { await signal.refresh(accountID: $0) }
        )

        #expect(handled)
        #expect(refreshCount == 1)
    }

    @Test func validReflectionRefreshesTheBoundInboxAndRemainsQuiet() async {
        var refreshedOwners: [UUID] = []
        let handled = await NotificationForegroundInboxUpdate.resolve(
            userInfo: reflectionPayload(accountID: owner), now: now
        ).refreshIfHandled(
            acceptsAccount: { $0 == owner },
            refresh: { refreshedOwners.append($0); return true }
        )

        #expect(handled)
        #expect(refreshedOwners == [owner])
    }

    @Test func wrongOwnerRemindersStayQuietWithoutRefreshing() async {
        var refreshCount = 0
        for payload in [mugsyPayload(accountID: otherOwner), reflectionPayload(accountID: otherOwner)] {
            let handled = await NotificationForegroundInboxUpdate.resolve(
                userInfo: payload, now: now
            ).refreshIfHandled(
                acceptsAccount: { $0 == owner },
                refresh: { _ in refreshCount += 1; return true }
            )
            #expect(handled)
        }
        #expect(refreshCount == 0)
    }

    @Test func malformedAndExpiredRemindersDoNotRefreshOrFallThrough() async {
        var malformedMugsy = reflectionPayload(accountID: owner)
        malformedMugsy["mugshot_mugsy"] = ["recipient_id": owner.uuidString]
        var malformedReflection = socialPayload(accountID: owner)
        malformedReflection["mugshot_reflection"] = [
            "recipient_id": owner.uuidString,
            "occurrence_id": UUID().uuidString,
            "deep_link": "https://example.invalid/journal"
        ]
        let payloads: [[AnyHashable: Any]] = [
            malformedMugsy,
            malformedReflection,
            ["mugshot_mugsy": NSNull()],
            ["mugshot_reflection": "invalid"],
            mugsyPayload(accountID: owner, expiresAt: now)
        ]
        var refreshCount = 0
        var acceptanceCount = 0
        for payload in payloads {
            let handled = await NotificationForegroundInboxUpdate.resolve(
                userInfo: payload, now: now
            ).refreshIfHandled(
                acceptsAccount: { _ in acceptanceCount += 1; return true },
                refresh: { _ in refreshCount += 1; return true }
            )
            #expect(handled)
        }
        #expect(acceptanceCount == 0)
        #expect(refreshCount == 0)
    }

    @Test func rejectedReminderCannotFallThroughToASocialEnvelope() async {
        var payload = socialPayload(accountID: owner)
        payload.merge(reflectionPayload(accountID: otherOwner)) { _, reminder in reminder }
        var refreshCount = 0

        let handled = await NotificationForegroundInboxUpdate.resolve(
            userInfo: payload, now: now
        ).refreshIfHandled(
            acceptsAccount: { $0 == owner },
            refresh: { _ in refreshCount += 1; return true }
        )

        #expect(handled)
        #expect(refreshCount == 0)
    }

    @Test func accountChangeAtTheRefreshBoundaryCannotRefreshTheNewOwner() async {
        let signal = AccountBoundActivityUpdateSignal()
        var refreshCount = 0
        signal.activate(accountID: owner) { refreshCount += 1 }

        let handled = await NotificationForegroundInboxUpdate.resolve(
            userInfo: mugsyPayload(accountID: owner), now: now
        ).refreshIfHandled(
            acceptsAccount: { $0 == owner },
            refresh: { accountID in
                signal.activate(accountID: otherOwner) { refreshCount += 1 }
                return await signal.refresh(accountID: accountID)
            }
        )

        #expect(handled)
        #expect(refreshCount == 0)
    }

    @Test func unrelatedSocialNotificationKeepsItsExistingPresentationPath() async {
        var refreshCount = 0
        let handled = await NotificationForegroundInboxUpdate.resolve(
            userInfo: socialPayload(accountID: owner), now: now
        ).refreshIfHandled(
            acceptsAccount: { _ in true },
            refresh: { _ in refreshCount += 1; return true }
        )

        #expect(!handled)
        #expect(refreshCount == 0)
    }

    private func mugsyPayload(accountID: UUID, expiresAt: Date? = nil) -> [AnyHashable: Any] {
        ["mugshot_mugsy": [
            "version": 1,
            "recipient_id": accountID.uuidString,
            "occurrence_id": UUID().uuidString,
            "deep_link": "mugshot://mugsy/log",
            "expires_at": (expiresAt ?? now.addingTimeInterval(3600)).ISO8601Format()
        ]]
    }

    private func reflectionPayload(accountID: UUID) -> [AnyHashable: Any] {
        ["mugshot_reflection": [
            "recipient_id": accountID.uuidString,
            "occurrence_id": UUID().uuidString,
            "deep_link": "mugshot://reflection/journal"
        ]]
    }

    private func socialPayload(accountID: UUID) -> [AnyHashable: Any] {
        ["mugshot": ["recipient_id": accountID.uuidString, "deep_link": "mugshot://activity"]]
    }
}
