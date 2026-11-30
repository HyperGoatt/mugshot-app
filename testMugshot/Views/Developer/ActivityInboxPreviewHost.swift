#if DEBUG
import SwiftUI

/// Production bell, Activity screen and store, backed only by fictional data.
struct ActivityInboxPreviewHost: View {
    private let owner = ActivityInboxPreviewBackend.owner
    @StateObject private var store: ActivityCenterStore
    @StateObject private var router = ActivityDeepLinkRouter()
    @State private var showsActivity = false
    @State private var openedReminder: ActivityInboxReminder?
    @State private var requestedJournal = false

    init() {
        let backend = ActivityInboxPreviewBackend()
        _store = StateObject(wrappedValue: ActivityCenterStore(clientFactory: { _ in
            ActivityCenterClient(events: { _, _ in await backend.events() },
                unreadCount: { await backend.counts().socialUnreadCount },
                markRead: { _ in 0 }, removeTag: { _ in true },
                unreadOverview: { await backend.counts() },
                markInboxRead: { await backend.markRead($0) },
                resolveReminder: { await backend.resolve($0) })
        }, badgeUpdater: ActivityInboxPreviewBadge()))
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text("Feed").font(.system(size: 30, design: .serif)).foregroundStyle(Color.espressoBrown)
                Spacer()
                ActivityBellButton(unreadCount: store.inboxUnreadCount) { showsActivity = true }
            }.padding(20)
            if requestedJournal {
                Text("Journal").accessibilityIdentifier("activity.preview.journal")
            } else {
                Text("Your people and little moments.").foregroundStyle(Color.secondaryText)
            }
            Spacer()
        }
        .background(Color.creamWhite)
        .task { await store.activate(accountID: owner) }
        .sheet(isPresented: $showsActivity, onDismiss: {}) {
            ActivityCenterView(store: store, router: router, dataManager: DataManager.shared, accountID: owner,
                onJournalRequested: { requestedJournal = true }, onReminderRequested: { openedReminder = $0 }, previewAccountID: owner)
                .sheet(item: $openedReminder) { reminder in
                    VStack(spacing: 16) {
                        Text(reminder.family).accessibilityIdentifier("activity.preview.destination")
                        if let end = reminder.weekEnd {
                            Text(end.ISO8601Format()).accessibilityIdentifier("activity.preview.week")
                        }
                    }.padding()
                }
        }
    }
}

@MainActor
private final class ActivityInboxPreviewBadge: ActivityBadgeUpdating {
    func setBadgeCount(_ count: Int) async {}
}

@MainActor
private final class ActivityInboxPreviewBackend {
    static let owner = UUID(uuidString: "00000000-0000-4000-8000-00000000b501")!
    private var rows: [MugshotActivityEvent]
    private let unavailable = ProcessInfo.processInfo.arguments.contains("--activity-inbox-state=unavailable")

    init() {
        let expiry = MugsyNotificationIntent.parseDate("2099-01-01T00:00:00Z")!
        let week = MugsyNotificationIntent.parseDate("2026-11-29T23:00:00Z")!
        let weekly = ActivityInboxReminder(source: .reflection, occurrenceID: UUID(uuidString: "00000000-0000-4000-8000-00000000b503")!, recipientID: Self.owner,
            deepLink: "mugshot://mugsy/weekly?end=2026-11-29T23:00:00Z", expiresAt: expiry, family: "weekly_pour", weekEnd: week, memoryID: nil, inboxKey: "weekly:fixture")
        let logging = ActivityInboxReminder(source: .mugsy, occurrenceID: UUID(uuidString: "00000000-0000-4000-8000-00000000b504")!, recipientID: Self.owner,
            deepLink: "mugshot://mugsy/log", expiresAt: expiry, family: "second_memory", weekEnd: nil, memoryID: nil, inboxKey: "mugsy:fixture")
        let anniversary = ActivityInboxReminder(source: .reflection, occurrenceID: UUID(uuidString: "00000000-0000-4000-8000-00000000b505")!, recipientID: Self.owner,
            deepLink: "mugshot://mugsy/memory/00000000-0000-4000-8000-00000000b506", expiresAt: expiry, family: "on_this_day", weekEnd: nil,
            memoryID: UUID(uuidString: "00000000-0000-4000-8000-00000000b506"), inboxKey: "anniversary:fixture")
        rows = [Self.reminder(logging, title: "The sequel could be good", body: "Had a sip worth keeping? There’s room for the next chapter.", time: "2026-11-30T15:00:00Z"),
            MugshotActivityEvent(id: UUID(uuidString: "00000000-0000-4000-8000-00000000b502")!, kind: .comment, actorUserID: UUID(), actorDisplayName: "Avery", actorUsername: "avery", actorAvatarURL: nil,
                title: "Avery left a comment", body: "That looks like a lovely little moment.", visitID: nil, commentID: nil, cafeListID: nil, friendRequestID: nil,
                deepLink: "mugshot://activity", canOpenVisit: false, canRemoveTag: false, createdAt: "2026-11-30T14:00:00Z", readAt: nil),
            Self.reminder(weekly, title: "Your week, freshly brewed", body: "Mugsy gathered the moments you kept. Your Weekly Pour is ready.", time: "2026-11-29T23:00:01Z"),
            Self.reminder(anniversary, title: "A little time travel", body: "A memory from this day is waiting in your journal.", time: "2026-11-29T15:00:00Z")]
    }
    func events() -> [MugshotActivityEvent] { rows }
    func counts() -> ActivityInboxUnread {
        .init(unreadTotal: rows.filter { !$0.isRead }.count, socialUnreadCount: rows.filter { !$0.isRead && !$0.isReminder }.count)
    }
    func markRead(_ key: String?) -> Int {
        for i in rows.indices where key == nil || rows[i].inboxKey == key { rows[i].readAt = Date.now.ISO8601Format() }
        return counts().socialUnreadCount
    }
    func resolve(_ key: String) -> ActivityInboxReminder? { unavailable ? nil : rows.first { $0.inboxKey == key }?.reminder }
    private static func reminder(_ reminder: ActivityInboxReminder, title: String, body: String, time: String) -> MugshotActivityEvent {
        .init(id: reminder.occurrenceID, kind: .mugsyReminder, actorUserID: nil, actorDisplayName: nil, actorUsername: "mugsy", actorAvatarURL: nil,
            title: title, body: body, visitID: nil, commentID: nil, cafeListID: nil, friendRequestID: nil, deepLink: reminder.deepLink,
            canOpenVisit: false, canRemoveTag: false, createdAt: time, readAt: nil, notificationKey: reminder.inboxKey, reminder: reminder)
    }
}
#endif
