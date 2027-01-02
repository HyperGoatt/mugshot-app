//
//  MugshotRootView.swift
//  testMugshot
//

import CryptoKit
import SwiftUI

struct MugshotRootView: View {
    @ObservedObject var dataManager: DataManager
    @StateObject private var authModel = AppAuthModel()
    @StateObject private var friendInviteRouter = FriendInviteRouter.shared
    @State private var authCallbackQueue = MugshotAuthCallbackQueue()
    @AppStorage(MugshotFirstLaunchPolicy.completedKey) private var completedFirstLaunchEducation = false
    @State private var firstLaunchLandingTab: MugshotTab?
    @State private var startsCreatingAccount = true
    @State private var profileSetupGate: ProfileSetupGate = .checking
#if DEBUG
    @State private var liveTour = false
    @State private var pendingLiveCafe = DebugCafeArea.requested != nil
        || ProcessInfo.processInfo.arguments.contains("--debug-open-live-cafe")
    @State private var showsStandaloneMugsyStudio = ProcessInfo.processInfo.arguments.contains("--debug-open-mugsy-reminder-studio")
#endif
    
    @ViewBuilder var body: some View {
        #if DEBUG
        rootScene
            .sheet(isPresented: $liveTour) {
                if let region = DebugCafeArea.requested {
                    DebugCafeArea(region: region, dataManager: dataManager)
                        .environmentObject(authModel)
                } else {
                    let args = ProcessInfo.processInfo.arguments
                    let index = args.first(where: { $0.hasPrefix("--cafe-stop=") })
                        .flatMap { Int($0.dropFirst("--cafe-stop=".count)) } ?? 0
                    CafePlaceTour(dataManager: dataManager, initial: index)
                        .environmentObject(authModel)
                }
            }
        #else
        contentScene
        #endif
    }

