import Combine
import Foundation
import Supabase

final class ActivityService {
    private let client: SupabaseClient
    private let legacySession: URLSession
    private let legacyConfiguration: SupabaseConfiguration?
    private static let defaultLegacySession = URLSession(configuration: SupabaseClientProvider.requestConfiguration())

    init(client: SupabaseClient, legacySession: URLSession? = nil, legacyConfiguration: SupabaseConfiguration? = nil) {
        self.client = client
        self.legacySession = legacySession ?? Self.defaultLegacySession
        self.legacyConfiguration = legacyConfiguration
    }

    /// Older RPCs cannot validate the expected-owner header. A dedicated
    /// transport freezes the verified bearer instead of letting the shared
    /// SDK adapt this legacy call to a different account during an await.
    private func legacyAccountClient(accountID: UUID) async throws -> PostgrestClient {
        try requireAccount(accountID)
        let session = try await client.auth.session
        try requireAccount(accountID)
        guard session.user.id == accountID, !session.isExpired else { throw ActivityServiceError.accountScopeChanged }
        let configuration = try legacyConfiguration ?? SupabaseConfiguration.load()
        return PostgrestClient(url: configuration.url.appendingPathComponent("rest/v1"),
            headers: ["apikey": configuration.publishableKey, "Authorization": "Bearer \(session.accessToken)",
                      "x-mugshot-account-id": accountID.uuidString.lowercased()],
            fetch: { [legacySession] request in try await legacySession.data(for: request) })
    }

