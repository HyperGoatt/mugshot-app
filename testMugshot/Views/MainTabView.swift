//
//  MainTabView.swift
//  testMugshot
//
//  Created by Joseph Rosso on 11/14/25.
//

import SwiftUI

struct MainTabView: View {
    @ObservedObject var dataManager: DataManager
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @AppStorage(MugshotGuestIntroductionPolicy.storageKey) private var hasSeenGuestIntroduction = false
    @StateObject private var tabCoordinator: TabCoordinator
    @StateObject private var mapLocationManager = LocationManager()
    @StateObject private var systemRouter = SipSystemRouter.shared
    @StateObject private var activityStore = ActivityCenterStore()
    @StateObject private var activityRouter = ActivityDeepLinkRouter.shared
    @StateObject private var reflectionReminderRouter = ReflectionReminderRouter.shared
    @StateObject private var mugsyReminders = MugsyReminderCoordinator.shared
    @State private var showsNotificationSettings = false
    @State private var activeMugsyIntent: MugsyNotificationIntent?
    @State private var pendingInboxReminder: ActivityInboxReminder?
    @State private var mugsyWeeklyPresentation: MugsyWeeklyPresentation?
    @State private var resolvingMugsyIntent = false
    @StateObject private var nearbyReminderRouter = NearbyCafeReminderRouter.shared
    @StateObject private var friendInviteRouter = FriendInviteRouter.shared
    @StateObject private var enforcementStore = EnforcementNoticeStore()
    @StateObject private var automaticSipRecovery = AutomaticSipRecoveryCoordinator()
    @StateObject private var placeImportCoordinator = PendingPlaceImportCoordinator()
    @State private var composerDraft: SipDraft?
    @State private var composerSessionID = UUID()
    @State private var authenticationPrompt: AuthenticationPrompt?
    @State private var authenticationPromptAnalyticsSource: String?
    @State private var showsGuestSavedMerge = false
    @State private var showsSignedInOnboarding = false
    @State private var signedInOnboardingInitialStep: MugshotOnboardingStep = .welcome
    @State private var signedInOnboardingStartedAt: Date?
    @State private var productTourStep: MugshotProductTourStep?
    @State private var productTourGoal: CapturePreferenceGoal = .nearby
    @State private var completedProductTourSteps: Set<MugshotProductTourStep> = []
    @State private var isCompletingProductTour = false
    @State private var isGuidingFirstSip = false
    @State private var didPresentOnboardingDesignQA = false
    @State private var showsGuestIntroduction = false
    @State private var guestIntroductionStartedAt: Date?
    @State private var guestIntroductionCompleted = false
    @State private var showsActivityCenter = false
    @State private var lastReportedActivityRouteID: UUID?
    @State private var showsEnforcementCenter = false
    @State private var showsSipRecoveryReview = false
    @State private var systemRouteError: String?
    @State private var sharedMugshotRoute: MugshotSharedLinkRoute?
    @State private var sharedProfileRoute: MugshotProfileSharedLinkRoute?
    @State private var publicCafeListRoute: PublicCafeListLinkRoute?
    @State private var friendInviteRoute: FriendInviteRoute?
    @State private var nearbyReminderCafe: Cafe?
    @State private var selectedReflectionReminderRoute: PendingReflectionReminderRoute?
    @State private var isBottomNavHidden = false
    @State private var feedScrollToTopRequest = 0
    @State private var journalScrollToTopRequest = 0
    @State private var visitedTabs: Set<MugshotTab> = []
    @State private var safetyGeneration = 0
    @State private var noticeHeight: CGFloat = 0
#if DEBUG
    @State private var dismissedReminderExample = false
#endif

    init(dataManager: DataManager, initialTab: MugshotTab = .feed) {
        self.dataManager = dataManager
        _tabCoordinator = StateObject(wrappedValue: TabCoordinator(selectedTab: initialTab))
    }
    
    var body: some View {
        routedScene
            .environment(\.retryLinkedOrder, automaticSipRecovery.retryNow)
    }

