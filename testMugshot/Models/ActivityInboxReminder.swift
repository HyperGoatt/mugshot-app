import Foundation

/// Only the owner-scoped inbox resolver authorizes a destination. Listing or
/// reading a reminder never records a notification open.
struct ActivityInboxReminder: Codable, Equatable, Identifiable {
    var id: String { inboxKey }
    enum Source: String, Codable { case mugsy, reflection, nearby }
    let source: Source
    let occurrenceID: UUID
    let recipientID: UUID
    let deepLink: String
    let expiresAt: Date
    let family: String
    let weekEnd: Date?
    let memoryID: UUID?
    let inboxKey: String
    var templateID: String? = nil

    enum CodingKeys: String, CodingKey {
        case source, family
        case occurrenceID = "occurrence_id", recipientID = "recipient_id"
        case deepLink = "deep_link", expiresAt = "expires_at"
        case weekEnd = "week_end", memoryID = "memory_id", inboxKey = "inbox_key"
        case templateID = "template_id"
    }

    var destination: MugsyNotificationIntent.Destination? {
        if source == .nearby { return .journal }
        return URL(string: deepLink).flatMap(MugsyNotificationIntent.Destination.resolve)
    }

    func belongs(to owner: UUID, key: String, now: Date = .now) -> Bool {
        recipientID == owner && inboxKey == key && expiresAt > now && destination != nil
    }

    var mugsyIntent: MugsyNotificationIntent {
        .init(accountID: recipientID, occurrenceID: occurrenceID,
              destination: destination ?? .journal, expiresAt: expiresAt)
    }
}

struct ActivityInboxUnread: Decodable, Equatable {
    let unreadTotal: Int
    let socialUnreadCount: Int
    enum CodingKeys: String, CodingKey {
        case unreadTotal = "unread_total", socialUnreadCount = "social_unread_count"
    }
}
