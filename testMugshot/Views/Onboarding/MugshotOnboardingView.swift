import SwiftUI

enum MugshotGuestIntroductionPolicy {
    static let storageKey = "MugshotActivation.guestIntroduction.v1.seen"

    static func shouldPresent(
        hasSeen: Bool,
        hasAuthenticatedNavigation: Bool,
        isUITesting: Bool
    ) -> Bool {
        !hasSeen && !hasAuthenticatedNavigation && !isUITesting
    }
}

struct MugsyGuestIntroductionView: View {
    let onContinue: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 12) {
                        Text("Find a cafe for later")
                            .mugshotDisplay(size: 30)
                            .foregroundStyle(Color.espressoBrown)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 0)
                        MugsyAnimatedView(
                            configuration: MugsyPlacement.onboarding.configuration,
                            action: .entering,
                            tapBehavior: MugsyPlacement.onboarding.tapBehavior
                        )
                        .frame(width: 88, height: 88)
                        .accessibilityHidden(true)
                    }
                    Text("As a guest, you can explore the Map and save cafes on this device. Sign in to log a sip or connect with friends.")
                        .font(.body)
                        .foregroundStyle(Color.roastBrown)

                    GuestIntroductionRow(
                        icon: "mappin.and.ellipse",
                        title: "Return to a place",
                        detail: "Log a cafe sip to find it again on Map and in Journal."
                    )
                    GuestIntroductionRow(
                        icon: "star",
                        title: "Rate your own experience",
                        detail: "Score the drink and the cafe separately."
                    )
                    GuestIntroductionRow(
                        icon: "lock",
                        title: "Choose who can see a sip",
                        detail: "Private notes stay private. Choose who can see each post you share."
                    )

                    Button(action: onContinue) {
                        Text("Explore the Map").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityHint("Dismisses this introduction and leaves you on the Map")
                }
                .padding(20)
                .frame(maxWidth: 540)
                .frame(maxWidth: .infinity)
            }
            .background(Color.creamWhite)
            .toolbar {
                MugshotToolbarAction(placement: .cancellationAction) {
                    Button("Close", action: onContinue)
                        .accessibilityLabel("Close introduction")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

private struct GuestIntroductionRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
                .frame(minWidth: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundColor(.espressoBrown)
                Text(detail)
                    .font(.subheadline)
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Signed-in onboarding introduction

enum MugshotOnboardingStep: Int, CaseIterable, Identifiable {
    case welcome
    case map
    case personalize

    var id: Int { rawValue }
    var number: Int { rawValue + 1 }

    var primaryActionTitle: String {
        switch self {
        case .welcome: "Make it mine"
        case .map: "Show me how"
        case .personalize: "Tour the app"
        }
    }
}

enum MugshotOnboardingPlan {
    static let totalSteps = 10
}

enum MugshotSignedInOnboardingGate {
    static func requiresPresentation(
        isSignedIn: Bool,
        shouldOfferCapturePreferences: Bool,
        hasPendingGuestSavedCafes: Bool,
        hasAuthenticationPrompt: Bool,
        isGuestSavedMergePresented: Bool,
        isProductTourActive: Bool
    ) -> Bool {
        isSignedIn
            && shouldOfferCapturePreferences
            && !hasPendingGuestSavedCafes
            && !hasAuthenticationPrompt
            && !isGuestSavedMergePresented
            && !isProductTourActive
    }
}

struct MugshotSignedInOnboardingView: View {
    let initialGoal: CapturePreferenceGoal
    let initialStep: MugshotOnboardingStep
    let onStarted: () -> Void
    let onBeginTour: (CapturePreferenceGoal) -> Void
    let onSkip: () async -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var reduceMotionOverride
    @State private var step: MugshotOnboardingStep
    @State private var selectedGoal: CapturePreferenceGoal
    @State private var completedStepNumbers: Set<Int> = []
    @State private var hasStarted = false
    @State private var hasFinished = false
    @State private var isCompleting = false

    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? reduceMotion }

    init(
        initialGoal: CapturePreferenceGoal,
        initialStep: MugshotOnboardingStep = .welcome,
        onStarted: @escaping () -> Void = {},
        onBeginTour: @escaping (CapturePreferenceGoal) -> Void,
        onSkip: @escaping () async -> Void
    ) {
        self.initialGoal = initialGoal
        self.initialStep = initialStep
        self.onStarted = onStarted
        self.onBeginTour = onBeginTour
        self.onSkip = onSkip
        _step = State(initialValue: initialStep)
        _selectedGoal = State(initialValue: initialGoal)
    }

    var body: some View {
        ZStack {
            Color.creamWhite.ignoresSafeArea()

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 1).id("onboarding-top")
                        progressHeader
                        currentStepContent
                            .id(step)
                            .transition(stepTransition)
                    }
                    .frame(maxWidth: 540)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .onChange(of: step) { _, _ in
                    withAnimation(effectiveReduceMotion ? nil : MugshotMotion.reveal) {
                        proxy.scrollTo("onboarding-top", anchor: .top)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { actionBar }
        .interactiveDismissDisabled(true)
        .onAppear(perform: startAnalyticsIfNeeded)
        .onDisappear {
            guard hasStarted, !hasFinished else { return }
            MugshotAnalytics.shared.capture(
                .onboardingAbandoned(
                    step: step.number,
                    totalSteps: MugshotOnboardingPlan.totalSteps
                )
            )
        }
    }

    private var stepTransition: AnyTransition {
        effectiveReduceMotion ? .identity : .opacity
    }

    private var progressHeader: some View {
        HStack(spacing: 12) {
            if step != .welcome {
                Button(action: goBack) {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(Color.espressoBrown)
                .accessibilityLabel("Back")
            }
            Text("Step \(step.number) of \(MugshotOnboardingStep.allCases.count)")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(Color.roastBrown)
            Spacer()
        }
        .frame(minHeight: 44)
        .padding(.vertical, 8)
    }

    @ViewBuilder
    private var currentStepContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            if step == .personalize {
                Text("Let’s make Mugshot yours")
                    .mugshotDisplay(size: 30)
                    .accessibilityAddTraits(.isHeader)
                Text("What would be most useful right now?")
                    .foregroundStyle(Color.roastBrown)
                VStack(spacing: 0) {
                    ForEach(CapturePreferenceGoal.allCases) { goal in
                        goalRow(goal)
                        if goal != CapturePreferenceGoal.allCases.last { Divider() }
                    }
                }
                Text("The tour covers Map, Feed, Saved and Journal.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            } else {
                MugsyAnimatedView(
                    configuration: step == .welcome
                        ? MugsySceneFamily.playfulWavingMugsy.configuration
                        : MugsySceneFamily.cheerfulCafeScout.configuration,
                    action: .entering,
                    tapBehavior: .playfulCycle
                )
                .frame(width: 168, height: 168)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)

                Text(step == .welcome ? "Capture Every Sip" : "Every sip leaves a little map")
                    .mugshotDisplay(size: 40)
                    .accessibilityAddTraits(.isHeader)
                Text(step == .welcome
                     ? "The drink. The place. The little moment around it. Mugshot helps you remember it all."
                     : "A pin marks the cafe. Revisit the drinks that brought you there.")
                    .foregroundStyle(Color.roastBrown)
                Label(step == .welcome ? "Private by default · Yours to shape" : "Your first Mugshot starts Private",
                      systemImage: "lock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Color.espressoBrown)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func goalRow(_ goal: CapturePreferenceGoal) -> some View {
        let isSelected = selectedGoal == goal
        return Button {
            withAnimation(effectiveReduceMotion ? nil : DesignSystem.Motion.fast) {
                selectedGoal = goal
            }
            MugshotHaptic.selection.play()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: goal.systemImage)
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                Text(goal.title)
                    .font(.body.weight(.medium))
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(Color.espressoBrown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.mugshotSageText : Color.roastBrown)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mugshot.onboarding.goal.\(goal.rawValue)")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var actionBar: some View {
        VStack(spacing: 10) {
            Button(action: advance) {
                HStack(spacing: 10) {
                    if isCompleting { ProgressView().tint(.foamWhite) }
                    Text(step.primaryActionTitle)
                    if step != .welcome { Image(systemName: "arrow.right") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(isCompleting)
            .accessibilityIdentifier("mugshot.onboarding.primary")

            Button(action: skip) {
                Text("Skip tour")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(isCompleting)
            .accessibilityIdentifier("mugshot.onboarding.skip")
        }
        .frame(maxWidth: 540)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.creamWhite.opacity(0.98))
        .overlay(alignment: .top) { Divider().opacity(0.45) }
    }

    private func goBack() {
        guard let previous = MugshotOnboardingStep(rawValue: step.rawValue - 1) else { return }
        withAnimation(effectiveReduceMotion ? nil : MugshotMotion.reveal) { step = previous }
        MugshotHaptic.selection.play()
    }

    private func advance() {
        guard !isCompleting else { return }
        recordStepCompletion(step.number)
        if step == .personalize {
            hasFinished = true
            MugshotHaptic.selection.play()
            onBeginTour(selectedGoal)
            return
        }
        guard let next = MugshotOnboardingStep(rawValue: step.rawValue + 1) else { return }
        withAnimation(effectiveReduceMotion ? nil : MugshotMotion.reveal) { step = next }
        MugshotHaptic.selection.play()
    }

    private func skip() {
        guard !isCompleting else { return }
        isCompleting = true
        hasFinished = true
        Task {
            await onSkip()
            isCompleting = false
            MugshotAnalytics.shared.capture(
                .onboardingSkipped(step: step.number, totalSteps: MugshotOnboardingPlan.totalSteps)
            )
            MugshotAnalytics.shared.capture(.capturePreferencesSkipped)
        }
    }

    private func recordStepCompletion(_ number: Int) {
        guard completedStepNumbers.insert(number).inserted else { return }
        MugshotAnalytics.shared.capture(
            .onboardingStepCompleted(step: number, totalSteps: MugshotOnboardingPlan.totalSteps)
        )
    }

    private func startAnalyticsIfNeeded() {
        guard !hasStarted else { return }
        hasStarted = true
        onStarted()
        if initialStep == .welcome {
            MugshotAnalytics.shared.capture(.onboardingStarted)
            MugshotAnalytics.shared.capture(.capturePreferencesViewed(allowsSkipping: true))
            MugshotAnalytics.shared.capture(.screenViewed(.capturePreferences, source: .sheet))
        }
    }
}

// MARK: - Live product tour

enum MugshotProductTourStep: Int, CaseIterable, Identifiable {
    case map
    case feed
    case saved
    case journal
    case shareImport

    var id: Int { rawValue }
    var number: Int { rawValue + 4 }

    var tab: MugshotTab {
        switch self {
        case .map: .map
        case .feed: .feed
        case .saved: .saved
        case .journal: .journal
        case .shareImport: .map
        }
    }

    var label: String {
        switch self {
        case .map: "Your cafe map"
        case .feed: "Feed"
        case .saved: "Saved cafes"
        case .journal: "Your journal"
        case .shareImport: "Save from Google Maps"
        }
    }

    var message: String {
        switch self {
        case .map: "Each cafe you rate gets a pin. Tap it to see your drinks and ratings."
        case .feed: "Start in Your Mix or switch to Friends to see what friends have shared."
        case .saved: "Revisit Favorites, plan a stop in Want to Try or put a few cafes on a list."
        case .journal: "Find your sips, private notes and recipes here."
        case .shareImport: "Tap Share, choose Mugshot and check the cafe before saving it to Want to Try."
        }
    }

    var scene: MugsySceneFamily {
        switch self {
        case .map: .cheerfulCafeScout
        case .feed: .welcomingFriendsPhone
        case .saved: .delightedWishlistHolder
        case .journal: .joyfulJournalKeeper
        case .shareImport: .playfulWavingMugsy
        }
    }

    var action: MugsyActionState {
        switch self {
        case .map: .entering
        case .feed: .focusing
        case .saved: .saving
        case .journal: .composing(progress: 0.72)
        case .shareImport: .focusing
        }
    }

}

struct MugshotProductTourOverlay: View {
    let step: MugshotProductTourStep
    let destination: MugshotTab
    let isWorking: Bool
    let errorMessage: String?
    let onNext: () -> Void
    let onBack: () -> Void
    let onSkip: () -> Void
    let onStartFirstSip: () -> Void
    let onLater: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var reduceMotionOverride

    private var effectiveReduceMotion: Bool { reduceMotionOverride ?? reduceMotion }

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { proxy in
            // The example map shields the user's location. Keep the reference
            // in the background so its portrait aspect never sizes the controls.
            Color.clear
                .background {
                    if step == .map || step == .shareImport {
                        Color.creamWhite.ignoresSafeArea()
                        Image(step == .map ? "OnboardingMapTour" : "GoogleMapsShareOnboarding")
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                            .accessibilityHidden(true)
                    }
                }
                .background(Color.espressoBrown.opacity(0.06).ignoresSafeArea())
                .contentShape(Rectangle())
                .onTapGesture {}
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ViewThatFits(in: .vertical) {
                    conversation.fixedSize(horizontal: false, vertical: true)
                    ScrollView { conversation }
                }
                .frame(maxWidth: 520)
                .background(Color.creamWhite)
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard))
                .overlay {
                    RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard)
                        .stroke(Color.mugshotLine)
                }
                .id(step)
                .transition(effectiveReduceMotion ? .identity : .opacity)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .padding(.bottom, step == .shareImport || textSize.isAccessibilitySize ? 0 : 66)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .animation(effectiveReduceMotion ? nil : MugshotMotion.reveal, value: step)
    }

    private var conversation: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Tour \(step.rawValue + 1) of \(MugshotProductTourStep.allCases.count)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.roastBrown)
                Spacer(minLength: 0)
                Button(action: onSkip) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Skip tour")
                .accessibilityIdentifier("mugshot.productTour.skip")
            }
            HStack(alignment: .top, spacing: 12) {
                if !textSize.isAccessibilitySize {
                    MugsyAnimatedView(
                        configuration: step.scene.configuration,
                        action: step.action,
                        tapBehavior: .playfulCycle
                    )
                    .frame(width: 74, height: 74)
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(step.label)
                        .mugshotDisplay(size: 24)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("mugshot.productTour.step.\(String(describing: destination))")
                    Text(step.message)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                    if step == .map {
                        Label("Location hidden on this example map", systemImage: "lock")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                    }
                }
            }
            if let errorMessage {
                Label(errorMessage, systemImage: "wifi.exclamationmark")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            }

            if step == .shareImport {
                Button(action: onStartFirstSip) {
                    HStack {
                        if isWorking { ProgressView() }
                        Text("Log my first sip")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("mugshot.productTour.startFirstSip")
                Button(action: onLater) {
                    Text("I’ll do this later")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("mugshot.productTour.later")
            } else {
                HStack(spacing: 12) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.bold))
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Previous tour step")
                    .accessibilityIdentifier("mugshot.productTour.back")

                    Button(action: onNext) {
                        Text("Next").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("mugshot.productTour.next")
                }
            }
        }
        .disabled(isWorking)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Color.espressoBrown)
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 16)
    }
}

