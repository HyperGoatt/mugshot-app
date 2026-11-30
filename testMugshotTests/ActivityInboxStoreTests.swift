import Foundation
import Testing
@testable import testMugshot

@MainActor
@Suite(.serialized)
struct ActivityInboxStoreTests {
    private let owner = UUID(uuidString: "00000000-0000-4000-8000-000000008401")!

    @Test func reopeningTheSameAccountRefreshesItsLoadedInbox() async {
        let first = event(title: "Earlier")
        let latest = event(title: "Latest")
        let backend = InboxStoreBackend(pages: [[first], [latest]], counts: counts(1))
        let store = makeStore(backend)

        await store.activate(accountID: owner)
        await store.activate(accountID: owner)

        #expect(store.events == [latest])
        #expect(await backend.pageCalls == 2)
    }

    @Test func reminderUnreadAppearsInTheInboxWithoutAnArtificialBadge() async {
        let reminder = event(title: "Mugsy", reminder: true)
        let backend = InboxStoreBackend(pages: [[reminder]], counts: counts(1, social: 0),
                                        readResults: [counts(0)])
        let badge = InboxStoreBadge()
        let store = makeStore(backend, badge: badge)
        await store.activate(accountID: owner)
        #expect(store.hasUnread)
        #expect(store.inboxUnreadCount == 1)
        #expect(store.unreadCount == 0)

        await store.markRead(reminder)

        #expect(await backend.readKeys == [reminder.inboxKey])
        #expect(store.events.first?.isRead == true)
        #expect(!store.hasUnread)
        #expect(badge.counts == [0, 0])
    }

    @Test func anEarlierRefreshCannotRestoreUnreadAfterAReadAcknowledgement() async {
        let unread = event(title: "Original")
        let backend = InboxStoreBackend(pages: [[unread], [unread]], counts: counts(1),
                                        readResults: [counts(0)])
        let delayedPage = InboxStoreGate()
        await backend.delayPage(call: 2, gate: delayedPage)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        let refresh = Task { await store.refresh() }
        await delayedPage.waitUntilStarted()

        await store.markRead(unread)
        await delayedPage.release()
        await refresh.value

        #expect(store.events.first?.isRead == true)
        #expect(store.inboxUnreadCount == 0)
        #expect(store.unreadCount == 0)
        #expect(store.state == .loaded)
    }

    @Test func readAllMarksOnlyItsSnapshotWhenNewEventsArrive() async {
        let first = event(title: "Before read all")
        let arrival = event(title: "Arrived while saving")
        let backend = InboxStoreBackend(pages: [[first], [arrival, first]], counts: counts(1),
                                        readResults: [counts(1)])
        let pendingRead = InboxStoreGate()
        await backend.delayRead(call: 1, gate: pendingRead)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        let readAll = Task { await store.markAllRead() }
        await pendingRead.waitUntilStarted()
        await backend.setCounts(counts(2))
        await store.refresh()

        await pendingRead.release()
        await readAll.value

        #expect(store.events.first(where: { $0.inboxKey == first.inboxKey })?.isRead == true)
        #expect(store.events.first(where: { $0.inboxKey == arrival.inboxKey })?.isRead == false)
        #expect(store.inboxUnreadCount == 1)
        #expect(await backend.readKeys == [nil])
    }

    @Test func readMutationsSerializeBeforeTheirAuthoritativeCountsAreApplied() async {
        let first = event(title: "First")
        let second = event(title: "Second")
        let backend = InboxStoreBackend(pages: [[first, second]], counts: counts(2),
                                        readResults: [counts(1), counts(0)])
        let firstRead = InboxStoreGate()
        let secondTaskStarted = InboxStoreGate()
        await backend.delayRead(call: 1, gate: firstRead)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        let readFirst = Task { await store.markRead(first) }
        await firstRead.waitUntilStarted()
        let readSecond = Task {
            await secondTaskStarted.release()
            await store.markRead(second)
        }
        await secondTaskStarted.waitUntilReleased()
        #expect(await backend.readKeys == [first.inboxKey])
        await firstRead.release()
        await readFirst.value
        await readSecond.value

        #expect(await backend.readKeys == [first.inboxKey, second.inboxKey])
        let allLoadedRowsRead = store.events.allSatisfy { $0.isRead }
        #expect(allLoadedRowsRead)
        #expect(store.inboxUnreadCount == 0)
    }

    @Test func anOldReadCannotMutateTheSameOwnerAfterAnAccountRoundTrip() async {
        let original = event(title: "Previous activation")
        let other = event(title: "Another account")
        let returned = event(title: "Current activation")
        let backend = InboxStoreBackend(pages: [[original], [other], [returned]], counts: counts(1),
                                        readResults: [counts(0)])
        let pendingRead = InboxStoreGate()
        await backend.delayRead(call: 1, gate: pendingRead)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        let oldRead = Task { await store.markRead(original) }
        await pendingRead.waitUntilStarted()
        await store.activate(accountID: UUID())
        await store.activate(accountID: owner)

        await pendingRead.release()
        await oldRead.value

        #expect(store.events == [returned])
        #expect(store.unreadCount == 1)
        #expect(store.inboxUnreadCount == 1)
        #expect(store.actionError == nil)
    }