    private var coreScene: some View {
        VStack(spacing: 0) {
            // Keep a single instance of each notice, including the recovery
            // banner's dismissal state. Even several simultaneous failures
            // must leave room for the current tab and its navigation.
            ScrollView {
                statusBars
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        noticeHeight = height
                    }
            }
            .scrollBounceBehavior(.basedOnSize)
            .containerRelativeFrame(.vertical) { available, _ in
                min(available * 0.4, noticeHeight)
            }
            // A native scroll view can otherwise draw a previous action
            // under the clock as it leaves the top of this region.
            .clipped()
            .accessibilityIdentifier("mugshot.statusNotices")
            .accessibilityHidden(noticeHeight == 0)

            tabScene
        }
        .environmentObject(tabCoordinator)
        .onPreferenceChange(MugshotBottomNavHiddenPreferenceKey.self) { isHidden in
            withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.fast) {
                isBottomNavHidden = isHidden
            }
        }
        .tint(.mugshotSage)
        .background(Color.creamWhite.ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    private var statusBars: some View {
        VStack(spacing: 0) {
            if mugsyReminders.pendingIntent?.accountID == authModel.authenticatedUser?.id,
               mugsyReminders.pendingIntent != nil, let message = mugsyReminders.errorMessage {
                MugshotConnectionNotice(kind: .reminder, message: message) {
                    Task {
                        await mugsyReminders.activate(accountID: authModel.authenticatedUser?.id)
                        await handlePendingMugsyIntent()
                    }
                }
            }
            if let activeMugsyIntent {
                MugsyReminderContextBar(intent: activeMugsyIntent, onSettings: { showsNotificationSettings = true },
                    onClose: { self.activeMugsyIntent = nil })
            }
#if DEBUG
            if showsNoticeExamples, !dismissedReminderExample {
                MugshotConnectionNotice(
                    kind: .reminder,
                    message: "Reconnect to open this reminder. Your journal is still here."
                ) {
                    dismissedReminderExample = true
                }
            }
            if MugshotLaunchEnvironment.isUITesting,
               ProcessInfo.processInfo.arguments.contains("--ui-testing-offline-session") {
                MugshotConnectionNotice(
                    kind: .session,
                    message: "Mugshot couldn’t verify your session. Check your connection and try again. Your local journal is still safe on this device.",
                    retry: {}
                )
            }
#endif
            if let sessionMessage {
                MugshotConnectionNotice(kind: .session, message: sessionMessage) {
                    Task { await authModel.restoreSession(dataManager: dataManager) }
                }
            }
            #if DEBUG
            SocialSaveNotice()
            #endif
            AutomaticSipRecoveryBanner(
                state: automaticSipRecovery.state,
                issues: automaticSipRecovery.issues,
                retry: automaticSipRecovery.retryNow,
                review: { showsSipRecoveryReview = true }
            )
            if let action = enforcementStore.primaryAction {
                EnforcementStatusBanner(
                    action: action,
                    additionalActiveCount: max(enforcementStore.activeCount - 1, 0)
                ) {
                    showsEnforcementCenter = true
                }
            }
#if DEBUG
            if showsNoticeExamples {
                EnforcementStatusBanner(action: SafetyPresentationPreview.previewAction, additionalActiveCount: 1) {
                    showsEnforcementCenter = true
                }
            }
#endif
        }
    }

#if DEBUG
    private var showsNoticeExamples: Bool {
        MugshotLaunchEnvironment.isUITesting &&
            ProcessInfo.processInfo.arguments.contains("--ui-testing-notice-examples")
    }
#endif

    private var tabScene: some View {
        // Capture the selected value for each mounted tab's environment and
        // accessibility state, including the transition into the composer.
        let activeTab = tabCoordinator.selectedTab
        return ZStack(alignment: .bottom) {
            ZStack {
                ForEach([MugshotTab.map, .feed, .saved, .journal], id: \.self) { tab in
                    if visitedTabs.contains(tab) || activeTab == tab {
                        tabContent(tab)
                            .environment(\.isMugshotTabActive, activeTab == tab)
                            .opacity(activeTab == tab ? 1 : 0)
                            .allowsHitTesting(activeTab == tab)
                            .accessibilityHidden(activeTab != tab)
                            .transformPreference(MugshotBottomNavHiddenPreferenceKey.self) { hidden in
                                if activeTab != tab { hidden = false }
                            }
                    }
                }
                if activeTab == .add {
                    tabContent(.add).ignoresSafeArea(.container, edges: .bottom)
                }
            }
            .id("\(authModel.authenticatedUser?.id.uuidString ?? "guest")|\(safetyGeneration)")
            .onAppear { visitedTabs.insert(tabCoordinator.selectedTab) }
            .onReceive(NotificationCenter.default.publisher(for: .mugshotSafetyAccessChanged)) { _ in
                tabCoordinator.clearMapRoutes()
                RemoteFeedMemoryCache.shared.clear()
                safetyGeneration += 1
            }
            .onChange(of: authModel.authenticatedUser?.id) { _, _ in
                tabCoordinator.clearMapRoutes()
                RemoteFeedMemoryCache.shared.clear()
                visitedTabs = [tabCoordinator.selectedTab]
                Task { await ProtectedImageStore.shared.switchAccount(authModel.authenticatedUser?.id.uuidString ?? "anonymous") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.creamWhite)

            if tabCoordinator.selectedTab != .add, !isBottomNavHidden {
                MugshotBottomNav(
                    selectedTab: activeTab,
                    onSelect: { gatedTabSelection.wrappedValue = $0 },
                    onReselect: handleTabReselection
                )
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
    }

    private var primaryLifecycleScene: some View {
        coreScene
        .onAppear {
#if DEBUG
            if MugshotLaunchEnvironment.savedAuditScenario != nil {
                tabCoordinator.selectedTab = .saved
            }
#endif
            UIView.appearance(whenContainedInInstancesOf: [UIAlertController.self]).tintColor = UIColor(Color.mugshotSage)
            activateLocalStorage()
            activateRecipeInbox()
            isGuidingFirstSip = MugshotFirstSipGuideStore.isActive(
                accountID: authModel.authenticatedUser?.id
            )
            automaticSipRecovery.activate(accountID: authModel.authenticatedUser?.id)
            automaticSipRecovery.setAppActive(scenePhase == .active)
            if !hasAuthenticatedNavigation,
               !Self.guestTabs.contains(tabCoordinator.selectedTab) {
                tabCoordinator.selectedTab = .map
            }
            handlePendingSystemRoute()
            synchronizeActivityRouter()
            synchronizeReflectionReminderRouter()
            handlePendingActivityRoute()
            handlePendingReflectionReminder()
            scheduleGuestIntroductionIfNeeded()
            captureSelectedScreen()
            synchronizeMapLocationUpdates()
            NearbyCafeReminderCoordinator.shared.refresh(cafes: dataManager.appData.cafes)
            handlePendingNearbyReminder()
            presentOnboardingDesignQAIfNeeded()
            scheduleSignedInOnboardingIfNeeded()
            Task {
                await refreshShareExtensionListCache(
                    accountID: authModel.authenticatedUser?.id
                )
                await placeImportCoordinator.drain(
                    dataManager: dataManager,
                    accountID: authModel.authenticatedUser?.id
                )
            }
        }
        .onChange(of: tabCoordinator.selectedTab) { previousTab, selectedTab in
            visitedTabs.insert(selectedTab)
            if selectedTab == .add,
               previousTab != .add,
               composerDraft == nil {
                composerSessionID = UUID()
            }
            captureSelectedScreen()
            synchronizeMapLocationUpdates()
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, userId in
            AccountBoundActivityUpdateSignal.shared.activate(
                accountID: nil,
                refresh: nil
            )
            if showsActivityCenter {
                showsActivityCenter = false
            }
            activateLocalStorage(scope: .forUserID(userId))
            activateRecipeInbox()
            automaticSipRecovery.activate(accountID: userId)
            if userId != nil {
                authenticationPrompt = nil
                showsGuestIntroduction = false
            } else if !hasAuthenticatedNavigation,
                      !Self.guestTabs.contains(tabCoordinator.selectedTab) {
                tabCoordinator.selectedTab = .map
            }
            if userId == nil {
                showsSignedInOnboarding = false
                productTourStep = nil
                isGuidingFirstSip = false
            } else {
                isGuidingFirstSip = MugshotFirstSipGuideStore.isActive(accountID: userId)
            }
            handlePendingSystemRoute()
            synchronizeActivityRouter()
            synchronizeReflectionReminderRouter()
            enforcementStore.prepare(accountID: userId)
            handlePendingActivityRoute()
            handlePendingReflectionReminder()
            scheduleGuestIntroductionIfNeeded()
            scheduleSignedInOnboardingIfNeeded()
            Task {
                await refreshShareExtensionListCache(accountID: userId)
                await placeImportCoordinator.drain(
                    dataManager: dataManager,
                    accountID: userId
                )
            }
        }
    }

    private var routeLifecycleScene: some View {
        primaryLifecycleScene
        .onChange(of: dataManager.journalRevision) { _, _ in
            activateLocalStorage()
            NearbyCafeReminderCoordinator.shared.refresh(cafes: dataManager.appData.cafes)
        }
        .onChange(of: automaticSipRecovery.completionRevision) { _, _ in
            dataManager.noteJournalMutation()
        }
        .onChange(of: authModel.status) { _, _ in
            activateRecipeInbox()
            synchronizeActivityRouter()
            synchronizeReflectionReminderRouter()
            handlePendingSystemRoute()
            handlePendingActivityRoute()
            handlePendingReflectionReminder()
            scheduleGuestIntroductionIfNeeded()
            scheduleSignedInOnboardingIfNeeded()
        }
        .onChange(of: systemRouter.pendingRoute?.id) { _, _ in
            handlePendingSystemRoute()
        }
        .onChange(of: activityRouter.pendingRoute?.id) { _, _ in
            handlePendingActivityRoute()
        }
        .onChange(of: reflectionReminderRouter.pendingRoute?.id) { _, _ in
            handlePendingReflectionReminder()
        }
        .onChange(of: nearbyReminderRouter.pendingCafeID) { _, _ in
            handlePendingNearbyReminder()
        }
        .onChange(of: scenePhase) { _, phase in
            automaticSipRecovery.setAppActive(phase == .active)
            synchronizeMapLocationUpdates()
            if phase == .active {
                NearbyCafeReminderCoordinator.shared.refresh(cafes: dataManager.appData.cafes)
                handlePendingNearbyReminder()
                scheduleSignedInOnboardingIfNeeded()
            }
            guard phase == .active else { return }
            activateRecipeInbox()
            let expectedAccountID = authModel.authenticatedUser?.id
            Task {
                // A share extension success is a durable promise. Always drain
                // its app-group queue, including Release builds where discovery
                // experiments may otherwise be disabled.
                await refreshShareExtensionListCache(accountID: expectedAccountID)
                await placeImportCoordinator.drain(
                    dataManager: dataManager,
                    accountID: expectedAccountID
                )
                guard let expectedAccountID else { return }
                guard !Task.isCancelled,
                      authModel.authenticatedUser?.id == expectedAccountID else { return }
                await activityStore.refresh()
                guard !Task.isCancelled,
                      authModel.authenticatedUser?.id == expectedAccountID else { return }
                await NotificationDeviceCoordinator.shared.refreshPermission()
                guard !Task.isCancelled,
                      authModel.authenticatedUser?.id == expectedAccountID else { return }
                await NotificationDeviceCoordinator.shared.refreshReflectionDeliveryCapability()
                guard !Task.isCancelled,
                      authModel.authenticatedUser?.id == expectedAccountID else { return }
                await enforcementStore.refresh()
            }
        }
    }

    private var lifecycleScene: some View {
        routeLifecycleScene
        .onChange(of: authModel.pendingGuestSavedCafes.count) { _, count in
            guard count > 0 else {
                scheduleSignedInOnboardingIfNeeded()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
                guard authenticationPrompt == nil else { return }
                showsGuestSavedMerge = true
            }
        }
        .onChange(of: authModel.shouldOfferCapturePreferences) { _, shouldOffer in
            guard shouldOffer else { return }
            scheduleSignedInOnboardingIfNeeded()
        }
        .confirmationDialog(
            "Choose where to keep this cafe",
            isPresented: Binding(
                get: { placeImportCoordinator.recovery != nil },
                set: { if !$0 { placeImportCoordinator.dismissRecovery() } }
            ),
            presenting: placeImportCoordinator.recovery
        ) { recovery in
            Button(recovery.keepActionTitle) {
                Task {
                    await placeImportCoordinator.keepInWantToTry(
                        recovery.command,
                        dataManager: dataManager,
                        accountID: authModel.authenticatedUser?.id
                    )
                }
            }
            ForEach(Array(recovery.eligibleLists.prefix(5))) { list in
                Button("Add to \(list.title)") {
                    Task {
                        await placeImportCoordinator.retry(
                            recovery.command,
                            in: list,
                            dataManager: dataManager,
                            accountID: authModel.authenticatedUser?.id
                        )
                    }
                }
            }
            Button("Not now", role: .cancel) {
                placeImportCoordinator.dismissRecovery()
            }
        } message: { recovery in
            Text(recovery.destinationMessage)
        }
    }

    private var shouldShowMugsyCard: Bool {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-mugsy-journal-card") {
            return tabCoordinator.selectedTab == .journal
        }
#endif
        return (mugsyReminders.showsInvitation || mugsyReminders.showsMemoryCard)
            && tabCoordinator.selectedTab == .journal
            && authModel.authenticatedUser?.id == mugsyReminders.accountID
            && !showsSignedInOnboarding && productTourStep == nil && !showsGuestIntroduction
            && !showsActivityCenter && !showsNotificationSettings && activeMugsyIntent == nil
    }

    private var mugsyJournalCard: MugsyReminderCard? {
        guard shouldShowMugsyCard else { return nil }
        return MugsyReminderCard(invitation: mugsyReminders.showsInvitation, onOpen: {
            if mugsyReminders.showsInvitation {
                mugsyReminders.dismissInvitation(); showsNotificationSettings = true
            } else {
                mugsyReminders.dismissCard()
                Task { await openMugsyComposer(destination: .log) }
            }
        }, onDismiss: {
            if mugsyReminders.showsInvitation { mugsyReminders.dismissInvitation() }
            else { mugsyReminders.dismissCard() }
        }, onViewed: {
            if mugsyReminders.showsInvitation { mugsyReminders.markInvitationViewed() }
            else { mugsyReminders.markCardViewed() }
        })
    }

    private var mugsyLifecycleScene: some View {
        lifecycleScene
        .task(id: authModel.authenticatedUser?.id) {
#if DEBUG
            guard !MugshotLaunchEnvironment.isUITesting else { return }
#endif
            let owner = authModel.authenticatedUser?.id
            NearbyCafeReminderCoordinator.shared.activate(accountID: owner)
            await mugsyReminders.activate(accountID: owner)
            guard !Task.isCancelled, authModel.authenticatedUser?.id == owner else { return }
            await NearbyInboxReceiptOutbox.shared.flush(accountID: owner)
            guard !Task.isCancelled, authModel.authenticatedUser?.id == owner else { return }
            await NotificationGroupsCoordinator.shared.load(accountID: owner)
            guard !Task.isCancelled, authModel.authenticatedUser?.id == owner else { return }
            await handlePendingMugsyIntent()
#if DEBUG
            if owner != nil, (ProcessInfo.processInfo.arguments.contains("--debug-open-mugsy-reminders")
                || ProcessInfo.processInfo.arguments.contains("--debug-open-notification-settings")) {
                showsNotificationSettings = true
            } else if owner != nil, ProcessInfo.processInfo.arguments.contains("--debug-open-activity") {
                showsActivityCenter = true
            }
#endif
        }
        .task(id: mugsyHeartbeatIdentity) { await runMugsyHeartbeat() }
        .onChange(of: mugsyReminders.pendingIntent?.id) { _, _ in
            Task { await handlePendingMugsyIntent() }
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, owner in
            if activeMugsyIntent?.accountID != owner {
                activeMugsyIntent = nil; mugsyWeeklyPresentation = nil
            }
            if selectedReflectionReminderRoute?.accountID != owner { selectedReflectionReminderRoute = nil }
            if pendingInboxReminder?.recipientID != owner { pendingInboxReminder = nil }
        }
        .onChange(of: authModel.status) { _, status in
            if case .signedOut = status {
                mugsyReminders.signOut(); activeMugsyIntent = nil; mugsyWeeklyPresentation = nil
            } else { Task { await handlePendingMugsyIntent() } }
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await mugsyReminders.setActivity(active: phase == .active, composing: tabCoordinator.selectedTab == .add) }
            if phase == .active {
                Task {
                    let owner = authModel.authenticatedUser?.id
                    await NearbyInboxReceiptOutbox.shared.flush(accountID: owner)
                    guard !Task.isCancelled, authModel.authenticatedUser?.id == owner else { return }
                    await NotificationGroupsCoordinator.shared.load(accountID: owner)
                    await handlePendingMugsyIntent()
                }
            }
        }
        .onChange(of: tabCoordinator.selectedTab) { _, tab in
            Task { await mugsyReminders.setActivity(active: scenePhase == .active, composing: tab == .add) }
        }
    }

    private var mugsyHeartbeatIdentity: String {
        "\(authModel.authenticatedUser?.id.uuidString ?? "guest")|\(scenePhase)|\(tabCoordinator.selectedTab)"
    }

    private func runMugsyHeartbeat() async {
#if DEBUG
        guard !MugshotLaunchEnvironment.isUITesting else { return }
#endif
        let owner = authModel.authenticatedUser?.id
        let active = scenePhase == .active
        if !active {
            await mugsyReminders.setActivity(active: false, composing: false)
            return
        }
        while !Task.isCancelled, authModel.authenticatedUser?.id == owner, scenePhase == .active {
            await mugsyReminders.setActivity(active: true, composing: tabCoordinator.selectedTab == .add)
            await NearbyInboxReceiptOutbox.shared.flush(accountID: owner)
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    private var presentedScene: some View {
        mugsyLifecycleScene
        .sheet(isPresented: $showsNotificationSettings) {
            SettingsView(dataManager: dataManager, scrollToNotifications: true)
                .environmentObject(authModel)
        }
        .sheet(item: $mugsyWeeklyPresentation) { presentation in
            WeeklyPourFeatureView(ownerID: presentation.ownerID, initialWindow: presentation.window)
                .safeAreaInset(edge: .top) {
                    if let activeMugsyIntent {
                        MugsyReminderContextBar(intent: activeMugsyIntent, onSettings: {
                            mugsyWeeklyPresentation = nil; showsNotificationSettings = true
                        }, onClose: { self.activeMugsyIntent = nil })
                    }
                }
                .environmentObject(authModel)
        }
        .sheet(item: $authenticationPrompt, onDismiss: handleAuthenticationPromptDismissed) { prompt in
            AuthEntryView(
                dataManager: dataManager,
                contextTitle: prompt.title,
                contextMessage: prompt.message,
                showsCloseButton: true
            )
            .environmentObject(authModel)
        }
        .sheet(isPresented: $showsGuestIntroduction, onDismiss: handleGuestIntroductionDismissed) {
            MugsyGuestIntroductionView(onContinue: completeGuestIntroduction)
        }
        .sheet(isPresented: $showsGuestSavedMerge, onDismiss: scheduleSignedInOnboardingIfNeeded) {
            GuestSavedMergeView(dataManager: dataManager)
                .environmentObject(authModel)
                .interactiveDismissDisabled(authModel.isMergingGuestSaved)
        }
        .fullScreenCover(isPresented: signedInOnboardingPresentation) {
            // Keep one modal accessibility boundary while moving between
            // introduction and live tabs. The mounted tabs keep their own state.
            Group {
                if let productTourStep {
                    MugshotProductTourOverlay(
                        step: productTourStep,
                        destination: tabCoordinator.selectedTab,
                        isWorking: isCompletingProductTour,
                        errorMessage: authModel.capturePreferencesError,
                        onNext: advanceProductTour,
                        onBack: goBackInProductTour,
                        onSkip: skipProductTour,
                        onStartFirstSip: { completeProductTour(startsFirstSip: true) },
                        onLater: { completeProductTour(startsFirstSip: false) }
                    )
                    .presentationBackground(.clear)
                    .interactiveDismissDisabled(true)
                } else {
                    MugshotSignedInOnboardingView(
                        initialGoal: authModel.capturePreferences.onboardingGoal ?? productTourGoal,
                        initialStep: signedInOnboardingInitialStep,
                        onStarted: {
                            if signedInOnboardingStartedAt == nil {
                                signedInOnboardingStartedAt = .now
                            }
                        },
                        onBeginTour: beginProductTour,
                        onSkip: {
                            await skipSignedInOnboarding()
                        }
                    )
                }
            }
            // The cover uses a separate hosting controller. Apply the same
            // Debug text-size override to its root as to the tabs beneath it.
            .modifier(MugshotDebugDynamicTypeModifier())
        }
        .sheet(isPresented: $showsActivityCenter, onDismiss: {
            guard let reminder = pendingInboxReminder else { return }
            pendingInboxReminder = nil
            Task { await openActivityInboxReminder(reminder) }
        }) {
            if let accountID = authModel.authenticatedUser?.id {
                ActivityCenterView(
                    store: activityStore,
                    router: activityRouter,
                    dataManager: dataManager,
                    accountID: accountID,
                    onLogSipRequested: {
                        withAnimation(DesignSystem.Motion.base) {
                            tabCoordinator.selectedTab = .add
                        }
                    },
                    onExploreMapRequested: {
                        withAnimation(DesignSystem.Motion.base) {
                            tabCoordinator.selectedTab = .map
                        }
                    },
                    onJournalRequested: { tabCoordinator.selectedTab = .journal },
                    onReminderRequested: { reminder in
                        pendingInboxReminder = reminder
                        showsActivityCenter = false
                    }
                )
                .safeAreaInset(edge: .top) {
                    if let activeMugsyIntent, activeMugsyIntent.destination == .activity {
                        MugsyReminderContextBar(intent: activeMugsyIntent, onSettings: {
                            showsActivityCenter = false; showsNotificationSettings = true
                        }, onClose: { self.activeMugsyIntent = nil })
                    }
                }
                .environmentObject(authModel)
            } else {
                NavigationStack {
                    ContentUnavailableView(
                        "Session changed",
                        systemImage: "person.crop.circle.badge.exclamationmark",
                        description: Text("Sign in again to view activity for your account.")
                    )
                    .navigationTitle("Activity")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        MugshotToolbarAction(placement: .confirmationAction) {
                            Button("Close") { showsActivityCenter = false }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showsEnforcementCenter, onDismiss: {
            Task { await enforcementStore.refresh() }
        }) {
            NavigationStack {
                EnforcementCenterView()
                    .environmentObject(authModel)
                    .toolbar {
                        MugshotToolbarAction(placement: .confirmationAction) {
                            Button("Done") { showsEnforcementCenter = false }
                        }
                    }
            }
        }
        .sheet(isPresented: Binding(
            get: { authModel.requiresNewPassword },
            set: { _ in }
        )) {
            PasswordRecoveryView(dataManager: dataManager)
                .environmentObject(authModel)
        }
        .sheet(isPresented: $showsSipRecoveryReview) {
            AutomaticSipRecoveryReviewView(
                state: automaticSipRecovery.state,
                issues: automaticSipRecovery.issues,
                onRetry: {
                    showsSipRecoveryReview = false
                    automaticSipRecovery.retryNow()
                }
            )
        }
        .sheet(item: $sharedMugshotRoute) { route in
            NavigationStack {
                CanonicalMugshotLinkRouteView(
                    route: route,
                    currentUserID: authModel.authenticatedUser?.id,
                    dataManager: dataManager
                )
            }
        }
        .sheet(item: $sharedProfileRoute) { route in
            NavigationStack {
                SharedProfileView(
                    source: .share(slug: route.slug),
                    dataManager: dataManager
                )
                .environmentObject(authModel)
                .toolbar {
                    MugshotToolbarAction(placement: .confirmationAction) {
                        Button("Done") { sharedProfileRoute = nil }
                    }
                }
            }
        }
        .sheet(item: $publicCafeListRoute) { route in
            NavigationStack {
                PublicCafeListLinkView(
                    route: route,
                    dataManager: dataManager,
                    currentUserID: authModel.authenticatedUser?.id
                )
                .toolbar {
                    MugshotToolbarAction(placement: .confirmationAction) {
                        Button("Done") { publicCafeListRoute = nil }
                    }
                }
            }
            .environmentObject(authModel)
            .presentationDetents([.large])
        }
        .sheet(item: $friendInviteRoute, onDismiss: consumePresentedFriendInvite) { route in
            PeopleDiscoveryHubView(
                dataManager: dataManager,
                initialInviteSecret: route.secret,
                source: .inviteLink
            )
            .environmentObject(authModel)
        }
        .sheet(item: $nearbyReminderCafe) { cafe in
            CafeDetailView(
                cafe: cafe,
                dataManager: dataManager,
                discoverySource: .nearbyReminder,
                onLogVisitRequested: beginCafeSip,
                onAuthenticationRequired: requestAuthentication
            )
            .environmentObject(authModel)
        }
        .sheet(item: $selectedReflectionReminderRoute) { route in
            ReflectionReminderRouteView(
                route: route,
                dataManager: dataManager,
                onFinished: { completeReflectionReminderRoute(route) }
            )
            .safeAreaInset(edge: .top) {
                if let activeMugsyIntent, activeMugsyIntent.occurrenceID == route.occurrenceID {
                    MugsyReminderContextBar(intent: activeMugsyIntent, onSettings: {
                        selectedReflectionReminderRoute = nil; showsNotificationSettings = true
                    }, onClose: { self.activeMugsyIntent = nil })
                }
            }
            .environmentObject(authModel)
        }
    }

    private var routedScene: some View {
        presentedScene
        .alert("Couldn’t open that shortcut", isPresented: Binding(
            get: { systemRouteError != nil },
            set: { if !$0 { systemRouteError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(systemRouteError ?? "Please try again.")
        }
        .onOpenURL { url in
            if MugshotAuthCallbackRoute.resolve(url) != nil {
                // The always-mounted root queues auth callbacks until session
                // restoration finishes and consumes each one-time URL once.
                return
            } else if friendInviteRouter.enqueue(url: url) {
                presentPendingFriendInvite()
            } else if let route = MugshotSharedLinkRoute.resolve(url) {
                sharedMugshotRoute = route
            } else if let route = MugshotProfileSharedLinkRoute.resolve(url) {
                sharedProfileRoute = route
            } else if let route = PublicCafeListLinkRoute.resolve(url) {
                publicCafeListRoute = route
            } else if let accountID = authModel.authenticatedUser?.id,
                      activityRouter.enqueue(
                          url: url,
                          accountID: accountID,
                          source: .deepLink
                      ) {
                MugshotAnalytics.shared.capture(.activityOpened(source: .deepLink))
                handlePendingActivityRoute()
            } else {
                systemRouter.enqueue(url: url)
            }
        }
        .task(id: authModel.authenticatedUser?.id) {
            let userId = authModel.authenticatedUser?.id
            synchronizeActivityRouter()
            synchronizeReflectionReminderRouter()
            await activityStore.activate(accountID: userId)
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == userId else { return }
            AccountBoundActivityUpdateSignal.shared.activate(
                accountID: userId,
                activationAlreadyRefreshed: userId != nil,
                refresh: userId == nil ? nil : {
                    await activityStore.refresh()
                }
            )
            await NotificationDeviceCoordinator.shared.activate(accountID: userId)
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == userId else { return }
            await NotificationDeviceCoordinator.shared.refreshReflectionDeliveryCapability()
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == userId else { return }
            await enforcementStore.activate(accountID: userId)
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == userId else { return }
            handlePendingActivityRoute()
            handlePendingReflectionReminder()
            presentPendingFriendInvite()

            guard let userId,
                  let client = try? SupabaseClientProvider.shared.client() else { return }
            if let clearedCount = try? await CafeStateService(client: client)
                .reconcileVisitedWantToTry(userId: userId),
               clearedCount > 0 {
                guard !Task.isCancelled,
                      authModel.authenticatedUser?.id == userId else { return }
                dataManager.noteJournalMutation()
            }
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == userId else { return }
            await VisitDeletionService(client: client).retryPendingMediaCleanup(userId: userId)
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == userId else { return }
            await DrinkAnalysisService(client: client).retryPendingAnalyses(userId: userId)
        }
    }

    @MainActor
    private func presentPendingFriendInvite() {
        guard authModel.authenticatedUser != nil,
              friendInviteRoute == nil,
              let route = friendInviteRouter.pendingRoute else { return }
        friendInviteRoute = route
    }

    @MainActor
    private func consumePresentedFriendInvite() {
        guard let route = friendInviteRoute ?? friendInviteRouter.pendingRoute else { return }
        friendInviteRouter.consume(route)
        friendInviteRoute = nil
    }

    @ViewBuilder
    private func tabContent(_ tab: MugshotTab) -> some View {
        switch tab {
        case .map:
            MapTabView(
                dataManager: dataManager,
                locationManager: mapLocationManager,
                dockHeight: MugshotBottomNav.height,
                hidesUserLocation: productTourStep == .map,
                onLogVisitRequested: beginCafeSip,
                onAuthenticationRequired: requestAuthentication
            )
        case .feed:
            FeedTabView(
                dataManager: dataManager,
                activityStore: activityStore,
                scrollToTopRequest: feedScrollToTopRequest,
                onLogVisitRequested: beginCafeSip,
                onComposeDraft: { draft in
                    composerDraft = draft
                    composerSessionID = UUID()
                    withAnimation(DesignSystem.Motion.base) {
                        tabCoordinator.selectedTab = .add
                    }
                },
                onActivityRequested: {
                    MugshotAnalytics.shared.capture(
                        .screenViewed(.activityCenter, source: .sheet)
                    )
                    MugshotAnalytics.shared.capture(
                        .activityOpened(source: .activityBell)
                    )
                    showsActivityCenter = true
                }
            )
        case .add:
            AddTabView(
                dataManager: dataManager,
                initialDraft: composerDraft,
                onAuthenticationRequired: requestDraftAuthentication,
                isFirstSipGuidanceEnabled: isGuidingFirstSip,
                onFirstSipGuidanceDismissed: dismissFirstSipGuidance,
                onFirstSipGuidanceCompleted: completeFirstSipGuidance
            )
                .id(composerSessionID)
                .onAppear {
                    if composerDraft != nil {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                            composerDraft = nil
                        }
                    }
                }
        case .saved:
            SavedTabView(
                dataManager: dataManager,
                dockHeight: isBottomNavHidden ? 0 : MugshotBottomNav.height,
                onLogVisitRequested: beginCafeSip,
                onAuthenticationRequired: requestAuthentication,
                onComposeRecipe: { draft in
                    guard draft.ownerUserID == authModel.authenticatedUser?.id else { return }
                    composerDraft = draft
                    composerSessionID = UUID()
                    withAnimation(DesignSystem.Motion.base) { tabCoordinator.selectedTab = .add }
                }
            )
        case .journal:
            JournalTabView(
                dataManager: dataManager,
                reminderCard: mugsyJournalCard,
                scrollToTopRequest: journalScrollToTopRequest
            ) { draft in
                composerDraft = draft
                composerSessionID = UUID()
                withAnimation(DesignSystem.Motion.base) {
                    tabCoordinator.selectedTab = .add
                }
            }
        }
    }

    private static let guestTabs: Set<MugshotTab> = [.map, .add, .saved]

    private func captureSelectedScreen() {
        let screen: MugshotAnalyticsScreen
        switch tabCoordinator.selectedTab {
        case .map: screen = .map
        case .feed: screen = .feed
        case .add: screen = .sipComposer
        case .saved: screen = .saved
        case .journal: screen = .journal
        }
        MugshotAnalytics.shared.capture(.screenViewed(screen, source: .tab))
    }

    private func handleTabReselection(_ tab: MugshotTab) {
        switch tab {
        case .feed: feedScrollToTopRequest &+= 1
        case .journal: journalScrollToTopRequest &+= 1
        case .map, .add, .saved: break
        }
    }

    private func synchronizeMapLocationUpdates() {
        guard tabCoordinator.selectedTab == .map, scenePhase == .active else {
            mapLocationManager.stopUpdatingLocation()
            return
        }

        // This never prompts. If permission already exists, retaining this
        // manager at the tab shell gives Map an immediate known location and
        // requests one fresh update whenever the tab becomes active.
        mapLocationManager.startUpdatingLocation()
    }

    private func beginCafeSip(_ cafe: Cafe) {
        composerDraft = Self.cafeDraft(
            cafe,
            dataManager: dataManager,
            userID: activeAccountUserID
        )
        composerSessionID = UUID()
        tabCoordinator.selectedTab = .add
    }

    private var hasAuthenticatedNavigation: Bool {
        authModel.authenticatedUser != nil
            || (sessionMessage != nil && dataManager.appData.currentUser != nil)
            || (MugshotLaunchEnvironment.isUITesting && !MugshotLaunchEnvironment.isUITestingSignedOut)
    }

    private var activeAccountUserID: UUID? {
        authModel.authenticatedUser?.id
            ?? (sessionMessage == nil ? nil : dataManager.appData.currentUser?.id)
    }

    private var sessionMessage: String? {
        guard authModel.authenticatedUser != nil
                || dataManager.appData.currentUser != nil,
              case .sessionUnavailable(let message) = authModel.status else {
            return nil
        }
        return message
    }

    private var gatedTabSelection: Binding<MugshotTab> {
        Binding(
            get: { tabCoordinator.selectedTab },
            set: { requestedTab in
                guard !hasAuthenticatedNavigation,
                      !Self.guestTabs.contains(requestedTab) else {
                    tabCoordinator.selectedTab = requestedTab
                    return
                }

                switch requestedTab {
                case .feed:
                    requestAuthentication(
                        title: "Friends make discovery better",
                        message: "Sign in to see friend sips and Your Mix. You can keep exploring Map and Saved without an account."
                    )
                case .add:
                    tabCoordinator.selectedTab = requestedTab
                case .journal:
                    requestAuthentication(
                        title: "Your journal lives here",
                        message: "Sign in to open your profile, settings, and personal sip history."
                    )
                case .map, .saved:
                    tabCoordinator.selectedTab = requestedTab
                }
            }
        )
    }

    private func requestAuthentication(title: String, message: String) {
        requestAuthentication(
            title: title,
            message: message,
            analyticsSource: "product_gate"
        )
    }

    private func requestDraftAuthentication() {
        requestAuthentication(
            title: "Save this draft to your journal",
            message: "Your draft stays on this device. Sign in or create an account, then review the audience. Nothing publishes until you return and confirm.",
            analyticsSource: "guest_publish"
        )
    }

    private func requestAuthentication(
        title: String,
        message: String,
        analyticsSource: String
    ) {
        guard authenticationPrompt == nil else { return }
        authenticationPromptAnalyticsSource = analyticsSource
        MugshotAnalytics.shared.capture(.authPromptViewed(source: analyticsSource))
        authenticationPrompt = AuthenticationPrompt(title: title, message: message)
    }

    private func handleAuthenticationPromptDismissed() {
        if authModel.authenticatedUser == nil,
           let source = authenticationPromptAnalyticsSource {
            MugshotAnalytics.shared.capture(.authAbandoned(source: source))
        }
        authenticationPromptAnalyticsSource = nil
        scheduleSignedInOnboardingIfNeeded()
    }

    private func handlePendingSystemRoute() {
        guard authModel.status != .checking,
              authModel.status != .working,
              let route = systemRouter.pendingRoute else { return }
        guard hasAuthenticatedNavigation else {
            requestAuthentication(
                title: route.destination == .journal ? "Your journal lives here" : "Keep this sip in your journal",
                message: "Sign in to continue. Mugshot will keep this shortcut ready while authentication finishes."
            )
            return
        }

        if route.destination == .journal {
            tabCoordinator.selectedTab = .journal
            systemRouter.consume(route)
            return
        }

        Task { await openComposer(for: route) }
    }

    private func handlePendingActivityRoute() {
        guard authModel.status != .checking,
              authModel.status != .working,
              let accountID = authModel.authenticatedUser?.id,
              let route = activityRouter.pendingRoute,
              route.accountID == accountID else { return }
        reportActivityRoute(route, result: .accepted)
        showsActivityCenter = true
    }

    private func handlePendingReflectionReminder() {
        guard authModel.status != .checking,
              authModel.status != .working,
              let accountID = authModel.authenticatedUser?.id,
              let route = reflectionReminderRouter.pendingRoute,
              route.accountID == accountID else { return }
        switch route.destination {
        case .journal:
            tabCoordinator.selectedTab = .journal
            reflectionReminderRouter.consume(route, accountID: accountID)
        case .memory:
            selectedReflectionReminderRoute = route
        }
    }

    private func completeReflectionReminderRoute(_ route: PendingReflectionReminderRoute) {
        guard let accountID = authModel.authenticatedUser?.id else { return }
        reflectionReminderRouter.consume(route, accountID: accountID)
        if selectedReflectionReminderRoute?.id == route.id {
            selectedReflectionReminderRoute = nil
        }
    }

    private func handlePendingMugsyIntent() async {
        guard !resolvingMugsyIntent,
              authModel.status != .checking, authModel.status != .working,
              let owner = authModel.authenticatedUser?.id,
              mugsyReminders.pendingIntent?.accountID == owner else { return }
        resolvingMugsyIntent = true
        defer { resolvingMugsyIntent = false }
        guard let intent = await mugsyReminders.authorizePendingIntent() else {
            if authModel.authenticatedUser?.id == owner, mugsyReminders.pendingIntent == nil {
                tabCoordinator.selectedTab = .journal
                systemRouteError = mugsyReminders.errorMessage
            }
            return
        }
        guard authModel.authenticatedUser?.id == owner else { return }
        activeMugsyIntent = intent
        await mugsyReminders.recordNotificationOpened(intent)
        guard authModel.authenticatedUser?.id == owner else { return }
        mugsyReminders.clearIntent()
        MugshotAnalytics.shared.capture(.mugsyReminder(action: .routeResolved))
        switch intent.destination {
        case .weekly(let end):
            tabCoordinator.selectedTab = .journal
            mugsyWeeklyPresentation = MugsyWeeklyPresentation(ownerID: owner, window: .init(endingAt: end))
        case .memory(let memory):
            tabCoordinator.selectedTab = .journal
            selectedReflectionReminderRoute = PendingReflectionReminderRoute(accountID: owner,
                occurrenceID: intent.occurrenceID, destination: .memory(memory))
        case .journal: tabCoordinator.selectedTab = .journal
        case .activity: showsActivityCenter = true
        case .log, .home, .repeatSip: await openMugsyComposer(destination: intent.destination)
        }
    }

    /// The inbox resolver already checked this owner and promised destination.
    /// This entry never fabricates a push tap or records notification-open data.
    private func openActivityInboxReminder(_ reminder: ActivityInboxReminder) async {
        guard let owner = authModel.authenticatedUser?.id,
              reminder.belongs(to: owner, key: reminder.inboxKey),
              let client = try? SupabaseClientProvider.shared.client(), client.auth.currentUser?.id == owner else { return }
        if reminder.source == .nearby {
            tabCoordinator.selectedTab = .map
            return
        }
        guard let destination = reminder.destination else { return }
        switch destination {
        case .weekly(let end):
            tabCoordinator.selectedTab = .journal
            mugsyWeeklyPresentation = .init(ownerID: owner, window: .init(endingAt: end))
        case .memory(let memory):
            tabCoordinator.selectedTab = .journal
            selectedReflectionReminderRoute = .init(accountID: owner, occurrenceID: reminder.occurrenceID, destination: .memory(memory))
        case .journal: tabCoordinator.selectedTab = .journal
        case .activity: showsActivityCenter = true
        case .log, .home, .repeatSip: await openMugsyComposer(destination: destination, source: .activityInbox)
        }
    }

    private func openMugsyComposer(destination: MugsyNotificationIntent.Destination, source: SipComposerSource = .engagementNotification) async {
        guard let owner = authModel.authenticatedUser?.id else { return }
        let completion = V3PublishedCompletionStore(expirationInterval: .infinity).load(ownerUserID: owner)
        if destination != .repeatSip,
           var draft = SipDraftStore.shared.allDrafts(in: .user(owner))
            .filter({
                $0.id != completion?.visitID && !mugsyReminders.isCompletedDraft($0.id, accountID: owner)
                    && (destination != .home || ($0.context == .home && $0.visibility == .private))
            })
            .max(by: { $0.updatedAt < $1.updatedAt }) {
            draft.launchContext.source = source
            composerDraft = draft
            composerSessionID = UUID()
            tabCoordinator.selectedTab = .add
            return
        }
        let target: SipSystemRoute.Destination = destination == .home ? .homeSip : destination == .repeatSip ? .repeatRecentSip : .cafeSip
        await openComposer(for: SipSystemRoute(destination: target), source: source)
    }

    private func handlePendingNearbyReminder() {
        guard nearbyReminderRouter.pendingAccountID == authModel.authenticatedUser?.id,
              authModel.authenticatedUser?.id != nil,
              let cafeID = nearbyReminderRouter.pendingCafeID,
              let cafe = dataManager.getCafe(id: cafeID) else { return }
        nearbyReminderCafe = cafe
        nearbyReminderRouter.consume()
        MugshotAnalytics.shared.capture(.discovery(
            action: .nearbyReminderOpened,
            source: .nearbyReminder,
            surface: .nearbyReminder,
            rankingVersion: nil,
            cafeID: cafe.remoteCafeId
        ))
        Task {
            guard authModel.authenticatedUser?.id != nil,
                  let client = try? SupabaseClientProvider.shared.client() else { return }
            _ = try? await DiscoveryInteractionService(client: client).record(
                cafeID: cafe.remoteCafeId,
                appleMapsPlaceID: cafe.appleMapsPlaceID,
                source: .nearbyReminder,
                kind: .nearbyNudgeOpened
            )
        }
    }

    @MainActor
    private func refreshShareExtensionListCache(accountID: UUID?) async {
        guard let accountID else {
            await PendingPlaceImportQueue.shared.cacheEligibleLists([])
            return
        }
        do {
            let client = try SupabaseClientProvider.shared.client()
            let lists = try await CollaborativeCafeListService(client: client)
                .lists(accountID: accountID)
            guard !Task.isCancelled,
                  authModel.authenticatedUser?.id == accountID else { return }
            await PendingPlaceImportQueue.shared.cacheEligibleLists(
                lists
                    .filter { $0.accessKind != .pendingInvitation && $0.canEditItems }
                    .map {
                        ShareExtensionCafeListCacheEntry(
                            id: $0.id,
                            title: $0.title,
                            accountID: accountID,
                            canEdit: true
                        )
                    }
            )
        } catch {
            // Keep the last account-matched cache through a transient outage.
            // The app validates write access again when it drains a command.
        }
    }

    private func synchronizeActivityRouter() {
        if case .signedOut = authModel.status {
            if let route = activityRouter.pendingRoute {
                reportActivityRoute(route, result: .accountRejected)
            }
            activityRouter.deactivateForSignedOutSession()
        } else {
            let accountID = authModel.authenticatedUser?.id
            if let accountID,
               let route = activityRouter.pendingRoute,
               route.accountID != accountID {
                reportActivityRoute(route, result: .accountRejected)
            }
            activityRouter.activate(accountID: accountID)
        }
    }

    private func synchronizeReflectionReminderRouter() {
        if case .signedOut = authModel.status {
            selectedReflectionReminderRoute = nil
            reflectionReminderRouter.deactivateForSignedOutSession()
        } else {
            reflectionReminderRouter.activate(accountID: authModel.authenticatedUser?.id)
        }
    }

    private func reportActivityRoute(
        _ route: PendingActivityRoute,
        result: ActivityRouteResult
    ) {
        guard lastReportedActivityRouteID != route.id else { return }
        lastReportedActivityRouteID = route.id
        MugshotAnalytics.shared.capture(
            .activityRouteResult(result, source: route.source ?? .deepLink)
        )
    }

    private func openComposer(for route: SipSystemRoute, source: SipComposerSource = .appShortcut) async {
        let ownerID = activeAccountUserID
        var draft: SipDraft?
        switch route.destination {
        case .cafeSip, .cameraSip:
            draft = SipDraft(
                ownerUserID: ownerID,
                launchContext: SipComposerLaunchContext(
                    source: route.destination == .cameraSip ? .camera : source,
                    returnTab: tabCoordinator.selectedTab
                ),
                context: .cafe,
                visibility: CafeVisibilityPreferenceStore.shared.defaultCafeVisibility(
                    in: .forUserID(ownerID)
                ),
                composerExperience: .guided,
                guidedStep: route.destination == .cameraSip ? .drink : .context
            )
        case .homeSip:
            draft = SipDraft(
                ownerUserID: ownerID,
                launchContext: SipComposerLaunchContext(source: source, returnTab: tabCoordinator.selectedTab),
                context: .home,
                locationName: JournalEntryContext.home.locationFallback,
                visibility: .private,
                composerExperience: .guided,
                guidedStep: .context
            )
        case .repeatRecentSip, .brewSavedRecipe:
            guard let ownerID else { break }
            if route.destination == .brewSavedRecipe {
                let homeStore = HomeRecipeWorkspaceStore.shared
                homeStore.activate(.user(ownerID))
                let nativeRecipe = homeStore.workspace.usuals.first
                    ?? homeStore.workspace.recipes.first(where: { !$0.isArchived && $0.current != nil })
                if let nativeRecipe {
                    draft = SipDraft(
                        ownerUserID: ownerID,
                        launchContext: SipComposerLaunchContext(source: source,
                            sourceRecipeIdentityID: nativeRecipe.id, returnTab: tabCoordinator.selectedTab),
                        context: .home,
                        locationName: JournalEntryContext.home.locationFallback,
                        visibility: .private,
                        composerExperience: .guided,
                        guidedStep: .context
                    )
                }
            }
            guard draft == nil, let client = try? SupabaseClientProvider.shared.client() else { break }
            do {
                let entries = try await JournalService(client: client).fetchEntries(userID: ownerID)
                if route.destination == .repeatRecentSip, let recent = entries.first?.summary {
                    draft = .repeatSip(from: recent, ownerUserID: ownerID)
                } else if let recipe = entries.first(where: {
                    $0.context == .recipe || $0.summary.visit.recipeVersionID != nil
                })?.summary {
                    let projection = try await VisitService(client: client)
                        .fetchRecipeProjection(visitId: recipe.id)
                    if let projection {
                        draft = .brewAgain(
                            from: recipe,
                            recipeProjection: projection,
                            ownerUserID: ownerID
                        )
                    } else {
                        systemRouteError = "Mugshot couldn’t load that recipe’s private blueprint. Your saved recipe is unchanged."
                    }
                }
            } catch {
                systemRouteError = "Mugshot couldn’t load your journal for this shortcut. Your existing drafts are safe."
            }
        case .journal:
            break
        }

        guard (source != .engagementNotification && source != .activityInbox) || authModel.authenticatedUser?.id == ownerID else { return }
        guard var draft else {
            if systemRouteError == nil {
                systemRouteError = route.destination == .brewSavedRecipe
                    ? "Save a recipe first, then Brew Again can open it here."
                    : "Save a sip first, then Repeat Recent Sip can open it here."
            }
            systemRouter.consume(route)
            return
        }
        if source == .engagementNotification || source == .activityInbox { draft.launchContext.source = source }
        draft.refreshRatingCriteria(from: dataManager.appData.ratingTemplate)
        composerDraft = draft
        composerSessionID = UUID()
        tabCoordinator.selectedTab = .add
        systemRouter.consume(route)
    }

    private static func cafeDraft(_ cafe: Cafe, dataManager: DataManager, userID: UUID?) -> SipDraft {
        var draft = SipDraft(
            ownerUserID: userID,
            launchContext: SipComposerLaunchContext(source: .cafeDetail, preselectedCafe: cafe),
            context: .cafe,
            cafe: cafe,
            visibility: userID == nil
                ? .private
                : CafeVisibilityPreferenceStore.shared.defaultCafeVisibility(
                    in: .forUserID(userID)
                )
        )
        draft.refreshRatingCriteria(from: dataManager.appData.ratingTemplate)
        return draft
    }

    private func beginProductTour(goal: CapturePreferenceGoal) {
        productTourGoal = goal
        signedInOnboardingInitialStep = .welcome
        showsSignedInOnboarding = false
        setProductTourStep(.map)
    }

    private func advanceProductTour() {
        guard let current = productTourStep,
              let next = MugshotProductTourStep(rawValue: current.rawValue + 1) else { return }
        recordProductTourStepCompletion(current)
        setProductTourStep(next)
        MugshotHaptic.selection.play()
    }

    private func goBackInProductTour() {
        guard let current = productTourStep else { return }
        if let previous = MugshotProductTourStep(rawValue: current.rawValue - 1) {
            setProductTourStep(previous)
        } else {
            productTourStep = nil
            signedInOnboardingInitialStep = .personalize
            showsSignedInOnboarding = true
        }
        MugshotHaptic.selection.play()
    }

    private func setProductTourStep(_ step: MugshotProductTourStep) {
        withAnimation((motionOverride ?? reduceMotion) ? nil : MugshotMotion.reveal) {
            tabCoordinator.selectedTab = step.tab
            productTourStep = step
        }
    }

    private func skipProductTour() {
        guard let current = productTourStep, !isCompletingProductTour else { return }
        isCompletingProductTour = true
        Task {
            if !isOnboardingDesignQA,
               !(await authModel.skipCapturePreferences()) {
                authModel.deferCapturePreferencesForSession()
            }
            MugshotAnalytics.shared.capture(
                .onboardingSkipped(
                    step: current.number,
                    totalSteps: MugshotOnboardingPlan.totalSteps
                )
            )
            MugshotAnalytics.shared.capture(.capturePreferencesSkipped)
            isCompletingProductTour = false
            productTourStep = nil
            completedProductTourSteps = []
            signedInOnboardingStartedAt = nil
            tabCoordinator.selectedTab = preferredLandingTab(for: productTourGoal)
        }
    }

    private func completeProductTour(startsFirstSip: Bool) {
        guard productTourStep == .shareImport, !isCompletingProductTour else { return }
        isCompletingProductTour = true
        Task {
            let didSave = await saveOnboardingGoal(productTourGoal)
            if !didSave, !isOnboardingDesignQA {
                authModel.deferCapturePreferencesForSession()
            }

            recordProductTourStepCompletion(.shareImport)
            MugshotAnalytics.shared.capture(
                .onboardingCompleted(durationSeconds: signedInOnboardingDurationSeconds)
            )
            MugshotAnalytics.shared.capture(
                .capturePreferencesCompleted(
                    selectedDrinkFamilyCount: 0,
                    selectedDiscoveryIntentCount: 1,
                    hasHabit: false
                )
            )

            if startsFirstSip {
                isGuidingFirstSip = true
                MugshotFirstSipGuideStore.setActive(
                    true,
                    accountID: authModel.authenticatedUser?.id
                )
                tabCoordinator.selectedTab = .add
            } else {
                tabCoordinator.selectedTab = preferredLandingTab(for: productTourGoal)
            }

            isCompletingProductTour = false
            productTourStep = nil
            completedProductTourSteps = []
            signedInOnboardingStartedAt = nil
            MugshotHaptic.success.play()
        }
    }

    private func skipSignedInOnboarding() async {
        if !isOnboardingDesignQA,
           !(await authModel.skipCapturePreferences()) {
            authModel.deferCapturePreferencesForSession()
        }
        showsSignedInOnboarding = false
        signedInOnboardingStartedAt = nil
    }

    private func saveOnboardingGoal(_ goal: CapturePreferenceGoal) async -> Bool {
        if isOnboardingDesignQA { return true }
        return await authModel.saveCapturePreferences(
            authModel.capturePreferences.applyingOnboardingGoal(goal)
        )
    }

    private func recordProductTourStepCompletion(_ step: MugshotProductTourStep) {
        guard completedProductTourSteps.insert(step).inserted else { return }
        MugshotAnalytics.shared.capture(
            .onboardingStepCompleted(
                step: step.number,
                totalSteps: MugshotOnboardingPlan.totalSteps
            )
        )
    }

    private var signedInOnboardingDurationSeconds: Int {
        guard let signedInOnboardingStartedAt else { return 0 }
        return Int(Date().timeIntervalSince(signedInOnboardingStartedAt).rounded())
    }

    private func preferredLandingTab(for goal: CapturePreferenceGoal) -> MugshotTab {
        .feed
    }

    private func dismissFirstSipGuidance() {
        isGuidingFirstSip = false
        MugshotFirstSipGuideStore.setActive(
            false,
            accountID: authModel.authenticatedUser?.id
        )
    }

    private func completeFirstSipGuidance() {
        dismissFirstSipGuidance()
        MugshotHaptic.success.play()
    }

    private var isOnboardingDesignQA: Bool {
#if DEBUG
        MugshotLaunchEnvironment.shouldShowSignedInOnboardingDesignQA
#else
        false
#endif
    }

    private func presentOnboardingDesignQAIfNeeded() {
#if DEBUG
        guard MugshotLaunchEnvironment.shouldShowSignedInOnboardingDesignQA,
              !didPresentOnboardingDesignQA else { return }
        didPresentOnboardingDesignQA = true
        productTourGoal = .nearby
        completedProductTourSteps = []
        signedInOnboardingInitialStep = .welcome
        signedInOnboardingStartedAt = .now
        showsSignedInOnboarding = true
#endif
    }

    private func scheduleSignedInOnboardingIfNeeded() {
        guard requiresSignedInOnboarding,
              !showsSignedInOnboarding else { return }
        productTourGoal = authModel.capturePreferences.onboardingGoal ?? .nearby
        completedProductTourSteps = []
        signedInOnboardingInitialStep = .welcome
        signedInOnboardingStartedAt = nil
        showsSignedInOnboarding = true
    }

    private var requiresSignedInOnboarding: Bool {
#if DEBUG
        if MugshotLaunchEnvironment.shouldShowSignedInOnboardingDesignQA {
            // Once presented, the introduction and tour own the cover.
            return !didPresentOnboardingDesignQA
        }
#endif
        return false
    }

    private var signedInOnboardingPresentation: Binding<Bool> {
        Binding(
            get: { showsSignedInOnboarding || productTourStep != nil || requiresSignedInOnboarding },
            set: { isPresented in
                if isPresented {
                    showsSignedInOnboarding = true
                } else if !requiresSignedInOnboarding {
                    showsSignedInOnboarding = false
                }
            }
        )
    }

    private func scheduleGuestIntroductionIfNeeded() {
        guard MugshotGuestIntroductionPolicy.shouldPresent(
            hasSeen: hasSeenGuestIntroduction,
            hasAuthenticatedNavigation: hasAuthenticatedNavigation,
            isUITesting: MugshotLaunchEnvironment.isUITesting
        ),
        authenticationPrompt == nil,
        !showsGuestSavedMerge,
        !showsSignedInOnboarding,
        !showsGuestIntroduction else { return }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            guard MugshotGuestIntroductionPolicy.shouldPresent(
                hasSeen: hasSeenGuestIntroduction,
                hasAuthenticatedNavigation: hasAuthenticatedNavigation,
                isUITesting: MugshotLaunchEnvironment.isUITesting
            ),
            authenticationPrompt == nil,
            !showsGuestSavedMerge,
            !showsSignedInOnboarding else { return }
            guestIntroductionStartedAt = .now
            guestIntroductionCompleted = false
            MugshotAnalytics.shared.capture(.guestIntroductionStarted)
            showsGuestIntroduction = true
        }
    }

    private func completeGuestIntroduction() {
        guestIntroductionCompleted = true
        hasSeenGuestIntroduction = true
        let duration = guestIntroductionDurationSeconds
        MugshotAnalytics.shared.capture(
            .guestIntroductionCompleted(durationSeconds: duration)
        )
        MugshotAnalytics.shared.capture(
            .timeToFirstValue(value: "map_available", durationSeconds: duration)
        )
        showsGuestIntroduction = false
    }

    private func handleGuestIntroductionDismissed() {
        if !guestIntroductionCompleted {
            MugshotAnalytics.shared.capture(.guestIntroductionDismissed)
        }
        hasSeenGuestIntroduction = true
        guestIntroductionStartedAt = nil
        guestIntroductionCompleted = false
    }

    private var guestIntroductionDurationSeconds: Int {
        guard let guestIntroductionStartedAt else { return 0 }
        return Int(Date().timeIntervalSince(guestIntroductionStartedAt).rounded())
    }

    private var localAccountScope: LocalAccountScope {
        .forUserID(
            authModel.authenticatedUser?.id
                ?? dataManager.appData.currentUser?.id
        )
    }

    private func activateRecipeInbox() {
        #if DEBUG && targetEnvironment(simulator)
        // The isolated Home fixture deliberately runs without the auth service.
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-home-guest") {
            RecipeInboxCoordinator.shared.activate(.guest)
            return
        }
        #endif
        switch authModel.status {
        case .signedIn, .sessionUnavailable:
            RecipeInboxCoordinator.shared.activate((authModel.authenticatedUser?.id).map(LocalAccountScope.user))
        case .signedOut:
            RecipeInboxCoordinator.shared.activate(.guest)
        default:
            RecipeInboxCoordinator.shared.activate(nil)
        }
    }

    private func activateLocalStorage(scope: LocalAccountScope? = nil) {
        let resolvedScope = scope ?? localAccountScope
        SipDraftStore.shared.activate(scope: resolvedScope)
        CafeVisibilityPreferenceStore.shared.activate(scope: resolvedScope)
        try? PhotoCache.shared.activate(
            scope: resolvedScope,
            migratingKnownKeys: knownLegacyPhotoKeys(for: resolvedScope)
        )
    }

    private func knownLegacyPhotoKeys(for scope: LocalAccountScope) -> Set<String> {
        guard let userID = scope.userID else { return [] }
        return Set(
            dataManager.appData.visits
                .filter { $0.userId == userID }
                .flatMap(\.photos)
        )
    }
}

extension PendingPlaceImportRecovery {
    var keepActionTitle: String {
        command.wantToTry ? "Keep in Want to Try" : "Finish without a list"
    }

    var destinationMessage: String {
        let destination = command.destinationListTitle ?? "the selected list"
        let message = "Mugshot couldn’t add \(command.name) to \(destination)."
        let visibility = eligibleLists.isEmpty ? "" : " People who can view a list can see the cafe."
        return "\(message)\(visibility) Not now leaves the request queued."
    }
}

struct MugshotConnectionNotice: View {
    enum Kind { case reminder, session }
    let kind: Kind
    let message: String
    let retry: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showingDetails = false

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            if !textSize.isAccessibilitySize {
                Image(systemName: "wifi.exclamationmark")
                    .foregroundStyle(Color.roastBrown)
                    .accessibilityHidden(true)
            }
            if textSize.isAccessibilitySize {
                details
            } else {
                ViewThatFits(in: .vertical) {
                    explanation
                    details
                }
                .frame(maxWidth: .infinity, maxHeight: 136, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: retry) {
                Text(kind == .session ? "Retry" : "Try again")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.roastBrown)
                    .frame(minWidth: 60, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(kind == .session ? "sessionUnavailableBanner.retry" : "mugsy.destination.retry")
        }
        .frame(maxWidth: 680, alignment: .leading)
        .padding(.horizontal, DesignSystem.Space.md)
        .padding(.vertical, DesignSystem.Space.xs)
        .frame(maxWidth: .infinity)
        .background(kind == .session ? Color.sandBeige : Color.mugshotMint.opacity(0.45))
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(kind == .session ? "sessionUnavailableBanner" : "mugsy.destination.notice")
        .alert(kind == .session ? "Session unavailable" : "Reminder unavailable", isPresented: $showingDetails) {
            Button("Close", role: .cancel) {}
        } message: {
            Text(message)
        }
    }

    private var details: some View {
        Button { showingDetails = true } label: {
            Label(kind == .session ? "Session issue" : "Reminder issue", systemImage: "info.circle")
                .font(.footnote.weight(.medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.espressoBrown)
        .accessibilityValue(message)
        .accessibilityHint(kind == .session ? "Shows session details" : "Shows reminder details")
        .accessibilityIdentifier(kind == .session ? "sessionUnavailableBanner.details" : "mugsy.destination.details")
    }

    private var explanation: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(Color.espressoBrown)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MugshotBottomNavHiddenPreferenceKey: PreferenceKey {
    static var defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    func mugshotBottomNavHidden(_ isHidden: Bool = true) -> some View {
        preference(key: MugshotBottomNavHiddenPreferenceKey.self, value: isHidden)
    }
}

private struct AuthenticationPrompt: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct GuestSavedMergeView: View {
    @ObservedObject var dataManager: DataManager
    @EnvironmentObject private var authModel: AppAuthModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private var cafes: [Cafe] {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting, ProcessInfo.processInfo.arguments.contains("--ui-testing-entry=merge") {
            return SavedAuditFixtures.appData(for: .populated, signedOut: true).cafes
                .filter { $0.isFavorite || $0.wantToTry }
        }
#endif
        return authModel.pendingGuestSavedCafes
    }

    private var favoriteCount: Int { cafes.filter(\.isFavorite).count }
    private var wantToTryCount: Int { cafes.filter(\.wantToTry).count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Merge your guest saves?")
                            .mugshotDisplay(size: 30)
                            .foregroundColor(.espressoBrown)
                        Text("Bring these cafes into this account. A cafe can be in both groups.")
                            .font(.body)
                            .foregroundColor(.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    let stats = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
                    stats {
                        mergeStat(title: "Favorites", value: favoriteCount, icon: "heart.fill")
                        mergeStat(title: "Want to Try", value: wantToTryCount, icon: "bookmark.fill")
                    }

                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(cafes.prefix(4)) { cafe in
                            HStack(spacing: 10) {
                                Image(systemName: cafe.isFavorite ? "heart.fill" : "bookmark.fill")
                                    .accessibilityLabel(cafe.isFavorite && cafe.wantToTry
                                        ? "Favorite and Want to Try"
                                        : (cafe.isFavorite ? "Favorite" : "Want to Try"))
                                    .foregroundStyle(Color.mugshotSageText)
                                    .frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cafe.name)
                                        .font(.body.weight(.semibold))
                                        .foregroundColor(.espressoBrown)
                                    if !cafe.address.isEmpty {
                                        Text(cafe.address)
                                            .font(.footnote)
                                            .foregroundStyle(Color.roastBrown)
                                            .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .accessibilityElement(children: .combine)
                        }

                        if cafes.count > 4 {
                            Text("And \(cafes.count - 4) more")
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.secondaryText)
                        }
                    }

                    Divider()
                    Text("Merging moves any guest Home recipes, makes, drafts, beans and equipment to this account on this device before the cafes sync. Choose Not now to keep guest saves separate.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)

                    if let error = authModel.guestSavedMergeError {
                        Text(error)
                            .font(.subheadline)
                            .foregroundColor(.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        Task {
                            if await authModel.mergeGuestSaved(dataManager: dataManager) {
                                dismiss()
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if authModel.isMergingGuestSaved {
                                ProgressView().tint(.foamWhite)
                            }
                            Text("Merge \(cafes.count) cafe\(cafes.count == 1 ? "" : "s")")
                                .font(.body.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(authModel.isMergingGuestSaved)

                    Button {
                        authModel.postponeGuestSavedMerge()
                        dismiss()
                    } label: {
                        Text("Not now")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.roastBrown)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(authModel.isMergingGuestSaved)
                }
                .padding(20)
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
            }
            .clipped()
            .background(Color.creamWhite)
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private func mergeStat(title: String, value: Int, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondaryText)
            Text("\(value)")
                .font(.title2.weight(.semibold))
                .foregroundColor(.espressoBrown)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct MugshotBottomNav: View {
    let selectedTab: MugshotTab
    let onSelect: (MugshotTab) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    let onReselect: (MugshotTab) -> Void
    @State private var dragPosition: CGFloat?
    @State private var isSettlingSelection = false
    @State private var lastReselectedTab: MugshotTab?
    @State private var lastReselectionAt = Date.distantPast

    private enum Metrics {
        static let contentHeight: CGFloat = 62
        static let standardItemWidth: CGFloat = 60
        static let addControlDiameter: CGFloat = 52
        static let lensWidth: CGFloat = 70
        static let lensHeight: CGFloat = 66
        static let lensCornerRadius: CGFloat = 25
        static let iconSize: CGFloat = 20
        static let addIconSize: CGFloat = 22
        static let labelSize: CGFloat = 11
    }

    static let height = Metrics.contentHeight + 6 + 7 + 16

    private let items: [MugshotTabItem] = [
        MugshotTabItem(tab: .map, title: "Map", icon: "map"),
        MugshotTabItem(tab: .feed, title: "Feed", icon: "square.grid.2x2"),
        MugshotTabItem(tab: .add, title: "Add", icon: "plus"),
        MugshotTabItem(tab: .saved, title: "Saved", icon: "bookmark"),
        MugshotTabItem(tab: .journal, title: "Journal", icon: "book.closed")
    ]

    var body: some View {
        ZStack {
            glassNavigationLayer

            addForegroundIconLayer
                .frame(height: Metrics.contentHeight)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if showsRestingSelection {
                restingSelectedLayer
                    .frame(height: Metrics.contentHeight)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 7)
        .modifier(MugshotBottomNavGlassStyle())
        .frame(maxWidth: 680)
        .padding(.horizontal, 12)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private var glassNavigationLayer: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 14) {
                navItems
            }
        } else {
            navItems
        }
    }

    private var navItems: some View {
        GeometryReader { proxy in
            let lensPosition = activeLensPosition(width: proxy.size.width)

            ZStack {
                HStack(alignment: .center, spacing: 0) {
                    ForEach(items) { item in
                        Button {
                            settleSelection(on: item.tab)
                        } label: {
                            baseItem(item)
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .accessibilityLabel(item.title)
                        .accessibilityIdentifier("mugshot.tab.\(item.title.lowercased())")
                        .accessibilityValue(selectedTab == item.tab ? "Selected" : "")
                        .accessibilityHint(item.tab == .add ? "Opens the guided sip composer" : "Switches to the \(item.title) tab")
                        .accessibilityAddTraits(selectedTab == item.tab ? .isSelected : [])
                        .accessibilityShowsLargeContentViewer {
                            Label(item.title, systemImage: item.icon)
                        }
                    }
                }

                if !showsRestingSelection {
                    mintIconLayer
                        .mask {
                            selectionShape
                                .frame(width: Metrics.lensWidth, height: Metrics.lensHeight)
                                .position(x: lensPosition, y: proxy.size.height / 2)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                selectionGlassLens
                    .position(x: lensPosition, y: proxy.size.height / 2)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .highPriorityGesture(dragGesture(width: proxy.size.width))
            .simultaneousGesture(
                SpatialTapGesture()
                    .onEnded { value in
                        let target = nearestTab(to: value.location.x, width: proxy.size.width)
                        guard target == selectedTab else { return }
                        performReselection(on: target)
                    }
            )
        }
        .frame(height: Metrics.contentHeight)
    }

    @ViewBuilder
    private func baseItem(_ item: MugshotTabItem) -> some View {
        if showsRestingSelection, item.tab == selectedTab, item.tab != .add {
            // Keep a rendered hit target beneath the separate selected-state
            // layer. A fully clear label can be dropped from hit testing by
            // the native glass container, which prevents same-tab reselection.
            restingSelectedItem(item)
                .opacity(0.001)
        } else if item.tab == .add {
            addButton
        } else {
            standardItem(item)
        }
    }

    private func standardItem(_ item: MugshotTabItem) -> some View {
        VStack(spacing: 3) {
            Image(systemName: item.icon)
                .font(.system(size: Metrics.iconSize, weight: .semibold))
            Text(item.title)
                .font(.system(size: Metrics.labelSize, weight: .semibold))
        }
        .foregroundColor(.tertiaryText)
        .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
    }

    private var addButton: some View {
        let control = Color.clear
            .frame(width: Metrics.addControlDiameter, height: Metrics.addControlDiameter)

        return VStack(spacing: 2) {
            control
                .background(.ultraThinMaterial, in: Circle())
                .overlay(
                    Circle()
                        .stroke(Color.foamWhite.opacity(0.48), lineWidth: 1)
                )
                .shadow(
                    color: Color.black.opacity(0.08),
                    radius: 7,
                    x: 0,
                    y: 4
                )

            Text("Add")
                .font(.system(size: Metrics.labelSize, weight: .semibold))
                .foregroundColor(.tertiaryText)
        }
        .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
    }

    private var mintIconLayer: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(items) { item in
                Group {
                    if item.tab == .add {
                        Color.clear
                            .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
                    } else {
                        mintStandardIcon(item)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func mintStandardIcon(_ item: MugshotTabItem) -> some View {
        VStack(spacing: 3) {
            Image(systemName: selectedIcon(for: item.icon))
                .font(.system(size: Metrics.iconSize, weight: .bold))
                .foregroundColor(.mugshotMint)
            Text(item.title)
                .font(.system(size: Metrics.labelSize, weight: .semibold))
                .hidden()
        }
        .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
    }

    private var selectionGlassLens: some View {
        Group {
            if #available(iOS 26.0, *) {
                Color.clear
                    .frame(width: Metrics.lensWidth, height: Metrics.lensHeight)
                    .glassEffect(
                        .clear.interactive(),
                        in: .rect(cornerRadius: Metrics.lensCornerRadius)
                    )
                    .overlay(selectionStroke)
            } else {
                RoundedRectangle(cornerRadius: Metrics.lensCornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .frame(width: Metrics.lensWidth, height: Metrics.lensHeight)
                    .overlay(selectionStroke)
            }
        }
        .shadow(color: Color.mugshotSage.opacity(0.12), radius: 8, x: 0, y: 3)
        .accessibilityHidden(true)
    }

    private var selectionShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.lensCornerRadius, style: .continuous)
    }

    private var selectionStroke: some View {
        selectionShape.stroke(Color.foamWhite.opacity(0.50), lineWidth: 1)
    }

    private var showsRestingSelection: Bool {
        dragPosition == nil && !isSettlingSelection
    }

    private var addForegroundIconLayer: some View {
        GeometryReader { proxy in
            let lensPosition = activeLensPosition(width: proxy.size.width)

            ZStack {
                addIconStrip(color: .tertiaryText)

                addIconStrip(color: .mugshotMint)
                    .mask {
                        selectionShape
                            .frame(width: Metrics.lensWidth, height: Metrics.lensHeight)
                            .position(x: lensPosition, y: proxy.size.height / 2)
                    }
            }
        }
    }

    private func addIconStrip(color: Color) -> some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(items) { item in
                Group {
                    if item.tab == .add {
                        addForegroundIcon(color: color)
                    } else {
                        Color.clear
                            .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func addForegroundIcon(color: Color) -> some View {
        VStack(spacing: 2) {
            Image(systemName: "plus")
                .font(.system(size: Metrics.addIconSize, weight: .bold))
                .foregroundColor(color)
                .frame(width: Metrics.addControlDiameter, height: Metrics.addControlDiameter)
            Text("Add")
                .font(.system(size: Metrics.labelSize, weight: .semibold))
                .hidden()
        }
        .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
    }

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .local)
            .onChanged { value in
                let position = clamped(position: value.location.x, width: width)
                isSettlingSelection = false
                dragPosition = position
            }
            .onEnded { value in
                let target = nearestTab(to: value.location.x, width: width)
                settleSelection(on: target)
            }
    }

    private var restingSelectedLayer: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(items) { item in
                Group {
                    if item.tab == selectedTab {
                        restingSelectedItem(item)
                    } else {
                        Color.clear
                            .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func restingSelectedItem(_ item: MugshotTabItem) -> some View {
        if item.tab == .add {
            VStack(spacing: 2) {
                Image(systemName: "plus")
                    .font(.system(size: Metrics.addIconSize, weight: .bold))
                    .frame(width: Metrics.addControlDiameter, height: Metrics.addControlDiameter)
                    .foregroundColor(.mugshotMint)
                Text(item.title)
                    .font(.system(size: Metrics.labelSize, weight: .bold))
                    .foregroundColor(.mugshotSageText)
            }
            .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
        } else {
            VStack(spacing: 3) {
                Image(systemName: selectedIcon(for: item.icon))
                    .font(.system(size: Metrics.iconSize, weight: .bold))
                    .foregroundColor(.mugshotMint)
                Text(item.title)
                    .font(.system(size: Metrics.labelSize, weight: .bold))
                    .foregroundColor(.mugshotSageText)
            }
            .frame(width: Metrics.standardItemWidth, height: Metrics.contentHeight)
        }
    }

    private func settleSelection(on target: MugshotTab) {
        guard target != selectedTab || dragPosition != nil else {
            performReselection(on: target)
            return
        }

        isSettlingSelection = true
        withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.base) {
            onSelect(target)
            dragPosition = nil
        } completion: {
            guard dragPosition == nil else { return }
            isSettlingSelection = false
        }
    }

    private func performReselection(on target: MugshotTab) {
        let now = Date()
        guard lastReselectedTab != target || now.timeIntervalSince(lastReselectionAt) > 0.25 else {
            return
        }
        lastReselectedTab = target
        lastReselectionAt = now
        onReselect(target)
        MugshotHaptic.softImpact.play()
    }

    private func activeLensPosition(width: CGFloat) -> CGFloat {
        if let dragPosition {
            return clamped(position: dragPosition, width: width)
        }

        let itemWidth = width / CGFloat(items.count)
        let selectedIndex = items.firstIndex { $0.tab == selectedTab } ?? 0
        return itemWidth * (CGFloat(selectedIndex) + 0.5)
    }

    private func nearestTab(to position: CGFloat, width: CGFloat) -> MugshotTab {
        guard width > 0 else { return selectedTab }
        let itemWidth = width / CGFloat(items.count)
        let index = Int((position / itemWidth).rounded(.down))
        return items[min(max(index, 0), items.count - 1)].tab
    }

    private func clamped(position: CGFloat, width: CGFloat) -> CGFloat {
        let inset = min(Metrics.lensWidth, width / CGFloat(items.count)) / 2
        return min(max(position, inset), width - inset)
    }

    private func selectedIcon(for icon: String) -> String {
        switch icon {
        case "bookmark":
            return "bookmark.fill"
        case "book.closed":
            return "book.closed.fill"
        case "map":
            return "map.fill"
        case "square.grid.2x2":
            return "square.grid.2x2.fill"
        default:
            return icon
        }
    }

}

private struct MugshotBottomNavGlassStyle: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)

        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .rect(cornerRadius: 36))
                .overlay(shape.stroke(Color.foamWhite.opacity(0.58), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.11), radius: 20, x: 0, y: -5)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.mugshotLine.opacity(0.72), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.11), radius: 20, x: 0, y: -5)
        }
    }
}

private struct MugshotTabItem: Identifiable {
    let tab: MugshotTab
    let title: String
    let icon: String

    var id: MugshotTab { tab }
}

private struct MugshotTabActiveKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var isMugshotTabActive: Bool {
        get { self[MugshotTabActiveKey.self] }
        set { self[MugshotTabActiveKey.self] = newValue }
    }
}
extension Notification.Name { static let mugshotSafetyAccessChanged = Notification.Name("mugshot.safetyAccessChanged") }
