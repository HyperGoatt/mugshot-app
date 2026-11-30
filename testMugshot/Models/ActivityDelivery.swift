import Foundation
@preconcurrency import UserNotifications

enum MugshotActivityKind: String, Codable, CaseIterable {
    case mugsyReminder = "mugsy_reminder"
    case friendPost = "friend_post"
    case tag
    case collaborativeListInvitation = "collaborative_list_invitation"
    case collaborativeListInvitationAccepted = "collaborative_list_invitation_accepted"
    case collaborativeListInvitationDeclined = "collaborative_list_invitation_declined"
    case collaborativeListInvitationCancelled = "collaborative_list_invitation_cancelled"
    case collaborativeListRoleChanged = "collaborative_list_role_changed"
    case collaborativeListMemberRemoved = "collaborative_list_member_removed"
    case collaborativeListMemberLeft = "collaborative_list_member_left"
    case collaborativeListOwnershipTransferred = "collaborative_list_ownership_transferred"
    case collaborativeListDeleted = "collaborative_list_deleted"
    case like
    case comment
    case commentMention = "comment_mention"
    case reaction
    case friendRequest = "friend_request"
    case friendRequestAccepted = "friend_request_accepted"

    var systemImage: String {
        switch self {
        case .mugsyReminder: "bell.fill"
        case .friendPost: "cup.and.saucer.fill"
        case .tag, .commentMention: "at"
        case .collaborativeListInvitation,
             .collaborativeListInvitationAccepted,
             .collaborativeListInvitationDeclined,
             .collaborativeListInvitationCancelled,
             .collaborativeListRoleChanged,
             .collaborativeListMemberRemoved,
             .collaborativeListMemberLeft,
             .collaborativeListOwnershipTransferred,
             .collaborativeListDeleted:
            "rectangle.stack.badge.person.crop.fill"
        case .like: "heart.fill"
        case .comment: "bubble.left.fill"
        case .reaction: "sparkles"
        case .friendRequest: "person.crop.circle.badge.plus"
        case .friendRequestAccepted: "person.2.fill"
        }
    }
}

struct MugshotActivityEvent: Decodable, Identifiable, Equatable {
    let id: UUID
    let kind: MugshotActivityKind
    let actorUserID: UUID?
    let actorDisplayName: String?
    let actorUsername: String
    let actorAvatarURL: String?
    let title: String
    let body: String
    let visitID: UUID?
    let commentID: UUID?
    let cafeListID: UUID?
    let friendRequestID: UUID?
    let deepLink: String
    let canOpenVisit: Bool
    let canRemoveTag: Bool
    let createdAt: String
    var readAt: String?
    var notificationKey: String? = nil
    var reminder: ActivityInboxReminder? = nil

    var inboxKey: String { notificationKey ?? "activity:\(id.uuidString.lowercased())" }
    var isReminder: Bool { kind == .mugsyReminder }

    enum CodingKeys: String, CodingKey {
        case id = "event_id"
        case kind
        case actorUserID = "actor_user_id"
        case actorDisplayName = "actor_display_name"
        case actorUsername = "actor_username"
        case actorAvatarURL = "actor_avatar_url"
        case title
        case body
        case visitID = "visit_id"
        case commentID = "comment_id"
        case cafeListID = "cafe_list_id"
        case friendRequestID = "friend_request_id"
        case deepLink = "deep_link"
        case canOpenVisit = "can_open_visit"
        case canRemoveTag = "can_remove_tag"
        case createdAt = "created_at"
        case readAt = "read_at"
        case notificationKey = "inbox_key"
        case reminder = "reminder_metadata"
    }

    var displayName: String {
        if isReminder { return "Mugsy" }
        let trimmed = actorDisplayName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed! : "@\(actorUsername)"
    }

    var createdDate: Date {
        ActivityDateParser.date(from: createdAt) ?? .distantPast
    }

    var isRead: Bool { readAt != nil }