enum MugshotFirstSipGuideStore {
    private static let keyPrefix = "MugshotActivation.firstSipGuide.v1."

    static func isActive(accountID: UUID?) -> Bool {
        guard let accountID else { return false }
        return UserDefaults.standard.bool(forKey: keyPrefix + accountID.uuidString.lowercased())
    }

    static func setActive(_ active: Bool, accountID: UUID?) {
        guard let accountID else { return }
        UserDefaults.standard.set(active, forKey: keyPrefix + accountID.uuidString.lowercased())
    }
}

extension EnvironmentValues {
    @Entry var firstSipGuide: MugshotFirstSipGuideBanner?
}

struct MugshotFirstSipGuideBanner: View {
    let step: SipV3ComposerStep
    let onDismiss: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if !textSize.isAccessibilitySize {
                    MugsyAnimatedView(
                        configuration: scene.configuration,
                        action: action,
                        tapBehavior: .playfulCycle
                    )
                    .frame(width: 50, height: 50)
                    .accessibilityHidden(true)
                }

                Text(title)
                    .font(.headline)
                    .foregroundStyle(Color.espressoBrown)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop first sip tips")
            }
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .background(Color.sandBeige)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mugshot.firstSipGuide.\(step.rawValue)")
    }

    private var action: MugsyActionState {
        switch step {
        case .setup: .capturing
        case .sip: .focusing
        case .context: .pulling(progress: 0.64)
        case .publish: .focusing
        }
    }

    private var title: String {
        switch step {
        case .setup: "Start with the scene"
        case .sip: "Your reaction is the score"
        case .context: "The place gets its own memory"
        case .publish: "You decide who sees it"
        }
    }

    private var message: String {
        switch step {
        case .setup: "Choose Cafe, Home or Elsewhere. You can log a drink without a photo."
        case .sip: "Name the drink and rate how it felt to you—there’s no expert answer to match."
        case .context: "Rate the setting separately so a great drink and a great room stay distinct."
        case .publish: "Check the audience before you save. Choose Private to keep this sip to yourself."
        }
    }

    private var scene: MugsySceneFamily {
        switch step {
        case .setup: .proudCameraCompanion
        case .sip: .cozyCoffeeRitual
        case .context: .cheerfulCafeScout
        case .publish: .joyfulJournalKeeper
        }
    }
}

