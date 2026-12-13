#if DEBUG
import SwiftUI

/// The actual Settings screen with an isolated owner and no network/device writes.
struct MugsyReminderPreviewHost: View {
    private let owner = UUID(uuidString: "00000000-0000-0000-0000-000000000801")!
    @StateObject private var coordinator: NotificationGroupsCoordinator
    @State private var presentsVerification: Bool
    private let showsSafety: Bool

    init() {
        let state = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--mugsy-reminders-state=") })?
            .replacingOccurrences(of: "--mugsy-reminders-state=", with: "") ?? "settings"
        showsSafety = state == "safety"
        _presentsVerification = State(initialValue: state == "verification")
        let service = NotificationGroupsPreviewService(unavailable: state == "unavailable", failSave: state == "save-failure")
        _coordinator = StateObject(wrappedValue: NotificationGroupsCoordinator(makeService: { _ in service },
            reconcile: { _, _ in }, requestPermission: { _ in }, timezoneName: { "America/New_York" }))
    }

    var body: some View {
        if showsSafety {
            SafetyPresentationPreview()
        } else {
            SettingsView(dataManager: DataManager.shared, scrollToNotifications: true,
                notificationCoordinator: coordinator, notificationAccountID: owner)
                .sheet(isPresented: $presentsVerification) {
                    // Only render the provider choices. No account is authenticated.
                    AccountDeletionVerificationView(
                        context: AccountDeletionVerificationContext(user: AuthenticatedUser(
                            id: owner,
                            email: "sample@example.invalid",
                            providers: [.email, .apple, .google]
                        )),
                        dataManager: DataManager.shared
                    )
                }
        }
    }
}

@MainActor
private final class NotificationGroupsPreviewService: NotificationGroupsServicing {
    private var value = NotificationGroupsPreferences(deliveryMode: "shadow")
    private let unavailable: Bool
    private var failSave: Bool
    private var receipts: [UUID: NotificationGroupsPreferences] = [:]

    init(unavailable: Bool, failSave: Bool) {
        self.unavailable = unavailable; self.failSave = failSave
    }

    func fetch() async throws -> NotificationGroupsPreferences {
        if unavailable { throw URLError(.notConnectedToInternet) }
        return value
    }

    func set(group: NotificationGroup, enabled: Bool, expectedRevision: Int,
             requestID: UUID, timezoneName: String) async throws -> NotificationGroupsPreferences {
        if let receipt = receipts[requestID] { return receipt }
        if failSave { failSave = false; throw URLError(.networkConnectionLost) }
        guard expectedRevision == value.revision else { throw URLError(.cannotParseResponse) }
        if group == .reminders { value.remindersEnabled = enabled }
        else { value.friendActivityEnabled = enabled }
        value.anyPushEnabled = value.remindersEnabled || value.friendActivityEnabled
        value.revision += 1
        receipts[requestID] = value
        return value
    }
}
#endif