    func events(
        accountID: UUID,
        limit: Int = 30,
        before event: MugshotActivityEvent? = nil
    ) async throws -> [MugshotActivityEvent] {
        try requireAccount(accountID)
        let events: [MugshotActivityEvent]
        do {
            events = try await client.rpc("list_activity_inbox_v1", params: ActivityInboxListParameters(
                pLimit: min(max(limit, 1), 50), pBeforeCreatedAt: event?.createdAt,
                pBeforeID: event?.id, pBeforeInboxKey: event?.inboxKey))
                .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            do {
                let frozenClient = try await legacyAccountClient(accountID: accountID)
                events = try await frozenClient.rpc("list_activity_events_v1", params: ActivityListParameters(
                    pLimit: min(max(limit, 1), 50), pBeforeCreatedAt: event?.createdAt, pBeforeID: event?.id))
                    .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
            } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
                events = try await legacyEvents(accountID: accountID, limit: limit, before: event)
            }
        }
        guard events.allSatisfy({ !$0.isReminder || ($0.reminder?.recipientID == accountID && $0.reminder?.inboxKey == $0.inboxKey) }) else {
            throw ActivityServiceError.accountScopeChanged
        }
        try requireAccount(accountID)
        return events
    }

    func unreadCount(accountID: UUID) async throws -> Int {
        try requireAccount(accountID)
        let count: Int
        do {
            let frozenClient = try await legacyAccountClient(accountID: accountID)
            count = try await frozenClient.rpc(
                "activity_unread_count_v1"
            ).setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            count = try await legacyUnreadCount(accountID: accountID)
        }
        try requireAccount(accountID)
        return count
    }

    @discardableResult
    func markRead(eventID: UUID?, accountID: UUID) async throws -> Int {
        try requireAccount(accountID)
        do {
            // Legacy RPC returns rows updated, not the remaining unread count.
            let frozenClient = try await legacyAccountClient(accountID: accountID)
            let _: Int = try await frozenClient.rpc("mark_activity_read_v1", params: ActivityReadParameters(pEventID: eventID))
                .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            return try await markLegacyRead(eventID: eventID, accountID: accountID)
        }
        try requireAccount(accountID)
        return try await unreadCount(accountID: accountID)
    }

    func inboxUnreadOverview(accountID: UUID) async throws -> ActivityInboxUnread {
        try requireAccount(accountID)
        do {
            let overview: ActivityInboxUnread = try await client.rpc("get_activity_inbox_unread_v1")
                .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
            try requireAccount(accountID)
            return overview
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            let count = try await unreadCount(accountID: accountID)
            return .init(unreadTotal: count, socialUnreadCount: count)
        }
    }

    func markInboxRead(key: String?, accountID: UUID) async throws -> Int {
        try requireAccount(accountID)
        do {
            let remaining: Int = try await client.rpc("mark_activity_inbox_read_v1", params: ActivityInboxKeyParameters(pInboxKey: key))
                .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
            try requireAccount(accountID)
            return remaining
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            if let key {
                guard key.hasPrefix("activity:"), let id = UUID(uuidString: String(key.dropFirst(9))) else { return try await unreadCount(accountID: accountID) }
                return try await markRead(eventID: id, accountID: accountID)
            }
            return try await markRead(eventID: nil, accountID: accountID)
        }
    }

    func resolveInboxReminder(key: String, accountID: UUID) async throws -> ActivityInboxReminder? {
        try requireAccount(accountID)
        let result: ActivityInboxReminder? = try await client.rpc("get_activity_inbox_destination_v1", params: ActivityInboxKeyParameters(pInboxKey: key))
            .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
        try requireAccount(accountID)
        guard let result, result.belongs(to: accountID, key: key) else { return nil }
        return result
    }

    func recordNearbyInboxReceipt(permitID: UUID, deviceID: UUID, accountID: UUID, enqueuedAt: Date = .now) async throws -> Bool {
        try requireAccount(accountID)
        let recorded: Bool = try await client.rpc("record_activity_inbox_nearby_v1", params: ActivityInboxNearbyParameters(pPermitID: permitID, pDeviceID: deviceID, pEnqueuedAt: enqueuedAt))
            .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased()).execute().value
        try requireAccount(accountID)
        return recorded
    }

    private func legacyEvents(
        accountID: UUID,
        limit: Int,
        before event: MugshotActivityEvent?
    ) async throws -> [MugshotActivityEvent] {
        let requestedLimit = min(max(limit, 1), 50)
        let sourcePageSize = 50
        var cursorCreatedAt = event?.createdAt
        var cursorID = event?.id
        var visibleEvents: [MugshotActivityEvent] = []

        while visibleEvents.count < requestedLimit {
            let query = client
                .from("notifications_with_actor")
                .select(LegacyActivityNotification.columns)
                .eq("user_id", value: accountID.uuidString)

            if let cursorCreatedAt, let cursorID {
                _ = query.or(
                    "created_at.lt.\(cursorCreatedAt),and(created_at.eq.\(cursorCreatedAt),id.lt.\(cursorID.uuidString))"
                )
            }

            let rows: [LegacyActivityNotification] = try await query
                .order("created_at", ascending: false)
                .order("id", ascending: false)
                .limit(sourcePageSize)
                .execute()
                .value
            guard !rows.isEmpty else { break }

            let blockedActorIDs = try await legacyBlockedActorIDs(
                Set(rows.map(\.actorUserID)),
                accountID: accountID
            )
            visibleEvents.append(contentsOf: rows
                .filter { !blockedActorIDs.contains($0.actorUserID) }
                .compactMap(\.activityEvent))

            guard rows.count == sourcePageSize,
                  let lastRow = rows.last else { break }
            cursorCreatedAt = lastRow.createdAt
            cursorID = lastRow.id
        }

        return Array(visibleEvents.prefix(requestedLimit))
    }

    private func legacyUnreadCount(accountID: UUID) async throws -> Int {
        let pageSize = 500
        var offset = 0
        var visibleUnreadCount = 0

        while true {
            let rows: [LegacyUnreadActivityNotification] = try await client
                .from("notifications")
                .select("id, actor_user_id")
                .eq("user_id", value: accountID.uuidString)
                .is("read_at", value: nil)
                .order("id", ascending: true)
                .range(from: offset, to: offset + pageSize - 1)
                .execute()
                .value
            let blockedActorIDs = try await legacyBlockedActorIDs(
                Set(rows.map(\.actorUserID)),
                accountID: accountID
            )
            visibleUnreadCount += rows.reduce(into: 0) { count, row in
                if !blockedActorIDs.contains(row.actorUserID) {
                    count += 1
                }
            }
            guard rows.count == pageSize else { return visibleUnreadCount }
            offset += rows.count
        }
    }

    /// The legacy notification view predates block-trigger cleanup. Recheck
    /// every actor through the caller-bound pairwise helper before showing or
    /// counting a historical event. An unresolved check throws, so blocked
    /// content never reappears merely because the compatibility path is active.
    private func legacyBlockedActorIDs(
        _ actorIDs: Set<UUID>,
        accountID: UUID
    ) async throws -> Set<UUID> {
        let actors = Array(actorIDs)
        guard !actors.isEmpty else { return [] }
        let maximumConcurrentChecks = 8
        let activityClient = client
        var nextIndex = 0
        var blockedActorIDs = Set<UUID>()

        return try await withThrowingTaskGroup(
            of: LegacyActorBlockResult.self
        ) { group in
            while nextIndex < min(maximumConcurrentChecks, actors.count) {
                let actorID = actors[nextIndex]
                nextIndex += 1
                group.addTask { [activityClient] in
                    let isBlocked: Bool = try await activityClient.rpc(
                        "is_blocked_between",
                        params: LegacyActorBlockParameters(
                            accountID: accountID,
                            actorID: actorID
                        )
                    ).execute().value
                    return LegacyActorBlockResult(
                        actorID: actorID,
                        isBlocked: isBlocked
                    )
                }
            }

            while let result = try await group.next() {
                if result.isBlocked {
                    blockedActorIDs.insert(result.actorID)
                }
                if nextIndex < actors.count {
                    let actorID = actors[nextIndex]
                    nextIndex += 1
                    group.addTask { [activityClient] in
                        let isBlocked: Bool = try await activityClient.rpc(
                            "is_blocked_between",
                            params: LegacyActorBlockParameters(
                                accountID: accountID,
                                actorID: actorID
                            )
                        ).execute().value
                        return LegacyActorBlockResult(
                            actorID: actorID,
                            isBlocked: isBlocked
                        )
                    }
                }
            }
            return blockedActorIDs
        }
    }

    private func markLegacyRead(eventID: UUID?, accountID: UUID) async throws -> Int {
        let query = try client
            .from("notifications")
            .update(LegacyActivityReadUpdate(readAt: ISO8601DateFormatter().string(from: Date())))
            .eq("user_id", value: accountID.uuidString)
        if let eventID {
            _ = query.eq("id", value: eventID.uuidString)
        }
        try await query.execute()
        return try await legacyUnreadCount(accountID: accountID)
    }

    func preferences(accountID: UUID) async throws -> ActivityNotificationPreferences {
        try requireAccount(accountID)
        let preferences: ActivityNotificationPreferences
        do {
            preferences = try await client.rpc(
                "get_notification_preferences_v1"
            ).execute().value
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw ActivityServiceError.notificationPreferencesUnavailable
        }
        try requireAccount(accountID)
        return preferences
    }

    func backendCapabilities(accountID: UUID) async throws -> BackendCapabilitiesV1 {
        try requireAccount(accountID)
        let capabilities: BackendCapabilitiesV1
        do {
            capabilities = try await client.rpc(
                "get_backend_capabilities_v1"
            ).execute().value
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw ActivityServiceError.backendCapabilitiesUnavailable
        }
        try requireAccount(accountID)
        guard capabilities.contractVersion == 1 else {
            throw ActivityServiceError.backendCapabilitiesMalformed
        }
        return capabilities
    }

    func savePreferences(
        _ preferences: ActivityNotificationPreferences,
        accountID: UUID
    ) async throws -> ActivityNotificationPreferences {
        try requireAccount(accountID)
        let saved: ActivityNotificationPreferences
        do {
            saved = try await client.rpc(
                "set_notification_preferences_v1",
                params: ActivityPreferenceParameters(preferences)
            ).execute().value
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw ActivityServiceError.notificationPreferencesUnavailable
        }
        try requireAccount(accountID)
        return saved
    }

    func removeTag(visitID: UUID, accountID: UUID) async throws -> Bool {
        try requireAccount(accountID)
        let removed: Bool = try await client.rpc(
            "remove_self_visit_tag_v1",
            params: ["p_visit_id": visitID]
        ).execute().value
        try requireAccount(accountID)
        return removed
    }

    func registerDevice(
        installationID: UUID,
        pushToken: String,
        environment: ActivityPushEnvironment,
        supportsBadgeSync: Bool,
        accountID: UUID
    ) async throws {
        try requireAccount(accountID)
        do {
            try await client.rpc(
                "register_user_device_v3",
                params: ActivityDeviceRegistrationParameters(
                    pDeviceID: installationID,
                    pPushToken: pushToken,
                    pEnvironment: environment.rawValue,
                    pSupportsBadgeSync: supportsBadgeSync
                )
            ).execute()
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw ActivityServiceError.pushRegistrationUnavailable
        }
        try requireAccount(accountID)
    }

    func claimDeviceInstallation(
        installationID: UUID,
        knownPushToken: String?,
        environment: ActivityPushEnvironment,
        accountID: UUID
    ) async throws {
        try requireAccount(accountID)
        do {
            try await client.rpc(
                "claim_user_device_installation_v2",
                params: ActivityDeviceClaimParameters(
                    pDeviceID: installationID,
                    pEnvironment: environment.rawValue,
                    pKnownPushToken: knownPushToken
                )
            ).execute()
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw ActivityServiceError.pushRegistrationUnavailable
        }
        try requireAccount(accountID)
    }

    func unregisterDevice(installationID: UUID, accountID: UUID) async throws {
        try requireAccount(accountID)
        do {
            try await client.rpc(
                "unregister_user_device_v2",
                params: ["p_device_id": installationID]
            ).execute()
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw ActivityServiceError.pushRegistrationUnavailable
        }
        try requireAccount(accountID)
    }

    private func requireAccount(_ expectedAccountID: UUID) throws {
        try Self.validateAccountScope(
            currentUserID: client.auth.currentUser?.id,
            expectedAccountID: expectedAccountID
        )
    }

    static func validateAccountScope(
        currentUserID: UUID?,
        expectedAccountID: UUID
    ) throws {
        guard currentUserID == expectedAccountID else {
            throw ActivityServiceError.accountScopeChanged
        }
    }
}

