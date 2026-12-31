import SwiftUI

struct ActivityBellButton: View {
    let unreadCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: unreadCount > 0 ? "bell.fill" : "bell")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.espressoBrown)
                    .frame(width: 36, height: 36)
                    .background(Color.foamWhite, in: Circle())
                    .overlay(Circle().stroke(Color.mugshotLine, lineWidth: 1))

                if unreadCount > 0 {
                    Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.foamWhite)
                        .padding(.horizontal, unreadCount > 9 ? 4 : 3)
                        .frame(minWidth: 17, minHeight: 17)
                        .background(Color.espressoBrown, in: Capsule())
                        .offset(x: 4, y: -4)
                        .accessibilityHidden(true)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Activity")
        .accessibilityValue(unreadCount == 0 ? "No unread activity" : "\(unreadCount) unread")
    }
}

struct ActivityCenterView: View {
    @ObservedObject var store: ActivityCenterStore
    @ObservedObject private var links = LinkedOrderStore.shared
    @ObservedObject var router: ActivityDeepLinkRouter
    @ObservedObject var dataManager: DataManager
    @ObservedObject private var notificationCoordinator = NotificationDeviceCoordinator.shared
    let accountID: UUID
    var onLogSipRequested: (() -> Void)? = nil
    var onExploreMapRequested: (() -> Void)? = nil
    var onJournalRequested: (() -> Void)? = nil
    var onReminderRequested: ((ActivityInboxReminder) -> Void)? = nil
#if DEBUG
    var previewAccountID: UUID? = nil
#endif