    @Test func aNewRefreshWinsOverAnOlderPostReadOverview() async {
        let first = event(title: "Read me")
        let latest = event(title: "New history")
        let backend = InboxStoreBackend(pages: [[first], [latest]], counts: counts(1),
                                        readResults: [counts(0)])
        let pendingOverview = InboxStoreGate()
        await backend.delayOverview(call: 2, gate: pendingOverview)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        let reading = Task { await store.markRead(first) }
        await pendingOverview.waitUntilStarted()
        await backend.setCounts(counts(4, social: 2))
        await store.refresh()
        await pendingOverview.release()
        await reading.value

        #expect(store.events == [latest])
        #expect(store.inboxUnreadCount == 4)
        #expect(store.unreadCount == 2)
    }

    @Test func paginationDeduplicatesByInboxKeyEvenWhenTwoSourcesShareAUUID() async {
        let sharedID = UUID()
        let social = event(id: sharedID, title: "Social")
        let reminder = event(id: sharedID, title: "Reminder", reminder: true)
        let older = event(title: "Older")
        let backend = InboxStoreBackend(pages: [[social, reminder], [reminder, older]], counts: counts(3, social: 2))
        let store = makeStore(backend, pageSize: 2)
        await store.activate(accountID: owner)
        await store.loadMore()

        #expect(store.events.map(\.inboxKey) == [social.inboxKey, reminder.inboxKey, older.inboxKey])
        #expect(store.events.count == 3)
        #expect(!store.isLoadingMore)
    }

    @Test func cancelledInitialLoadDoesNotLeaveAnUnendingSpinner() async {
        let store = ActivityCenterStore(clientFactory: { _ in
            ActivityCenterClient(events: { _, _ in throw CancellationError() }, unreadCount: { 0 },
                                 markRead: { _ in 0 }, removeTag: { _ in false })
        }, badgeUpdater: InboxStoreBadge())
        await store.activate(accountID: owner)
        #expect(store.state == .failed("Activity is ready to refresh. Please try again."))
        #expect(!store.isLoadingMore)
        #expect(store.actionError == nil)
    }

    @Test func cancelledRefreshPreservesVisibleLoadedHistory() async {
        let existing = event(title: "Kept history")
        let backend = InboxStoreBackend(pages: [[existing]], counts: counts(1))
        await backend.cancelPage(call: 2)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        await store.refresh()

        #expect(store.state == .loaded)
        #expect(store.events == [existing])
        #expect(store.inboxUnreadCount == 1)
        #expect(store.actionError == nil)
    }

    @Test func reminderResolutionRejectsAnotherOwnerAndDoesNotMarkAnythingRead() async {
        let reminderEvent = event(title: "Mugsy", reminder: true)
        let backend = InboxStoreBackend(pages: [[reminderEvent]], counts: counts(1, social: 0))
        let wrongOwner = ActivityInboxReminder(source: .mugsy, occurrenceID: reminderEvent.id,
            recipientID: UUID(), deepLink: "mugshot://mugsy/log", expiresAt: .now.addingTimeInterval(3600),
            family: "second_memory", weekEnd: nil, memoryID: nil, inboxKey: reminderEvent.inboxKey)
        await backend.setResolution(wrongOwner)
        let store = makeStore(backend)
        await store.activate(accountID: owner)

        #expect(await store.resolveReminder(reminderEvent) == nil)
        #expect(store.actionError != nil)
        #expect(store.events.first?.isRead == false)
        #expect(await backend.readKeys.isEmpty)
    }

    @Test func lateReminderResolutionIsRejectedAfterAnAccountRoundTrip() async {
        let reminderEvent = event(title: "Mugsy", reminder: true)
        let backend = InboxStoreBackend(pages: [[reminderEvent], [], [reminderEvent]], counts: counts(1, social: 0))
        await backend.setResolution(reminderEvent.reminder)
        let pendingResolution = InboxStoreGate()
        await backend.delayResolution(gate: pendingResolution)
        let store = makeStore(backend)
        await store.activate(accountID: owner)
        let resolving = Task { await store.resolveReminder(reminderEvent) }
        await pendingResolution.waitUntilStarted()
        await store.activate(accountID: UUID())
        await store.activate(accountID: owner)
        await pendingResolution.release()

        #expect(await resolving.value == nil)
        #expect(store.actionError == nil)
        #expect(store.events.first?.isRead == false)
    }

    private func counts(_ total: Int, social: Int? = nil) -> ActivityInboxUnread {
        ActivityInboxUnread(unreadTotal: total, socialUnreadCount: social ?? total)
    }

