import Combine
import Foundation

@MainActor
final class ActivityCenterStore: ObservableObject {
    @Published private(set) var events: [MugshotActivityEvent] = []
    /// Only social Activity contributes to the app icon badge.
    @Published private(set) var unreadCount = 0
    @Published private(set) var inboxUnreadCount = 0
    @Published private(set) var state: ActivityCenterLoadState = .idle
    @Published private(set) var isLoadingMore = false
    @Published private(set) var hasMore = false
    @Published private(set) var actionError: String?
    var hasUnread: Bool { inboxUnreadCount > 0 }

    private let pageSize: Int
    private let clientFactory: (UUID) throws -> ActivityCenterClient
    private let badgeUpdater: any ActivityBadgeUpdating
    private var accountID: UUID?
    private var activationID = UUID()
    private var requestID: UUID?
    private var paginationID: UUID?
    private var unreadRequestID: UUID?
    private var resolutionID: UUID?
    private var writeTail: Task<Void, Never>?

    init(
        pageSize: Int = 30,
        clientFactory: @escaping (UUID) throws -> ActivityCenterClient = ActivityCenterClient.live,
        badgeUpdater: (any ActivityBadgeUpdating)? = nil
    ) {
        self.pageSize = min(max(pageSize, 1), 50)
        self.clientFactory = clientFactory
        self.badgeUpdater = badgeUpdater ?? SystemActivityBadgeUpdater.shared
    }

    func activate(accountID: UUID?) async {
        guard self.accountID != accountID else {
            if accountID != nil { await refresh() }
            return
        }
        self.accountID = accountID
        activationID = UUID()
        writeTail = nil
        requestID = nil
        paginationID = nil
        unreadRequestID = nil
        resolutionID = nil
        events = []
        unreadCount = 0
        inboxUnreadCount = 0
        isLoadingMore = false
        hasMore = false
        actionError = nil
        state = accountID == nil ? .idle : .loading
        guard accountID != nil else {
            await badgeUpdater.setBadgeCount(0)
            return
        }
        await refresh()
    }

    func refresh() async {
        guard let owner = accountID else { return }
        let activation = activationID
        let request = UUID()
        requestID = request
        unreadRequestID = request
        paginationID = nil
        isLoadingMore = false
        if events.isEmpty { state = .loading }
        actionError = nil
        do {
            let client = try clientFactory(owner)
            async let loadedEvents = client.events(pageSize, nil)
            async let loadedUnread = Self.unread(using: client)
            let (page, counts) = try await (loadedEvents, loadedUnread)
            guard isCurrent(owner, activation), requestID == request else { return }
            events = Self.unique(page)
            apply(counts)
            hasMore = page.count == pageSize
            state = .loaded
            await badgeUpdater.setBadgeCount(unreadCount)
        } catch is CancellationError {
            guard isCurrent(owner, activation), requestID == request else { return }
            state = events.isEmpty
                ? .failed("Activity is ready to refresh. Please try again.")
                : .loaded
        } catch {
            guard isCurrent(owner, activation), requestID == request else { return }
            let message = "Mugshot couldn’t refresh activity. Your activity history is unchanged—please try again."
            if events.isEmpty { state = .failed(message) }
            actionError = events.isEmpty ? nil : message
        }
    }

    func loadMore() async {
        guard let owner = accountID, hasMore, !isLoadingMore, let cursor = events.last else { return }
        let activation = activationID
        let expectedRefresh = requestID
        let pageRequest = UUID()
        paginationID = pageRequest
        isLoadingMore = true
        defer {
            if isCurrent(owner, activation), paginationID == pageRequest {
                isLoadingMore = false
                paginationID = nil
            }
        }
        do {
            let page = try await clientFactory(owner).events(pageSize, cursor)
            guard isCurrent(owner, activation), requestID == expectedRefresh,
                  paginationID == pageRequest else { return }
            events = Self.unique(events + page)
            hasMore = page.count == pageSize
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(owner, activation), requestID == expectedRefresh,
                  paginationID == pageRequest else { return }
            actionError = "Mugshot couldn’t load older activity. Please try again."
        }
    }

    func markRead(_ event: MugshotActivityEvent) async {
        guard let owner = accountID,
              let current = events.first(where: { $0.inboxKey == event.inboxKey }), !current.isRead else { return }
        let activation = activationID
        invalidateLoads()
        await serializeWrite(owner: owner, activation: activation) { [self] in
            guard let current = events.first(where: { $0.inboxKey == event.inboxKey }), !current.isRead else { return }
            await performRead(owner: owner, activation: activation, event: current,
                              snapshot: Set([current.inboxKey]))
        }
    }

    func markAllRead() async {
        guard let owner = accountID, hasUnread else { return }
        let activation = activationID
        // Events arriving during this mutation retain their own read state.
        let snapshot = Set(events.filter { !$0.isRead }.map(\.inboxKey))
        invalidateLoads()
        await serializeWrite(owner: owner, activation: activation) { [self] in
            await performRead(owner: owner, activation: activation, event: nil, snapshot: snapshot)
        }
    }