extension ActivityService {
    /// The existing RPC and participant RLS use auth.uid(), so freeze the
    /// bearer just as we do for other legacy Activity operations.
    func sendPost(_ visitID: UUID, from accountID: UUID, to recipient: UUID, note: String) async throws {
        struct Parameters: Encodable {
            let p_recipient_id: UUID
            let p_target_kind = "visit"
            let p_target_id: UUID
            let p_note: String
        }
        let api = try await legacyAccountClient(accountID: accountID)
        try Task.checkCancellation()
        try requireAccount(accountID)
        let receipt: TrustedRecommendation = try await api.rpc("send_trusted_recommendation",
            params: Parameters(p_recipient_id: recipient, p_target_id: visitID, p_note: note)
        ).execute().value
        try requireAccount(accountID)
        guard SharedPost.confirms(receipt, sender: accountID, recipient: recipient, visit: visitID) else {
            throw ActivityServiceError.accountScopeChanged
        }
    }

    func sharedPosts(_ request: SharedPostList.Request) async throws -> [SharedPost] {
        struct Title: Decodable {
            let id: UUID
            let user_id: UUID
            let drink_subtype: String?
            let drink_type_custom: String?
            let drink_type: String?
            var drink: String {
                drink_subtype?.remoteTrimmedNonEmpty ?? drink_type_custom?.remoteTrimmedNonEmpty
                    ?? drink_type?.remoteTrimmedNonEmpty ?? "Sip"
            }
        }
        struct Person: Decodable { let id: UUID; let username: String }
        let api = try await legacyAccountClient(accountID: request.account)
        let received = request.folder == .received
        let query = api.from("trusted_recommendations")
            .select("id,sender_id,recipient_id,target_kind,target_visit_id,note,status,created_at,updated_at")
            .eq("target_kind", value: "visit")
            .eq(received ? "recipient_id" : "sender_id", value: request.account.uuidString)
        if received { _ = query.neq("status", value: "dismissed") }
        let items: [TrustedRecommendation] = try await query
            .order("created_at", ascending: false).order("id", ascending: false)
            .range(from: request.offset, to: request.offset + SharedPostList.pageSize)
            .execute().value
        try requireAccount(request.account)
        try Task.checkCancellation()
        let rows = items.compactMap { SharedPost($0, account: request.account, folder: request.folder) }
        guard !rows.isEmpty else { return [] }

        // A sent receipt can outlive access. Resolve only the current,
        // authorized drink label and usernames. Never reuse the sender's copy.
        let titles: [Title] = try await api.from("visits")
            .select("id,user_id,drink_subtype,drink_type_custom,drink_type")
            .in("id", values: Array(Set(rows.map(\.visitID))).map(\.uuidString))
            .execute().value
        try requireAccount(request.account)
        try Task.checkCancellation()
        let ids = Set(rows.map(\.peerID) + titles.map(\.user_id))
        let people: [Person] = try await api.from("users").select("id,username")
            .in("id", values: ids.map(\.uuidString)).execute().value
        try requireAccount(request.account)
        let handles = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.username) })
        return rows.map { row in
            var result = row
            result.peerUsername = handles[row.peerID]
            if let title = titles.first(where: { $0.id == row.visitID }) {
                result.drink = title.drink
                result.authorUsername = handles[title.user_id]
            }
            return result
        }
    }
}