// MARK: - First-launch education

enum MugshotFirstLaunchPolicy {
    static let completedKey = "MugshotActivation.firstLaunchEducation.v1.completed"
    static let landingTabKey = "MugshotActivation.firstLaunchEducation.v1.landingTab"
}

enum MugshotFirstLaunchStep: Int, CaseIterable, Identifiable {
    case welcome
    case map
    case feed
    case friends
    case saved
    case journal
    case googleMaps
    case add

    var id: Int { rawValue }
    var number: Int { rawValue + 1 }

    var artworkName: String {
        switch self {
        case .welcome: "OnboardingMarketing01Capture"
        case .map: "OnboardingMarketing02Map"
        case .feed: "OnboardingMarketing03Feed"
        case .friends: "OnboardingMarketing04Friends"
        case .saved: "OnboardingMarketing05Saved"
        case .journal: "OnboardingMarketing06Journal"
        case .googleMaps: "OnboardingMarketing08GoogleMaps"
        case .add: "OnboardingMarketing09Account"
        }
    }

    var title: String {
        switch self {
        case .welcome: "Capture Every Sip"
        case .map: "Watch your world take shape."
        case .feed: "See what friends are sipping."
        case .friends: "Your people. Your pace. Your privacy."
        case .saved: "Never forget the cafe you meant to try."
        case .journal: "A memory, not just a rating."
        case .googleMaps: "From Google Maps to Want to Try."
        case .add: "Ready for your first sip?"
        }
    }

