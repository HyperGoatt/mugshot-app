import SwiftUI
import UIKit

/// The notification controls live directly in the existing Settings card.
struct NotificationControlsView: View {
    @EnvironmentObject private var authModel: AppAuthModel
    @ObservedObject private var coordinator: NotificationGroupsCoordinator
    @ObservedObject private var device = NotificationDeviceCoordinator.shared
    private let previewAccountID: UUID?

    init(coordinator: NotificationGroupsCoordinator = .shared, accountID: UUID? = nil) {
        _coordinator = ObservedObject(wrappedValue: coordinator)
        previewAccountID = accountID
    }

    private var owner: UUID? { previewAccountID ?? authModel.authenticatedUser?.id }
    private var hasOwner: Bool { owner != nil && coordinator.accountID == owner }
    private var canChange: Bool {
        hasOwner && coordinator.backendAvailable && !coordinator.isLoading && !coordinator.isSaving
    }

    var body: some View {
        VStack(spacing: 0) {
            notificationToggle("Reminders", detail: "Mugsy, Weekly Pour and memories worth revisiting.",
                               icon: "bell", group: .reminders, identifier: "notifications.reminders")
            Divider().padding(.leading, 60)
            notificationToggle("Friend activity", detail: "Requests, comments and updates from your people.",
                               icon: "person.2", group: .friendActivity, identifier: "notifications.friendActivity")
            if coordinator.isLoading || coordinator.isSaving {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(coordinator.isSaving ? "Saving…" : "Loading…")
                        .font(.caption).foregroundStyle(Color.secondaryText)
                    Spacer()
                }.padding(.horizontal, 14).padding(.bottom, 12)
            } else if hasOwner, let message = coordinator.errorMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message).font(.caption).foregroundStyle(Color.secondaryText)
                    Button("Try again") { Task { await coordinator.retry() } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                        .frame(minHeight: 44).accessibilityIdentifier("notifications.retry")
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            if previewAccountID == nil, device.permissionState == .notRequested,
               hasOwner, coordinator.preferences.anyPushEnabled {
                Button("Allow notifications on this iPhone") {
                    Task { await coordinator.requestSystemPermission() }
                }
                .font(.caption).foregroundStyle(Color.mugshotSageText)
                .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                .padding(.horizontal, 14).padding(.bottom, 4)
                .disabled(!canChange)
            } else if previewAccountID == nil, device.permissionState == .denied {
                Button {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                } label: {
                    Text("Enable notifications in iOS Settings")
                        .font(.caption).foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                }.padding(.horizontal, 14).padding(.bottom, 4)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notifications.controls")
        .task(id: owner) { await coordinator.load(accountID: owner) }
    }

    private func notificationToggle(_ title: String, detail: String, icon: String,
                                    group: NotificationGroup, identifier: String) -> some View {
        Toggle(isOn: Binding(get: {
            guard hasOwner else { return false }
            return group == .reminders ? coordinator.preferences.remindersEnabled : coordinator.preferences.friendActivityEnabled
        }, set: { enabled in
            Task { await coordinator.set(group: group, enabled: enabled) }
        })) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 34, height: 34)
                    .background(Color.mugshotSage.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.espressoBrown)
                    Text(detail).font(.caption).foregroundStyle(Color.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(.mugshotSageText)
        .disabled(!canChange)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .accessibilityIdentifier(identifier)
    }
}