private struct ActivityDeviceClaimParameters: Encodable {
    let pDeviceID: UUID
    let pEnvironment: String
    let pKnownPushToken: String?

    enum CodingKeys: String, CodingKey {
        case pDeviceID = "p_device_id"
        case pEnvironment = "p_environment"
        case pKnownPushToken = "p_known_push_token"
    }
}

enum ActivityServiceError: LocalizedError, Equatable {
    case accountScopeChanged
    case backendCapabilitiesUnavailable
    case backendCapabilitiesMalformed
    case notificationPreferencesUnavailable
    case pushRegistrationUnavailable

    var errorDescription: String? {
        switch self {
        case .accountScopeChanged:
            "The signed-in account changed before Mugshot could finish refreshing activity."
        case .backendCapabilitiesUnavailable:
            "Mugshot’s backend capability contract is unavailable."
        case .backendCapabilitiesMalformed:
            "Mugshot’s backend capability contract could not be verified."
        case .notificationPreferencesUnavailable:
            "Push preferences aren’t available in this Mugshot backend yet."
        case .pushRegistrationUnavailable:
            "Push registration isn’t available in this Mugshot backend yet."
        }
    }
}

struct ActivityCenterClient {
    var events: (_ limit: Int, _ before: MugshotActivityEvent?) async throws -> [MugshotActivityEvent]
    var unreadCount: () async throws -> Int
    var markRead: (_ eventID: UUID?) async throws -> Int
    var removeTag: (_ visitID: UUID) async throws -> Bool
    var unreadOverview: (() async throws -> ActivityInboxUnread)? = nil
    var markInboxRead: ((String?) async throws -> Int)? = nil
    var resolveReminder: ((String) async throws -> ActivityInboxReminder?)? = nil