    static let privateExplanation = "Private is owner-only."
    static let friendsExplanation = "Friends posts reach confirmed mutual friends in Feed. They can also appear on your public profile and tagged friends’ public profiles."
    static let everyoneExplanation = "Everyone is public."

    var message: String {
        switch self {
        case .welcome:
            "Coffee, matcha, tea, and everything between. Mugsy keeps the little moments that would otherwise disappear."
        case .map:
            "Log a cafe sip to put a pin on your map. Tap the pin next time to see what you ordered."
        case .feed:
            "In Feed, choose Friends to catch up with people you know. Open a sip to see the drink and the cafe."
        case .friends:
            [Self.privateExplanation, Self.friendsExplanation, Self.everyoneExplanation].joined(separator: " ")
        case .saved:
            "Favorites, Want to Try, and Lists keep the next plan one tap away."
        case .journal:
            "Keep the photo, the feeling, the recipe, and the details you would otherwise forget."
        case .googleMaps:
            "Open a cafe in Google Maps, tap Share and choose Mugshot. Check the place before you save it."
        case .add:
            "Create an account or sign in to keep a sip in your journal. You choose who can see it before you save."
        }
    }

    var isAuthenticationStep: Bool { self == .add }
}

struct MugshotFirstLaunchOnboardingView: View {
    let onCreateAccount: (MugshotTab) -> Void
    let onSignIn: (MugshotTab) -> Void

    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    private var reduceMotion: Bool { motionOverride ?? systemReduceMotion }
    @State private var step: MugshotFirstLaunchStep = .welcome

