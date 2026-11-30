import Foundation

enum NotificationGroup: String, Codable, CaseIterable, Sendable {
    case reminders
    case friendActivity = "friend_activity"
}

struct NotificationGroupsPreferences: Codable, Equatable, Sendable {
    var remindersEnabled = false
    var friendActivityEnabled = false
    var anyPushEnabled = false
    var revision = 0
    var deliveryMode = "off"

    enum CodingKeys: String, CodingKey {
        case remindersEnabled = "reminders_enabled"
        case friendActivityEnabled = "friend_activity_enabled"
        case anyPushEnabled = "any_push_enabled"
        case revision
        case deliveryMode = "delivery_mode"
    }

    func isEnabled(_ group: NotificationGroup) -> Bool {
        group == .reminders ? remindersEnabled : friendActivityEnabled
    }
}