    static func live(accountID: UUID) throws -> ActivityCenterClient {
        let service = ActivityService(client: try SupabaseClientProvider.shared.client())
        return ActivityCenterClient(
            events: {
                try await service.events(
                    accountID: accountID,
                    limit: $0,
                    before: $1
                )
            },
            unreadCount: { try await service.unreadCount(accountID: accountID) },
            markRead: {
                try await service.markRead(eventID: $0, accountID: accountID)
            },
            removeTag: {
                try await service.removeTag(visitID: $0, accountID: accountID)
            },
            unreadOverview: { try await service.inboxUnreadOverview(accountID: accountID) },
            markInboxRead: { try await service.markInboxRead(key: $0, accountID: accountID) },
            resolveReminder: { try await service.resolveInboxReminder(key: $0, accountID: accountID) }
        )
    }
}

@MainActor
final class ActivityDeepLinkRouter: ObservableObject {
    static let shared = ActivityDeepLinkRouter()
    private static let storageKey = "MugshotActivity.pendingRoute.v1"

    @Published private(set) var pendingRoute: PendingActivityRoute?
    private let defaults: UserDefaults
    private var activeAccountID: UUID?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey) {
            pendingRoute = try? JSONDecoder().decode(PendingActivityRoute.self, from: data)
        }
    }

    func activate(accountID: UUID?) {
        activeAccountID = accountID
        // A nil account while session restoration is checking or temporarily
        // unavailable is not proof that the owner signed out. Keep the route
        // until the app has either restored its owner or resolved sign-out.
        guard let accountID else { return }
        guard let route = pendingRoute else { return }
        guard route.accountID == accountID else {
            clear()
            return
        }
    }

    func deactivateForSignedOutSession() {
        activeAccountID = nil
        clear()
    }

    @discardableResult
    func enqueue(
        url: URL,
        accountID: UUID,
        source: ActivityOpenSource = .deepLink
    ) -> Bool {
        guard activeAccountID == nil || activeAccountID == accountID else { return false }
        guard let destination = ActivityDeepLinkDestination.resolve(url) else { return false }
        enqueue(destination, accountID: accountID, source: source)
        return true
    }

    func enqueue(
        _ destination: ActivityDeepLinkDestination,
        accountID: UUID,
        source: ActivityOpenSource? = nil
    ) {
        guard activeAccountID == nil || activeAccountID == accountID else { return }
        let route = PendingActivityRoute(
            accountID: accountID,
            destination: destination,
            source: source
        )
        pendingRoute = route
        if let data = try? JSONEncoder().encode(route) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    func consume(_ route: PendingActivityRoute, accountID: UUID) {
        guard route.id == pendingRoute?.id,
              route.accountID == accountID,
              activeAccountID == accountID else { return }
        clear()
    }

    /// Account teardown must not erase a route owned by a different account
    /// that may already be staged in the same defaults suite.
    func clear(accountID: UUID) {
        guard pendingRoute?.accountID == accountID else { return }
        clear()
    }

    func clear() {
        pendingRoute = nil
        defaults.removeObject(forKey: Self.storageKey)
    }
}