    private func performRead(owner: UUID, activation: UUID, event: MugshotActivityEvent?, snapshot: Set<String>) async {
        invalidateLoads()
        do {
            let client = try clientFactory(owner)
            let remainingSocial: Int
            if let markInboxRead = client.markInboxRead {
                remainingSocial = try await markInboxRead(event?.inboxKey)
            } else {
                guard event?.isReminder != true else {
                    actionError = "That reminder is no longer available. Please refresh Activity."
                    return
                }
                remainingSocial = try await client.markRead(event?.id)
            }
            guard isCurrent(owner, activation) else { return }
            invalidateLoads()
            let readReminders = events.filter { snapshot.contains($0.inboxKey) && !$0.isRead && $0.isReminder }.count
            let unreadReminders = max(inboxUnreadCount - unreadCount - readReminders, 0)
            let timestamp = Date.now.ISO8601Format()
            for index in events.indices where snapshot.contains(events[index].inboxKey) && !events[index].isRead {
                events[index].readAt = timestamp
            }
            unreadCount = max(remainingSocial, 0)
            inboxUnreadCount = unreadCount + (client.unreadOverview == nil ? 0 : unreadReminders)
            actionError = nil
            await reconcileOverview(using: client, owner: owner, activation: activation)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(owner, activation) else { return }
            actionError = event == nil
                ? "Mugshot couldn’t mark all activity as read yet."
                : "Mugshot couldn’t mark that activity as read yet."
        }
    }

    func removePrivateTag(_ event: MugshotActivityEvent) async {
        guard let owner = accountID, event.kind == .tag, event.canRemoveTag,
              let visitID = event.visitID,
              events.contains(where: { $0.inboxKey == event.inboxKey }) else { return }
        let activation = activationID
        invalidateLoads()
        await serializeWrite(owner: owner, activation: activation) { [self] in
            invalidateLoads()
            do {
                let client = try clientFactory(owner)
                guard try await client.removeTag(visitID) else {
                    guard isCurrent(owner, activation) else { return }
                    actionError = "That tag is no longer available."
                    await refresh()
                    return
                }
                guard isCurrent(owner, activation) else { return }
                invalidateLoads()
                events.removeAll { $0.inboxKey == event.inboxKey }
                let request = UUID()
                unreadRequestID = request
                do {
                    let counts = try await Self.unread(using: client)
                    guard isCurrent(owner, activation), unreadRequestID == request else { return }
                    apply(counts)
                    actionError = nil
                    await badgeUpdater.setBadgeCount(unreadCount)
                } catch {
                    guard isCurrent(owner, activation), unreadRequestID == request else { return }
                    actionError = "Your tag was removed, but Mugshot couldn’t refresh the unread badge yet. It will reconcile the next time Activity refreshes."
                }
            } catch is CancellationError {
                return
            } catch {
                guard isCurrent(owner, activation) else { return }
                actionError = "Mugshot couldn’t remove that tag. Your post access did not change—please try again."
            }
        }
    }

    func resolveReminder(_ event: MugshotActivityEvent) async -> ActivityInboxReminder? {
        guard let owner = accountID, event.isReminder else { return nil }
        guard events.contains(where: { $0.inboxKey == event.inboxKey && $0.isReminder }) else {
            actionError = "That reminder is no longer available. Please refresh Activity."
            return nil
        }
        let activation = activationID
        let request = UUID()
        resolutionID = request
        do {
            let client = try clientFactory(owner)
            guard let resolve = client.resolveReminder else {
                actionError = "That reminder is no longer available. Please refresh Activity."
                return nil
            }
            let reminder = try await resolve(event.inboxKey)
            guard isCurrent(owner, activation), resolutionID == request,
                  events.contains(where: { $0.inboxKey == event.inboxKey && $0.isReminder }) else { return nil }
            guard let reminder, reminder.belongs(to: owner, key: event.inboxKey) else {
                actionError = "That reminder is no longer available. Your Journal is still here."
                return nil
            }
            actionError = nil
            return reminder
        } catch is CancellationError {
            return nil
        } catch {
            guard isCurrent(owner, activation), resolutionID == request else { return nil }
            actionError = "Mugshot couldn’t open that reminder yet. Please try again."
            return nil
        }
    }

    func clearActionError() { actionError = nil }

    private func isCurrent(_ owner: UUID, _ activation: UUID) -> Bool {
        accountID == owner && activationID == activation
    }

    private func invalidateLoads() {
        requestID = UUID()
        unreadRequestID = nil
        paginationID = nil
        isLoadingMore = false
        if state == .loading { state = events.isEmpty ? .idle : .loaded }
    }

    private func serializeWrite(owner: UUID, activation: UUID, operation: @escaping @MainActor () async -> Void) async {
        let previous = writeTail
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.isCurrent(owner, activation) else { return }
            await operation()
        }
        writeTail = task
        await task.value
    }

    private func reconcileOverview(using client: ActivityCenterClient, owner: UUID, activation: UUID) async {
        let request = UUID()
        unreadRequestID = request
        if let overview = client.unreadOverview {
            do {
                let counts = try await overview()
                guard isCurrent(owner, activation), unreadRequestID == request else { return }
                apply(counts)
            } catch {
                guard isCurrent(owner, activation), unreadRequestID == request else { return }
                actionError = "Activity was marked as read, but its unread count couldn’t refresh yet. Please refresh Activity."
            }
        }
        guard isCurrent(owner, activation), unreadRequestID == request else { return }
        await badgeUpdater.setBadgeCount(unreadCount)
    }

    private func apply(_ counts: ActivityInboxUnread) {
        unreadCount = max(counts.socialUnreadCount, 0)
        inboxUnreadCount = max(counts.unreadTotal, unreadCount)
    }

    private static func unread(using client: ActivityCenterClient) async throws -> ActivityInboxUnread {
        if let overview = client.unreadOverview { return try await overview() }
        let social = try await client.unreadCount()
        return ActivityInboxUnread(unreadTotal: social, socialUnreadCount: social)
    }

    private static func unique(_ page: [MugshotActivityEvent]) -> [MugshotActivityEvent] {
        var keys = Set<String>()
        return page.filter { keys.insert($0.inboxKey).inserted }
    }
}