    var body: some View {
        MugshotFirstLaunchArtworkView(
            step: step,
            onContinue: advance,
            onSkipToAccountSetup: skipToAccountSetup,
            onCreateAccount: { onCreateAccount(landingTab) },
            onSignIn: { onSignIn(landingTab) }
        )
        .id(step)
        .transition(reduceMotion ? .identity : .opacity)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .interactiveDismissDisabled(true)
    }

    private var landingTab: MugshotTab {
        .feed
    }

    private func advance() {
        guard let next = MugshotFirstLaunchStep(rawValue: step.rawValue + 1) else { return }
        withAnimation(reduceMotion ? nil : MugshotMotion.reveal) { step = next }
        MugshotHaptic.selection.play()
    }

    private func skipToAccountSetup() {
        withAnimation(reduceMotion ? nil : MugshotMotion.reveal) { step = .add }
        MugshotHaptic.selection.play()
    }
}

extension CapturePreferenceGoal {
    var title: String {
        switch self {
        case .nearby: "Find nearby cafes"
        case .taste: "Understand my taste"
        case .journal: "Remember every sip"
        case .friends: "Follow friends’ finds"
        }
    }

    var systemImage: String {
        switch self {
        case .nearby: "mappin"
        case .taste: "leaf.fill"
        case .journal: "cup.and.saucer.fill"
        case .friends: "person.2.fill"
        }
    }
}