struct LegacyActivityNotification: Decodable, Equatable {
    static let columns = """
    id, user_id, actor_user_id, type, visit_id, comment_id, created_at, read_at, actor_username, actor_display_name, actor_avatar_url
    """

    let id: UUID
    let userID: UUID
    let actorUserID: UUID
    let type: String
    let visitID: UUID?
    let commentID: UUID?
    let createdAt: String
    let readAt: String?
    let actorUsername: String
    let actorDisplayName: String?
    let actorAvatarURL: String?

    enum CodingKeys: String, CodingKey {
        case id, type
        case userID = "user_id"
        case actorUserID = "actor_user_id"
        case visitID = "visit_id"
        case commentID = "comment_id"
        case createdAt = "created_at"
        case readAt = "read_at"
        case actorUsername = "actor_username"
        case actorDisplayName = "actor_display_name"
        case actorAvatarURL = "actor_avatar_url"
    }

    var activityEvent: MugshotActivityEvent? {
        guard let kind else { return nil }
        let label = actorDisplayName.flatMap { value -> String? in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
            ?? "@\(actorUsername)"
        let copy = activityCopy(kind: kind, actorLabel: label)
        let opensVisit = visitID != nil && [
            MugshotActivityKind.friendPost,
            .like,
            .comment,
            .commentMention
        ].contains(kind)
        let deepLink: String
        if opensVisit, let visitID {
            deepLink = "mugshot://activity/visit/\(visitID.uuidString)"
        } else if kind == .friendRequest || kind == .friendRequestAccepted {
            deepLink = "mugshot://activity/people/\(actorUserID.uuidString)"
        } else {
            deepLink = "mugshot://activity"
        }

        return MugshotActivityEvent(
            id: id,
            kind: kind,
            actorUserID: actorUserID,
            actorDisplayName: actorDisplayName,
            actorUsername: actorUsername,
            actorAvatarURL: actorAvatarURL,
            title: copy.title,
            body: copy.body,
            visitID: visitID,
            commentID: commentID,
            cafeListID: nil,
            friendRequestID: nil,
            deepLink: deepLink,
            canOpenVisit: opensVisit,
            canRemoveTag: false,
            createdAt: createdAt,
            readAt: readAt
        )
    }

    private var kind: MugshotActivityKind? {
        switch type.lowercased() {
        case "like": .like
        case "comment", "reply": .comment
        case "mention": .commentMention
        case "friend_request": .friendRequest
        case "friend_accept", "friend_request_accepted", "follow": .friendRequestAccepted
        case "new_visit_from_friend": .friendPost
        default: nil
        }
    }

    private func activityCopy(
        kind: MugshotActivityKind,
        actorLabel: String
    ) -> (title: String, body: String) {
        switch kind {
        case .friendPost:
            ("\(actorLabel) posted a MugShot", "A fresh friend sip is waiting in Feed.")
        case .like:
            ("\(actorLabel) liked your MugShot", "Your sip got a little love.")
        case .comment:
            ("\(actorLabel) joined the conversation", "There is a new comment on your MugShot.")
        case .commentMention:
            ("\(actorLabel) mentioned you", "You were mentioned in a MugShot conversation.")
        case .friendRequest:
            ("\(actorLabel) wants to connect", "You have a new friend request.")
        case .friendRequestAccepted:
            ("\(actorLabel) accepted your request", "You are friends on Mugshot now.")
        default:
            ("New activity", "Open Mugshot to see what changed.")
        }
    }
}

private struct LegacyUnreadActivityNotification: Decodable {
    let id: UUID
    let actorUserID: UUID