    private func makeStore(_ backend: InboxStoreBackend, badge: InboxStoreBadge? = nil, pageSize: Int = 30) -> ActivityCenterStore {
        ActivityCenterStore(pageSize: pageSize, clientFactory: { _ in
            ActivityCenterClient(events: { _, _ in try await backend.events() },
                unreadCount: { await backend.socialUnread() }, markRead: { _ in 0 }, removeTag: { _ in true },
                unreadOverview: { await backend.overview() }, markInboxRead: { await backend.markRead($0) },
                resolveReminder: { await backend.resolve($0) })
        }, badgeUpdater: badge ?? InboxStoreBadge())
    }

    private func event(id: UUID = UUID(), title: String, reminder: Bool = false) -> MugshotActivityEvent {
        let key = reminder ? "mugsy:\(id.uuidString.lowercased())" : "activity:\(id.uuidString.lowercased())"
        let metadata: ActivityInboxReminder? = reminder ? .init(source: .mugsy, occurrenceID: id,
            recipientID: owner, deepLink: "mugshot://mugsy/log", expiresAt: .now.addingTimeInterval(3600),
            family: "second_memory", weekEnd: nil, memoryID: nil, inboxKey: key) : nil
        return MugshotActivityEvent(id: id, kind: reminder ? .mugsyReminder : .comment,
            actorUserID: reminder ? nil : UUID(), actorDisplayName: reminder ? nil : "Friend", actorUsername: reminder ? "" : "friend",
            actorAvatarURL: nil, title: title, body: "Synthetic activity fixture", visitID: nil, commentID: nil,
            cafeListID: nil, friendRequestID: nil, deepLink: reminder ? "mugshot://mugsy/log" : "mugshot://activity",
            canOpenVisit: false, canRemoveTag: false, createdAt: "2026-11-30T15:00:00Z", readAt: nil,
            notificationKey: key, reminder: metadata)
    }
}

@MainActor
private final class InboxStoreBadge: ActivityBadgeUpdating {
    var counts: [Int] = []
    func setBadgeCount(_ count: Int) async { counts.append(count) }
}

private actor InboxStoreGate {
    private var started = false
    private var released = false
    private var startWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        started = true
        let waiters = startWaiters; startWaiters = []
        waiters.forEach { $0.resume() }
        await waitUntilReleased()
    }
    func waitUntilStarted() async {
        guard !started else { return }
        await withCheckedContinuation { startWaiters.append($0) }
    }
    func waitUntilReleased() async {
        guard !released else { return }
        await withCheckedContinuation { releaseWaiters.append($0) }
    }
    func release() {
        released = true
        let waiters = releaseWaiters; releaseWaiters = []
        waiters.forEach { $0.resume() }
    }
}

private actor InboxStoreBackend {
    private var pages: [[MugshotActivityEvent]]
    private var counts: ActivityInboxUnread
    private var readResults: [ActivityInboxUnread]
    private(set) var pageCalls = 0
    private(set) var readKeys: [String?] = []
    private var overviewCalls = 0
    private var delayedPage: (Int, InboxStoreGate)?
    private var delayedRead: (Int, InboxStoreGate)?
    private var delayedOverview: (Int, InboxStoreGate)?
    private var resolutionGate: InboxStoreGate?
    private var resolution: ActivityInboxReminder?
    private var cancelledPageCalls = Set<Int>()

    init(pages: [[MugshotActivityEvent]], counts: ActivityInboxUnread, readResults: [ActivityInboxUnread] = []) {
        self.pages = pages; self.counts = counts; self.readResults = readResults
    }
    func events() async throws -> [MugshotActivityEvent] {
        pageCalls += 1
        if cancelledPageCalls.contains(pageCalls) { throw CancellationError() }
        let result = pages.isEmpty ? [] : pages.removeFirst()
        if let (call, gate) = delayedPage, pageCalls == call { await gate.wait() }
        return result
    }
    func overview() async -> ActivityInboxUnread {
        overviewCalls += 1
        let result = counts
        if let (call, gate) = delayedOverview, overviewCalls == call { await gate.wait() }
        return result
    }
    func socialUnread() -> Int { counts.socialUnreadCount }
    func markRead(_ key: String?) async -> Int {
        readKeys.append(key)
        if let (call, gate) = delayedRead, readKeys.count == call { await gate.wait() }
        if !readResults.isEmpty { counts = readResults.removeFirst() }
        return counts.socialUnreadCount
    }
    func resolve(_ key: String) async -> ActivityInboxReminder? {
        let result = resolution
        if let resolutionGate { await resolutionGate.wait() }
        return result
    }
    func setCounts(_ counts: ActivityInboxUnread) { self.counts = counts }
    func setResolution(_ resolution: ActivityInboxReminder?) { self.resolution = resolution }
    func delayPage(call: Int, gate: InboxStoreGate) { delayedPage = (call, gate) }
    func delayRead(call: Int, gate: InboxStoreGate) { delayedRead = (call, gate) }
    func delayOverview(call: Int, gate: InboxStoreGate) { delayedOverview = (call, gate) }
    func delayResolution(gate: InboxStoreGate) { resolutionGate = gate }
    func cancelPage(call: Int) { cancelledPageCalls.insert(call) }
}