    var destination: ActivityDeepLinkDestination? {
        guard let url = URL(string: deepLink) else { return nil }
        return ActivityDeepLinkDestination.resolve(url)
    }
}

extension MugshotActivityEvent {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(MugshotActivityKind.self, forKey: .kind)
        let actor = try c.decodeIfPresent(UUID.self, forKey: .actorUserID)
        let username = try c.decode(String.self, forKey: .actorUsername)
        let reminder = try c.decodeIfPresent(ActivityInboxReminder.self, forKey: .reminder)
        let key = try c.decodeIfPresent(String.self, forKey: .notificationKey)
        guard kind == .mugsyReminder ? (actor == nil && reminder != nil && key == reminder?.inboxKey)
            : (actor != nil && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && reminder == nil) else {
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "Invalid activity actor or reminder binding")
        }
        self.init(id: try c.decode(UUID.self, forKey: .id), kind: kind, actorUserID: actor,
            actorDisplayName: try c.decodeIfPresent(String.self, forKey: .actorDisplayName), actorUsername: username,
            actorAvatarURL: try c.decodeIfPresent(String.self, forKey: .actorAvatarURL),
            title: try c.decode(String.self, forKey: .title), body: try c.decode(String.self, forKey: .body),
            visitID: try c.decodeIfPresent(UUID.self, forKey: .visitID), commentID: try c.decodeIfPresent(UUID.self, forKey: .commentID),
            cafeListID: try c.decodeIfPresent(UUID.self, forKey: .cafeListID), friendRequestID: try c.decodeIfPresent(UUID.self, forKey: .friendRequestID),
            deepLink: try c.decode(String.self, forKey: .deepLink), canOpenVisit: try c.decode(Bool.self, forKey: .canOpenVisit),
            canRemoveTag: try c.decode(Bool.self, forKey: .canRemoveTag), createdAt: try c.decode(String.self, forKey: .createdAt),
            readAt: try c.decodeIfPresent(String.self, forKey: .readAt), notificationKey: key, reminder: reminder)
    }
}

struct ActivityNotificationPreferences: Codable, Equatable {
    var pushEnabled: Bool
    var friendPosts: Bool
    var tags: Bool
    var collaborativeListInvitations: Bool
    var likes: Bool
    var comments: Bool
    var reactions: Bool
    var friendRequests: Bool
    let updatedAt: String?

    static let alphaDefaults = ActivityNotificationPreferences(
        pushEnabled: true,
        friendPosts: true,
        tags: true,
        collaborativeListInvitations: true,
        likes: true,
        comments: true,
        reactions: true,
        friendRequests: true,
        updatedAt: nil
    )

    enum CodingKeys: String, CodingKey {
        case pushEnabled = "push_enabled"
        case friendPosts = "friend_posts"
        case tags
        case collaborativeListInvitations = "collaborative_list_invitations"
        case likes
        case comments
        case reactions
        case friendRequests = "friend_requests"
        case updatedAt = "updated_at"
    }
}

enum ActivityDeepLinkDestination: Codable, Hashable {
    case center
    case visit(UUID)
    case profile(UUID)
    case collaborativeLists
    case moderation

    static func resolve(_ url: URL) -> ActivityDeepLinkDestination? {
        guard url.scheme?.lowercased() == "mugshot",
              url.host?.lowercased() == "activity" else { return nil }
        if URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.contains(where: { $0.name == "screen" && $0.value == "moderation" }) == true { return .moderation }
        let components = url.pathComponents.filter { $0 != "/" }
        guard let first = components.first else { return .center }
        switch first.lowercased() {
        case "visit":
            guard components.count == 2, let id = UUID(uuidString: components[1]) else {
                return nil
            }
            return .visit(id)
        case "people":
            guard components.count == 2, let id = UUID(uuidString: components[1]) else {
                return nil
            }
            return .profile(id)
        case "lists":
            return components.count == 1 ? .collaborativeLists : nil
        default:
            return nil
        }
    }