    enum CodingKeys: String, CodingKey {
        case id
        case actorUserID = "actor_user_id"
    }
}

private struct LegacyActorBlockParameters: Encodable, Sendable {
    let accountID: UUID
    let actorID: UUID

    enum CodingKeys: String, CodingKey {
        case accountID = "p_first"
        case actorID = "p_second"
    }
}

private struct LegacyActorBlockResult: Sendable {
    let actorID: UUID
    let isBlocked: Bool
}

private struct LegacyActivityReadUpdate: Encodable {
    let readAt: String

    enum CodingKeys: String, CodingKey {
        case readAt = "read_at"
    }
}

private struct ActivityListParameters: Encodable {
    let pLimit: Int
    let pBeforeCreatedAt: String?
    let pBeforeID: UUID?

    enum CodingKeys: String, CodingKey {
        case pLimit = "p_limit"
        case pBeforeCreatedAt = "p_before_created_at"
        case pBeforeID = "p_before_id"
    }
}

private struct ActivityReadParameters: Encodable {
    let pEventID: UUID?

    enum CodingKeys: String, CodingKey {
        case pEventID = "p_event_id"
    }
}

private struct ActivityDeviceRegistrationParameters: Encodable {
    let pDeviceID: UUID
    let pPushToken: String
    let pEnvironment: String
    let pSupportsBadgeSync: Bool

    enum CodingKeys: String, CodingKey {
        case pDeviceID = "p_device_id"
        case pPushToken = "p_push_token"
        case pEnvironment = "p_environment"
        case pSupportsBadgeSync = "p_supports_badge_sync"
    }
}

private struct ActivityPreferenceParameters: Encodable {
    let pPushEnabled: Bool
    let pFriendPosts: Bool
    let pTags: Bool
    let pCollaborativeListInvitations: Bool
    let pLikes: Bool
    let pComments: Bool
    let pReactions: Bool
    let pFriendRequests: Bool

    init(_ preferences: ActivityNotificationPreferences) {
        pPushEnabled = preferences.pushEnabled
        pFriendPosts = preferences.friendPosts
        pTags = preferences.tags
        pCollaborativeListInvitations = preferences.collaborativeListInvitations
        pLikes = preferences.likes
        pComments = preferences.comments
        pReactions = preferences.reactions
        pFriendRequests = preferences.friendRequests
    }

    enum CodingKeys: String, CodingKey {
        case pPushEnabled = "p_push_enabled"
        case pFriendPosts = "p_friend_posts"
        case pTags = "p_tags"
        case pCollaborativeListInvitations = "p_collaborative_list_invitations"
        case pLikes = "p_likes"
        case pComments = "p_comments"
        case pReactions = "p_reactions"
        case pFriendRequests = "p_friend_requests"
    }
}

private struct ActivityInboxListParameters: Encodable {
    let pLimit: Int
    let pBeforeCreatedAt: String?
    let pBeforeID: UUID?
    let pBeforeInboxKey: String?
    enum CodingKeys: String, CodingKey {
        case pLimit = "p_limit", pBeforeCreatedAt = "p_before_created_at"
        case pBeforeID = "p_before_id", pBeforeInboxKey = "p_before_inbox_key"
    }
}
private struct ActivityInboxKeyParameters: Encodable {
    let pInboxKey: String?
    enum CodingKeys: String, CodingKey { case pInboxKey = "p_inbox_key" }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let pInboxKey { try c.encode(pInboxKey, forKey: .pInboxKey) }
        else { try c.encodeNil(forKey: .pInboxKey) }
    }
}
private struct ActivityInboxNearbyParameters: Encodable {
    let pPermitID: UUID
    let pDeviceID: UUID
    let pEnqueuedAt: Date
    enum CodingKeys: String, CodingKey { case pPermitID = "p_permit_id", pDeviceID = "p_device_id", pEnqueuedAt = "p_enqueued_at" }
}
