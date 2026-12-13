import SwiftUI
import UIKit

/// The notification controls live directly in the existing Settings group.
struct NotificationControlsView: View {
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dynamicTypeSize) private var textSize
    @ObservedObject private var coordinator: NotificationGroupsCoordinator
    @ObservedObject private var device = NotificationDeviceCoordinator.shared
    private let previewAccountID: UUID?

    init(coordinator: NotificationGroupsCoordinator, accountID: UUID? = nil) {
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
            if owner == nil || (hasOwner && !coordinator.backendAvailable && !coordinator.isLoading) {
                Label(owner == nil ? "Sign in to check these settings" : "Current choices unavailable",
                      systemImage: "bell.slash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.espressoBrown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
            }
            notificationToggle("Reminders", detail: "Mugsy, Weekly Pour and memories worth revisiting.",
                               icon: "bell", group: .reminders, identifier: "notifications.reminders")
            Divider().padding(.leading, 52)
            notificationToggle("Friend activity", detail: "Requests, comments and updates from your people.",
                               icon: "person.2", group: .friendActivity, identifier: "notifications.friendActivity")
            if coordinator.isLoading || coordinator.isSaving {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(coordinator.isSaving ? "Saving…" : "Loading…")
                        .font(.caption).foregroundStyle(Color.roastBrown)
                    Spacer()
                }.padding(.horizontal, 14).padding(.bottom, 12)
            } else if hasOwner, let message = coordinator.errorMessage {
                VStack(alignment: .leading, spacing: 4) {
                    Text(message).font(.subheadline).foregroundStyle(Color.roastBrown)
                    Button {
                        Task { await coordinator.retry() }
                    } label: {
                        Text("Try again")
                            .font(.body.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityIdentifier("notifications.retry")
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.bottom, 8)
            }
            if previewAccountID == nil, device.permissionState == .notRequested,
               hasOwner, coordinator.preferences.anyPushEnabled {
                Button {
                    Task { await coordinator.requestSystemPermission() }
                } label: {
                    Text("Allow notifications on this device")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .padding(.horizontal, 14).padding(.bottom, 4)
                .disabled(!canChange)
            } else if previewAccountID == nil, device.permissionState == .denied {
                Button {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                } label: {
                    Text("Enable notifications in iOS Settings")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                }.padding(.horizontal, 14).padding(.bottom, 4)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notifications.controls")
        .task(id: owner) { await coordinator.load(accountID: owner) }
    }

    @ViewBuilder
    private func notificationToggle(_ title: String, detail: String, icon: String,
                                    group: NotificationGroup, identifier: String) -> some View {
        let selection = Binding(get: {
            guard hasOwner else { return false }
            return group == .reminders ? coordinator.preferences.remindersEnabled : coordinator.preferences.friendActivityEnabled
        }, set: { enabled in
            Task { await coordinator.set(group: group, enabled: enabled) }
        })
        Toggle(isOn: selection) {
            HStack(alignment: .top, spacing: 10) {
                if !textSize.isAccessibilitySize {
                    Image(systemName: icon)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Color.espressoBrown)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                guard canChange else { return }
                selection.wrappedValue.toggle()
            }
        }
        .tint(.mugshotSageText)
        .disabled(!canChange)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityIdentifier(identifier)
        .accessibilityValue("Unavailable", isEnabled: !hasOwner || !coordinator.backendAvailable)
    }
}
