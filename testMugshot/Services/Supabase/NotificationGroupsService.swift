import Foundation
import Supabase

@MainActor
protocol NotificationGroupsServicing {
    func fetch() async throws -> NotificationGroupsPreferences
    func set(group: NotificationGroup, enabled: Bool, expectedRevision: Int,
             requestID: UUID, timezoneName: String) async throws -> NotificationGroupsPreferences
}

@MainActor
final class NotificationGroupsService: NotificationGroupsServicing {
    private let client: SupabaseClient
    private let accountID: UUID

    init(client: SupabaseClient, accountID: UUID) {
        self.client = client
        self.accountID = accountID
    }

    private func verifyOwner() throws {
        guard client.auth.currentUser?.id == accountID else { throw CancellationError() }
    }

    func fetch() async throws -> NotificationGroupsPreferences {
        try verifyOwner()
        let preferences: NotificationGroupsPreferences = try await client.rpc("get_notification_groups_v1")
            .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased())
            .execute().value
        try verifyOwner()
        return preferences
    }

    func set(group: NotificationGroup, enabled: Bool, expectedRevision: Int,
             requestID: UUID, timezoneName: String) async throws -> NotificationGroupsPreferences {
        try verifyOwner()
        let preferences: NotificationGroupsPreferences = try await client.rpc("set_notification_group_v1",
            params: NotificationGroupParameters(p_group: group.rawValue, p_enabled: enabled,
                p_expected_revision: expectedRevision, p_request_id: requestID, p_timezone_name: timezoneName))
            .setHeader(name: "x-mugshot-account-id", value: accountID.uuidString.lowercased())
            .execute().value
        try verifyOwner()
        return preferences
    }
}

private struct NotificationGroupParameters: Encodable {
    let p_group: String
    let p_enabled: Bool
    let p_expected_revision: Int
    let p_request_id: UUID
    let p_timezone_name: String
}