    var url: URL {
        switch self {
        case .center:
            URL(string: "mugshot://activity")!
        case .visit(let id):
            URL(string: "mugshot://activity/visit/\(id.uuidString.lowercased())")!
        case .profile(let id):
            URL(string: "mugshot://activity/people/\(id.uuidString.lowercased())")!
        case .moderation:
            URL(string: "mugshot://activity?screen=moderation")!
        case .collaborativeLists:
            URL(string: "mugshot://activity/lists")!
        }
    }
}

struct PendingActivityRoute: Codable, Equatable, Identifiable {
    let id: UUID
    let accountID: UUID
    let destination: ActivityDeepLinkDestination
    let source: ActivityOpenSource?

    init(
        id: UUID = UUID(),
        accountID: UUID,
        destination: ActivityDeepLinkDestination,
        source: ActivityOpenSource? = nil
    ) {
        self.id = id
        self.accountID = accountID
        self.destination = destination
        self.source = source
    }
}

struct ActivityPushRouteEnvelope: Equatable {
    let accountID: UUID
    let destination: ActivityDeepLinkDestination

    static func resolve(userInfo: [AnyHashable: Any]) -> ActivityPushRouteEnvelope? {
        guard let payload = userInfo["mugshot"] as? [String: Any],
              let rawRecipient = payload["recipient_id"] as? String,
              let accountID = UUID(uuidString: rawRecipient),
              let rawLink = payload["deep_link"] as? String,
              let url = URL(string: rawLink),
              let destination = ActivityDeepLinkDestination.resolve(url) else {
            return nil
        }
        return ActivityPushRouteEnvelope(
            accountID: accountID,
            destination: destination
        )
    }
}

enum ActivityPushEnvironment: String, Codable, Equatable {
    case sandbox
    case production
}

struct BackendCapabilitiesV1: Decodable, Equatable {
    let contractVersion: Int
    let schemaRelease: String
    let capabilities: Capabilities

    struct Capabilities: Decodable, Equatable {
        let activityCenter: Bool
        let notificationPreferences: Bool
        let pushRegistration: Bool
        let pushBadgeSync: Bool

        enum CodingKeys: String, CodingKey {
            case activityCenter = "activity_center"
            case notificationPreferences = "notification_preferences"
            case pushRegistration = "push_registration"
            case pushBadgeSync = "push_badge_sync"
        }
    }

    enum CodingKeys: String, CodingKey {
        case contractVersion = "contract_version"
        case schemaRelease = "schema_release"
        case capabilities
    }

    var supportsActivityPushV3: Bool {
        contractVersion == 1
            && capabilities.activityCenter
            && capabilities.notificationPreferences
            && capabilities.pushRegistration
            && capabilities.pushBadgeSync
    }
}

enum ActivityPushCapability: Equatable {
    case unavailable(String)
    case configured(environment: ActivityPushEnvironment)

    var isConfigured: Bool {
        if case .configured = self { true } else { false }
    }
}

enum ActivityPushPermissionState: String, Equatable {
    case unsupported
    case notRequested
    case denied
    case authorized
    case provisional
    case unavailable

    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notRequested
        case .denied: self = .denied
        case .authorized: self = .authorized
        case .provisional, .ephemeral: self = .provisional
        @unknown default: self = .unsupported
        }
    }
}

enum ActivityPushBackendState: Equatable {
    case unchecked
    case checking
    case available(schemaRelease: String)
    case unavailable(String)
}

enum ActivityRegistrationState: Equatable {
    case idle
    case registering
    case registered
    case failed(String)
}

enum ActivityCenterLoadState: Equatable {
    case idle
    case loading
    case loaded
    case failed(String)
}

private enum ActivityDateParser {
    private static let lock = NSLock()
    private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let standard: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func date(from value: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return fractional.date(from: value) ?? standard.date(from: value)
    }
}