    #if DEBUG
    @ViewBuilder private var rootScene: some View {
        #if targetEnvironment(simulator)
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-sheet-import") {
            SocialSheetPreview(recipe: ProcessInfo.processInfo.arguments.contains("--ui-testing-sheet-recipe"))
        } else { contentScene }
        #else
        contentScene
        #endif
    }

    // A single live development check. Never seed the catalog or change saved
    // data to present the sheet. Normal launches do not instantiate Places.
    private func presentLiveCafeIfRequested() {
        guard pendingLiveCafe, DebugCafeArea.requested != nil || CafePlaces.enabled else { return }
        pendingLiveCafe = false
        liveTour = true
    }
    #endif

    private var contentScene: some View {
        Group {
#if DEBUG
            if showsStandaloneMugsyStudio {
                NavigationStack { MugsyReminderStudioView(onClose: { showsStandaloneMugsyStudio = false }) }
            } else if MugshotLaunchEnvironment.isUITesting,
                      ProcessInfo.processInfo.arguments.contains("--ui-testing-map-controls") {
                MapControlsPreview()
            } else if MugshotLaunchEnvironment.isUITesting,
                      ProcessInfo.processInfo.arguments.contains("--ui-testing-list-controls") {
                CafeListControlsPreview()
            } else if MugshotLaunchEnvironment.isUITesting,
               ProcessInfo.processInfo.arguments.contains("--ui-testing-activity-inbox") {
                ActivityInboxPreviewHost()
            } else if MugshotLaunchEnvironment.isUITesting,
               ProcessInfo.processInfo.arguments.contains("--ui-testing-mugsy-reminders") {
                MugsyReminderPreviewHost()
            } else if MugshotLaunchEnvironment.isUITesting,
               ProcessInfo.processInfo.arguments.contains("--ui-testing-weekly-pour") {
                WeeklyPourPreviewHost()
            } else if MugshotLaunchEnvironment.isUITesting, let preview = AccountEntryPreview.current {
                accountPreview(preview)
            } else if MugshotLaunchEnvironment.shouldShowFirstLaunchOnboardingDesignQA {
                firstLaunchEducation
            } else if MugshotLaunchEnvironment.shouldShowSignedInOnboardingDesignQA {
                MainTabView(dataManager: dataManager)
            } else if MugshotLaunchEnvironment.isUITesting,
                      let preview = PublishStatusPreviewHost.current {
                preview
            } else if MugshotLaunchEnvironment.shouldShowRecoveryBannerDesignQA {
                AutomaticSipRecoveryBannerPreviewHost()
            } else if MugshotLaunchEnvironment.shouldShowMugsySceneDesignQA {
                NavigationStack {
                    MugsyStudioView()
                }
            } else if MugshotLaunchEnvironment.isUITesting, let sample = HomeRecipePreviewHost.sample {
                HomeRecipePreviewHost(sample: sample)
            } else if MugshotLaunchEnvironment.shouldShowHomeWorkbenchDesignQA {
                NavigationStack {
                    HomeWorkbenchLabGallery(
                        initialState: MugshotLaunchEnvironment.homeWorkbenchDesignQAState
                    )
                }
            } else if MugshotLaunchEnvironment.shouldShowEditorialProfileDesignQA
                        || MugshotLaunchEnvironment.shouldShowEditorialOwnerProfileDesignQA {
                EditorialProfilePreviewHost(
                    showsOwnerControls: MugshotLaunchEnvironment.shouldShowEditorialOwnerProfileDesignQA
                )
            } else if MugshotLaunchEnvironment.shouldShowFeedRefreshDesignQA {
                FeedRefreshPreviewHost()
            } else if MugshotLaunchEnvironment.shouldShowEditSipDesignQA {
                EditSipPreviewHost()
            } else if MugshotLaunchEnvironment.shouldShowPeopleRecapDesignQA {
                JournalPeopleRecapPreviewHost()
            } else if MugshotLaunchEnvironment.shouldShowPeopleHubDesignQA {
                PeopleDiscoveryHubPreviewHost(dataManager: dataManager)
            } else if MugshotLaunchEnvironment.shouldShowSipDetailDesignQA {
                SipDetailPreviewHost(presentation: .previewOwner)
            } else if MugshotLaunchEnvironment.isUITesting {
                MainTabView(dataManager: dataManager)
            } else if !completedFirstLaunchEducation {
                firstLaunchEducation
            } else {
                authenticatedRoot
            }
#else
            if MugshotLaunchEnvironment.isUITesting {
                MainTabView(dataManager: dataManager)
            } else if !completedFirstLaunchEducation {
                firstLaunchEducation
            } else {
                authenticatedRoot
            }
#endif
        }
        .environmentObject(authModel)
        .modifier(MugshotDebugDynamicTypeModifier())
        .modifier(MugshotDebugReduceMotionModifier())
        .preferredColorScheme(preferredRootColorScheme)
        .task {
            guard !MugshotLaunchEnvironment.isUITesting else { return }
            await PerformanceMonitor.measure("Session restore") {
                await authModel.restoreSession(dataManager: dataManager)
            }
            startAnalyticsAfterRecovery()
            await processPendingAuthCallbacks()
            #if DEBUG
            presentLiveCafeIfRequested()
            #endif
        }
        .onOpenURL { url in
            _ = friendInviteRouter.enqueue(url: url)
            guard authCallbackQueue.enqueue(url) else { return }
            Task {
                await processPendingAuthCallbacks()
            }
        }
        .onChange(of: authModel.status) { _, status in
            startAnalyticsAfterRecovery()
            guard status != .checking,
                  authCallbackQueue.pendingCount > 0 else { return }
            Task {
                await processPendingAuthCallbacks()
            }
        }
        .onChange(of: authModel.authenticatedUser?.id) { previousUserID, userID in
            if previousUserID != nil, previousUserID != userID {
                MugshotAnalytics.shared.reset()
            }
            if let userID {
                MugshotAnalytics.shared.identify(userID: userID)
            }
            profileSetupGate = .checking
        }
        .task(id: authModel.authenticatedUser?.id) {
            await refreshProfileSetupGate()
        }
    }