#if DEBUG
struct MugshotSignedInOnboardingPreviewHost: View {
    @State private var phase: PreviewPhase = .introduction
    @State private var introStep: MugshotOnboardingStep = .welcome
    @State private var goal: CapturePreferenceGoal = .nearby
    @State private var tourStep: MugshotProductTourStep = .map

    private enum PreviewPhase { case introduction, tour, finished }

    var body: some View {
        ZStack {
            Color.creamWhite.ignoresSafeArea()
            if phase == .tour {
                Image("V3TastePassportBackdrop")
                    .resizable()
                    .scaledToFill()
                    .ignoresSafeArea()
                MugshotProductTourOverlay(
                    step: tourStep,
                    destination: tourStep.tab,
                    isWorking: false,
                    errorMessage: nil,
                    onNext: advanceTour,
                    onBack: goBackInTour,
                    onSkip: { phase = .finished },
                    onStartFirstSip: { phase = .finished },
                    onLater: { phase = .finished }
                )
            } else if phase == .finished {
                VStack(spacing: 14) {
                    MugsyCelebrationLoopView(
                        configuration: MugsySceneFamily.excitedFirstSipCelebration.configuration
                    )
                    .frame(width: 150, height: 150)
                    Text("Onboarding complete")
                        .mugshotDisplay(size: 28)
                        .foregroundColor(.espressoBrown)
                }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { phase == .introduction },
            set: { if !$0, phase == .introduction { phase = .tour } }
        )) {
            MugshotSignedInOnboardingView(
                initialGoal: goal,
                initialStep: introStep,
                onBeginTour: { selectedGoal in
                    goal = selectedGoal
                    phase = .tour
                },
                onSkip: { phase = .finished }
            )
        }
    }

    private func advanceTour() {
        guard let next = MugshotProductTourStep(rawValue: tourStep.rawValue + 1) else { return }
        tourStep = next
    }

    private func goBackInTour() {
        guard let previous = MugshotProductTourStep(rawValue: tourStep.rawValue - 1) else {
            introStep = .personalize
            phase = .introduction
            return
        }
        tourStep = previous
    }
}
#endif