    private var currentOwner: UUID? {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting, let previewAccountID { return previewAccountID }
#endif
        return authModel.authenticatedUser?.id
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var path: [ActivityDeepLinkDestination] = []
    @State private var routeSource: ActivityOpenSource = .activityBell
    @State private var dismissedPushEducation = false
    @State private var selectedOrder: RemoteVisitSummary?
    @State private var showsNotificationSettings = false
    @State private var openingReminderKey: String?
    @State private var reminderUnavailable = false

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if currentOwner == accountID {
                    NavigationLink {
                        SharedPostsView(accountID: accountID, dataManager: dataManager)
                            .id(accountID)
                    } label: {
                        HStack(spacing: 10) {
                            Label("Shared", systemImage: "paperplane")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.mugshotSageText)
                            Spacer(minLength: 0)
                            if !textSize.isAccessibilitySize {
                                Text("Received and sent").font(.subheadline)
                            }
                            Image(systemName: "chevron.right").font(.footnote)
                        }
                        .foregroundStyle(Color.roastBrown)
                        .frame(minHeight: 52)
                        .padding(.horizontal, 18)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Shared posts, received and sent")
                    .accessibilityIdentifier("activity.shared")
                    Divider().padding(.horizontal, 18)
                }
                activityContent.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
                .background(Color.creamWhite)
                .navigationTitle("Activity")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    MugshotToolbarAction(placement: .topBarLeading) {
                        if store.hasUnread {
                            Button("Read all") { Task { await store.markAllRead() } }
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    MugshotToolbarAction(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .navigationDestination(for: ActivityDeepLinkDestination.self) { destination in
                    destinationView(destination)
                }
        }
        .tint(.mugshotSageText)
        .task(id: accountID) { await refreshInvitations() }
        .task(id: accountID) {
            path = []
            await store.activate(accountID: accountID)
            dismissedPushEducation = UserDefaults.standard.bool(
                forKey: pushEducationDismissalKey
            )
            await notificationCoordinator.refreshPermission()
            handlePendingRoute()
        }
        .onChange(of: accountID) { _, _ in
            path = []
            selectedOrder = nil
            showsNotificationSettings = false
            openingReminderKey = nil
            reminderUnavailable = false
        }
        .onChange(of: router.pendingRoute?.id) { _, _ in
            handlePendingRoute()
        }
        // The invitation row goes away as soon as the link is accepted.
        // Keep the standard Add confirmation and receipt presented through that change.
        .sheet(item: $selectedOrder) { order in
            if currentOwner == accountID {
                LinkedOrderSheet(visit: order, viewerID: accountID, dataManager: dataManager)
            }
        }
        .sheet(isPresented: $showsNotificationSettings) {
            if currentOwner == accountID {
                SettingsView(dataManager: dataManager, scrollToNotifications: true)
                    .environmentObject(authModel)
            }
        }
        .alert(reminderUnavailable ? "This reminder isn’t available" : "Activity needs another try", isPresented: Binding(
            get: { store.actionError != nil },
            set: { if !$0 { reminderUnavailable = false; store.clearActionError() } }
        )) {
            if reminderUnavailable, onJournalRequested != nil {
                Button("Open Journal") { leaveActivity(then: onJournalRequested) }
            }
            Button("OK", role: .cancel) { reminderUnavailable = false; store.clearActionError() }
        } message: {
            Text(store.actionError ?? "Please try again.")
        }
    }

    private var pendingOrders: [LinkedOrderInvitation] {
        guard accountID == currentOwner else { return [] }
        return links.invitations(for: accountID).filter { $0.recipientID == accountID }
    }

    private func refreshInvitations() async {
        guard currentOwner == accountID else { return }
        try? await links.refresh(visitIDs: [], viewerID: accountID)
    }

    @ViewBuilder
    private var activityContent: some View {
        switch store.state {
        case .idle, .loading:
            ScrollView {
                ProgressView("Loading activity…")
                    .padding(.top, 36)
            }
        case .failed(let message):
            ScrollView {
                VStack(spacing: 16) {
                    MugshotStatusCard(
                        title: "Couldn’t load activity",
                        message: message,
                        systemImage: "wifi.exclamationmark"
                    )
                    Button("Try Again") { Task { await store.refresh() } }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        case .loaded:
            if store.events.isEmpty && pendingOrders.isEmpty {
                ScrollView {
                    VStack(spacing: 14) {
                        if shouldShowPushEducation {
                            pushEducationCard
                        }
                        MugsyEmptyStateView(
                            placement: .friendsEmpty,
                            title: "All quiet for now",
                            message: "Friend updates, Mugsy reminders and memories worth revisiting will collect here.",
                            primaryAction: MugsyEmptyStateAction(
                                "Log a Sip",
                                systemImage: "plus.circle.fill",
                                accessibilityHint: "Closes Activity and opens the guided sip composer"
                            ) {
                                leaveActivity(then: onLogSipRequested)
                            },
                            secondaryAction: MugsyEmptyStateAction(
                                "Explore Map",
                                systemImage: "map.fill",
                                accessibilityHint: "Closes Activity and opens Map"
                            ) {
                                leaveActivity(then: onExploreMapRequested)
                            }
                        )
                    }
                    .padding(16)
                }
                .refreshable { await store.refresh(); await refreshInvitations() }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if shouldShowPushEducation {
                            pushEducationCard
                        }
                        ForEach(pendingOrders) { invitation in
                            LinkedOrderActivity(invitation: invitation, viewerID: accountID) { selectedOrder = $0 }
                        }
                        ForEach(store.events, id: \.inboxKey) { event in
                            ActivityEventRow(event: event, isOpening: openingReminderKey == event.inboxKey) {
                                open(event)
                            } onRemoveTag: {
                                Task { await store.removePrivateTag(event) }
                            }
                            .onAppear {
                                guard event.id == store.events.last?.id else { return }
                                Task { await store.loadMore() }
                            }
                        }

                        if store.isLoadingMore {
                            ProgressView("Loading older activity…")
                                .font(.subheadline)
                                .padding(.vertical, 14)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { await store.refresh(); await refreshInvitations() }
            }
        }
    }

    private var pushEducationDismissalKey: String {
        "MugshotActivity.pushEducationDismissed.v1."
            + accountID.uuidString.lowercased()
    }

    private func leaveActivity(then action: (() -> Void)?) {
        dismiss()
        Task { @MainActor in
            await Task.yield()
            action?()
        }
    }

    private var shouldShowPushEducation: Bool {
        !dismissedPushEducation
            && notificationCoordinator.capability.isConfigured
            && notificationCoordinator.permissionState == .notRequested
    }

    private var pushEducationCard: some View {
        let layout = textSize >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 18))

        return VStack(alignment: .leading, spacing: 8) {
            Text("Notifications")
                .font(.headline)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            Text("Choose Reminders and Friend activity in Settings. You can always catch up here, even with notifications off.")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
            layout {
                Button {
                    guard currentOwner == accountID else { return }
                    showsNotificationSettings = true
                } label: {
                    Text("Notification settings")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("activity.notificationSettings")

                Button {
                    dismissedPushEducation = true
                    UserDefaults.standard.set(true, forKey: pushEducationDismissalKey)
                } label: {
                    Text("Not now")
                        .font(.body)
                        .foregroundStyle(Color.roastBrown)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            Divider()
        }
        .padding(.top, 14)
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .contain)
    }

    private func open(_ event: MugshotActivityEvent) {
        if event.isReminder {
            guard openingReminderKey == nil else { return }
            openingReminderKey = event.inboxKey
            let expectedOwner = accountID
            Task { @MainActor in
                defer { if accountID == expectedOwner { openingReminderKey = nil } }
                await store.markRead(event)
                guard let destination = await store.resolveReminder(event),
                      accountID == expectedOwner, currentOwner == expectedOwner else {
                    if accountID == expectedOwner { reminderUnavailable = true }
                    return
                }
                onReminderRequested?(destination)
            }
            return
        }
        Task { await store.markRead(event) }
        guard let destination = event.destination, destination != .center else { return }
        routeSource = .activityBell
        MugshotAnalytics.shared.capture(.activityRouteResult(.accepted, source: .activityBell))
        path.append(destination)
    }

    private func handlePendingRoute() {
        guard let route = router.pendingRoute,
              route.accountID == accountID else { return }
        if route.destination == .center {
            router.consume(route, accountID: accountID)
            return
        }
        routeSource = route.source ?? .deepLink
        path = [route.destination]
        // The route stays durable until NavigationStack has accepted the path.
        DispatchQueue.main.async {
            guard path.last == route.destination else { return }
            router.consume(route, accountID: accountID)
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: ActivityDeepLinkDestination) -> some View {
        switch destination {
        case .center:
            EmptyView()
        case .moderation:
            ContentScreeningView()
        case .visit(let visitID):
            ActivityVisitDestination(
                visitID: visitID,
                currentUserID: accountID,
                routeSource: routeSource,
                dataManager: dataManager
            )
        case .profile(let profileID):
            let actor = store.events.first { $0.actorUserID == profileID }
            PublicProfileView(
                route: PeopleProfileRoute(
                    id: profileID,
                    displayName: actor?.displayName ?? "Mugshot member",
                    username: actor?.actorUsername ?? "member"
                ),
                dataManager: dataManager,
                onRelationshipChanged: { await store.refresh() }
            )
        case .collaborativeLists:
            ScrollView {
                SharedCafeListsView(dataManager: dataManager, currentUserID: accountID)
                    .padding(16)
            }
            .background(Color.creamWhite)
            .navigationTitle("Cafe lists")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct ActivityEventRow: View {
    let event: MugshotActivityEvent
    var isOpening = false
    let onOpen: () -> Void
    let onRemoveTag: () -> Void
    private let avatarSize: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: onOpen) {
                HStack(alignment: .center, spacing: 12) {
                    if event.isReminder {
                        MugsyCatalogView(pose: reminderPose, rendering: .artwork, fillsArtworkFrame: true)
                            .frame(width: avatarSize, height: avatarSize)
                            .accessibilityHidden(true)
                    } else {
                        ZStack(alignment: .bottomTrailing) {
                            MugshotAvatar(name: event.displayName, size: avatarSize, imageURL: event.actorAvatarURL)
                            Image(systemName: event.kind.systemImage)
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(Color.white)
                                .frame(width: 19, height: 19).background(Color.mugshotSageText, in: Circle())
                                .overlay(Circle().stroke(Color.foamWhite, lineWidth: 2))
                        }
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(event.title)
                            .font(.body.weight(event.isRead ? .medium : .bold))
                            .foregroundStyle(Color.espressoBrown)
                        Text(event.body)
                            .font(.subheadline)
                            .foregroundStyle(Color.roastBrown)

                        HStack(spacing: 7) {
                            if isOpening {
                                ProgressView().controlSize(.small)
                            } else if !event.isRead {
                                Circle()
                                    .fill(Color.mugshotSageText)
                                    .frame(width: 8, height: 8)
                            }
                            Text(relativeTime)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(event.isRead ? Color.roastBrown : Color.mugshotSageText)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityValue(isOpening ? "Opening reminder" : "")
            .accessibilityHint(event.isReminder ? "Opens this reminder" : event.destination == .center ? "" : "Opens this activity")
            .accessibilityIdentifier("activity.row.\(event.inboxKey)")

            if event.kind == .tag, event.canRemoveTag {
                Button(role: .destructive, action: onRemoveTag) {
                    Label("Remove tag", systemImage: "person.crop.circle.badge.minus")
                        .foregroundStyle(Color.espressoBrown)
                }
                .buttonStyle(SecondaryButtonStyle())
                .padding(.leading, textSize.isAccessibilitySize ? 0 : avatarSize + 12)
                .accessibilityHint("Removes your name from this MugShot without changing its audience")
            } else if event.kind == .collaborativeListInvitation {
                Button("Review cafe list", action: onOpen)
                    .buttonStyle(SecondaryButtonStyle())
                    .padding(.leading, textSize.isAccessibilitySize ? 0 : avatarSize + 12)
            }
            Divider()
        }
        .padding(.top, 8)
    }

    private var reminderPose: MugsyCatalogPose {
        let asset = event.reminder?.artworkAsset()
        return MugsyCatalogPose.allCases.first { $0.assetName == asset } ?? .helpfulGuide
    }

    private var relativeTime: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: event.createdDate, relativeTo: Date())
    }

    private var accessibilityLabel: String {
        "\(event.isRead ? "Read" : "Unread"). \(event.isReminder ? "Mugsy. " : "")\(event.title). \(event.body). \(relativeTime)"
    }
}

struct ActivityVisitDestination: View {
    let visitID: UUID
    let currentUserID: UUID
    let routeSource: ActivityOpenSource
    @ObservedObject var dataManager: DataManager

    @State private var summary: RemoteVisitSummary?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let summary {
                RemoteVisitDetailView(
                    visitId: visitID,
                    initialSummary: summary,
                    currentUserId: currentUserID,
                    dataManager: dataManager
                )
            } else if isLoading {
                ProgressView("Opening MugShot…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        MugshotStatusCard(
                            title: "This MugShot isn’t available",
                            message: errorMessage ?? "It may have been deleted, made private, or hidden for safety.",
                            systemImage: "eye.slash.fill"
                        )
                        Button("Try Again") { Task { await load() } }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(20)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .background(Color.creamWhite)
        .task(id: currentUserID) { await load() }
    }

    @MainActor
    private func load() async {
        let expectedAccountID = currentUserID
        isLoading = true
        errorMessage = nil
        summary = nil
        do {
            let client = try SupabaseClientProvider.shared.client()
            guard client.auth.currentUser?.id == expectedAccountID else { throw ActivityServiceError.accountScopeChanged }
            let service = VisitService(client: client)
            let detail = try await service.fetchVisitDetail(
                visitId: visitID,
                currentUserId: expectedAccountID
            )
            guard !Task.isCancelled else { return }
            guard currentUserID == expectedAccountID, client.auth.currentUser?.id == expectedAccountID,
                  detail.summary.id == visitID else { throw ActivityServiceError.accountScopeChanged }
            summary = detail.summary
        } catch is CancellationError {
            return
        } catch {
            guard currentUserID == expectedAccountID else { return }
            summary = nil
            errorMessage = "Mugshot couldn’t open this post. It may no longer be visible to you."
            MugshotAnalytics.shared.capture(
                .activityRouteResult(.unavailableDestination, source: routeSource)
            )
        }
        if currentUserID == expectedAccountID {
            isLoading = false
        }
    }
}