#if DEBUG
    private enum AccountEntryPreview: String {
        case signIn, register, password, profile, unavailable, guest, merge, loading, configuration

        static var current: AccountEntryPreview? {
            let prefix = "--ui-testing-entry="
            guard let value = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }) else {
                return nil
            }
            return Self(rawValue: String(value.dropFirst(prefix.count)))
        }
    }

    @ViewBuilder
    private func accountPreview(_ preview: AccountEntryPreview) -> some View {
        switch preview {
        case .signIn, .register:
            AuthEntryView(
                dataManager: dataManager,
                contextTitle: preview == .register ? "Create your Mugshot account" : "Welcome back",
                contextMessage: "Sign in to keep your sips, friends, and profile together.",
                startsCreatingAccount: preview == .register
            )
        case .password:
            PasswordRecoveryView(dataManager: dataManager)
        case .profile:
            RequiredProfileSetupView(dataManager: dataManager, requiresUsernameConfirmation: true) {}
        case .unavailable:
            ProfileSetupUnavailableView(message: "We couldn’t load your profile. Check your connection.",
                                        onRetry: {}, onSignOut: {})
        case .guest:
            MugsyGuestIntroductionView(onContinue: {})
        case .merge:
            GuestSavedMergeView(dataManager: dataManager)
        case .loading:
            AuthLoadingView()
        case .configuration:
            SupabaseConfigurationRequiredView(message: "Mugshot is temporarily unavailable.")
        }
    }
#endif

    private var preferredRootColorScheme: ColorScheme? {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-weekly-pour") { return nil }
#endif
        return .light
    }

    private func startAnalyticsAfterRecovery() {
        guard !MugshotLaunchEnvironment.isUITesting, authModel.canStartAnalytics else { return }
        MugshotAnalytics.shared.configure(discardPriorIdentity: authModel.authenticatedUser == nil)
        if let userID = authModel.authenticatedUser?.id {
            MugshotAnalytics.shared.identify(userID: userID)
        }
    }

    @ViewBuilder
    private var authenticatedRoot: some View {
        switch authModel.status {
        case .checking:
            AuthLoadingView()
        case .configurationRequired(let message):
            SupabaseConfigurationRequiredView(message: message)
        case .working:
            AuthLoadingView()
        case .signedOut, .sessionUnavailable, .failed:
            AuthEntryView(
                dataManager: dataManager,
                contextTitle: startsCreatingAccount ? "Create your Mugshot account" : "Welcome back",
                contextMessage: "Sign in to keep your sips, friends, and profile together.",
                showsCloseButton: false,
                startsCreatingAccount: startsCreatingAccount
            )
        case .signedIn:
            signedInRoot
        }
    }

    private var firstLaunchEducation: some View {
        MugshotFirstLaunchOnboardingView(
            onCreateAccount: { landingTab in
                firstLaunchLandingTab = landingTab
                startsCreatingAccount = true
                completedFirstLaunchEducation = true
            },
            onSignIn: { landingTab in
                firstLaunchLandingTab = landingTab
                startsCreatingAccount = false
                completedFirstLaunchEducation = true
            }
        )
    }

    @ViewBuilder
    private var signedInRoot: some View {
        switch profileSetupGate {
        case .checking:
            AuthLoadingView()
        case .required(let state):
            RequiredProfileSetupView(
                dataManager: dataManager,
                requiresUsernameConfirmation: state.requiresUsernameConfirmation
            ) {
                profileSetupGate = .complete
            }
        case .unavailable(let message):
            ProfileSetupUnavailableView(
                message: message,
                onRetry: { Task { await refreshProfileSetupGate() } },
                onSignOut: { Task { await authModel.signOut(dataManager: dataManager) } }
            )
        case .complete:
            MainTabView(dataManager: dataManager, initialTab: firstLaunchLandingTab ?? .feed)
        }
    }

    @MainActor
    private func refreshProfileSetupGate() async {
        guard authModel.status == .signedIn,
              authModel.authenticatedUser != nil else {
            profileSetupGate = .checking
            return
        }
        do {
            let service = ProfileSetupService(client: try SupabaseClientProvider.shared.client())
            let state = try await service.state()
            guard !Task.isCancelled else { return }
            profileSetupGate = state.isComplete ? .complete : .required(state)
        } catch {
            profileSetupGate = .unavailable(
                "Mugshot couldn't confirm your profile setup. Try again so a temporary username is never published as your chosen handle."
            )
        }
    }

    private func processPendingAuthCallbacks() async {
        while let url = authCallbackQueue.nextIfReady(
            authModel.status != .checking
        ) {
            let result = await authModel.handleAuthCallback(
                url,
                dataManager: dataManager
            )
            switch result {
            case .retry:
                authCallbackQueue.retryCurrentCallback()
                return
            case .ignored, .consumed:
                authCallbackQueue.completeCurrentCallback()
            }
        }
    }
}

private enum ProfileSetupGate: Equatable {
    case checking
    case required(ProfileSetupState)
    case unavailable(String)
    case complete
}

private struct ProfileSetupUnavailableView: View {
    let message: String
    let onRetry: () -> Void
    let onSignOut: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(size: 62, weight: .medium))
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)

                Text("Profile setup needs a moment")
                    .mugshotDisplay(size: 30)
                    .foregroundStyle(Color.espressoBrown)

                Text(message)
                    .font(.body)
                    .foregroundStyle(Color.secondaryText)
                    .multilineTextAlignment(.center)

                Button("Try again", action: onRetry)
                    .buttonStyle(PrimaryButtonStyle())

                Button(action: onSignOut) {
                    Text("Sign out")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .defaultScrollAnchor(.center, for: .alignment)
        .multilineTextAlignment(.center)
        .background(Color.creamWhite)
    }
}

struct MugshotDebugDynamicTypeModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
#if DEBUG
        if MugshotLaunchEnvironment.shouldUseAccessibilityXXXL {
            content.environment(\.dynamicTypeSize, .accessibility5)
        } else {
            content
        }
#else
        content
#endif
    }
}

private struct MugshotDebugReduceMotionModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
#if DEBUG
        if MugshotLaunchEnvironment.shouldUseReduceMotion {
            content.environment(\.mugshotReduceMotionOverride, true)
        } else {
            content
        }
#else
        content
#endif
    }
}

/// Keeps email confirmation and recovery callbacks safe while the initial
/// session restore owns the auth client. It also prevents duplicate SwiftUI
/// URL delivery from exchanging the same one-time link twice.
struct MugshotAuthCallbackQueue {
    private struct Item: Equatable {
        let url: URL
        let fingerprint: Data
    }

    private var pending: [Item] = []
    private var inFlight: Item?
    private var consumedFingerprints: Set<Data> = []

    var pendingCount: Int { pending.count }
    var isProcessing: Bool { inFlight != nil }

    @discardableResult
    mutating func enqueue(_ url: URL) -> Bool {
        guard MugshotAuthCallbackRoute.resolve(url) != nil else { return false }
        let fingerprint = Data(
            SHA256.hash(data: Data(url.absoluteString.utf8))
        )
        guard !consumedFingerprints.contains(fingerprint),
              inFlight?.fingerprint != fingerprint,
              !pending.contains(where: { $0.fingerprint == fingerprint }) else {
            return true
        }
        pending.append(Item(url: url, fingerprint: fingerprint))
        return true
    }

    mutating func nextIfReady(_ isReady: Bool) -> URL? {
        guard isReady, inFlight == nil, !pending.isEmpty else { return nil }
        let item = pending.removeFirst()
        inFlight = item
        return item.url
    }

    mutating func completeCurrentCallback() {
        guard let inFlight else { return }
        consumedFingerprints.insert(inFlight.fingerprint)
        self.inFlight = nil
    }

    mutating func retryCurrentCallback() {
        guard let inFlight else { return }
        pending.insert(inFlight, at: 0)
        self.inFlight = nil
    }
}
