import SwiftUI
import UIKit

// MARK: - Production flow

/// Build the selected screen in its own SwiftUI body. A Binding<SipDraft>
/// carries a large value. Copying it through each nested branch of the
/// phase switch exhausted the iPhone main stack when opening Home.
private struct HomePhaseScreen<Screen: View>: View {
    @ViewBuilder let render: () -> Screen

    var body: Screen { render() }
}

/// The production presentation for Log a Sip V3.
///
/// Persistence, media acquisition, cafe search, friend lookup, and publication
/// remain owned by the existing composer host. This view only renders and edits
/// the supplied durable state.
struct LogASipV3ProductionView: View {
    @Binding var draft: SipDraft
    @Binding var photoImages: [UIImage]
    @Binding var step: SipV3ComposerStep

    let isSaving: Bool
    let checkingAudience: Bool
    let publicationConfirmed: Bool
    let resumeDraftCount: Int
    let isRecoveryLocked: Bool
    let statusMessage: String?
    let isOpeningPublishedMugshot: Bool
    let completionStatusMessage: String?
    let completion: LogASipV3PassportSummary?
    let receiptVisibility: VisitVisibility?
    let cafeVisit: CafeVisitAudienceDisclosure?
    let wantToTryAchievementCafeName: String?
    let showsFirstSipGuidance: Bool
    let canUseLastSipSetup: Bool
    let canUseLastContextSetup: Bool
    let onCancel: () -> Void
    let onResumeDraft: () -> Void
    let onAddPhoto: () -> Void
    let onRemovePhoto: (Int) -> Void
    let onOrganizePhotos: () -> Void
    let onChooseCafe: () -> Void
    let onTagPeople: () -> Void
    let onRepairProtectedSave: (() -> Void)?
    let onDiscardProtectedSave: (() -> Void)?
    let onUseLastSipSetup: () -> Void
    let onUseLastContextSetup: () -> Void
    let onDismissFirstSipGuidance: () -> Void
    let onPublish: () -> Void
    let onViewPublishedMugshot: () -> Void
    let onViewPassport: () -> Void
    let onUndoWantToTryRemoval: () -> Void
    let onPrivateHomeSaved: () -> Void
    let onFinish: () -> Void
    let onStartAnother: (() -> Void)?
    let startAnotherTitle: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var presentedSheet: LogASipV3Sheet?
    @State private var showCollageShare = false
    @State private var sipCoachIndex = 0
    @State private var flavorAdded: UUID?
    @State private var contextCoachIndex = 0
    @State private var trackedHomeCompletionVisitID: UUID?
    @State private var homeSaveError: String?
    @State private var advancedBrew = false
    @State private var isSavingHomeAttempt = false
    @ObservedObject private var homeStore = HomeRecipeWorkspaceStore.shared
    @AppStorage(RoadmapFeatureFlags.homeRecipes) private var homeRecipesEnabled = RoadmapFeatureFlags.homeRecipesEnabledByDefault
    @AppStorage(RoadmapFeatureFlags.homeSipV3Route) private var homeSipV3RouteEnabled = RoadmapFeatureFlags.homeSipV3RouteEnabledByDefault

    init(
        draft: Binding<SipDraft>,
        photoImages: Binding<[UIImage]>,
        step: Binding<SipV3ComposerStep>,
        isSaving: Bool,
        checkingAudience: Bool = false,
        publicationConfirmed: Bool = false,
        resumeDraftCount: Int = 0,
        isRecoveryLocked: Bool = false,
        statusMessage: String? = nil,
        isOpeningPublishedMugshot: Bool = false,
        completionStatusMessage: String? = nil,
        completion: LogASipV3PassportSummary? = nil,
        receiptVisibility: VisitVisibility? = nil,
        cafeVisit: CafeVisitAudienceDisclosure? = nil,
        wantToTryAchievementCafeName: String? = nil,
        showsFirstSipGuidance: Bool = false,
        canUseLastSipSetup: Bool = false,
        canUseLastContextSetup: Bool = false,
        onCancel: @escaping () -> Void,
        onResumeDraft: @escaping () -> Void = {},
        onAddPhoto: @escaping () -> Void,
        onRemovePhoto: @escaping (Int) -> Void,
        onOrganizePhotos: @escaping () -> Void,
        onChooseCafe: @escaping () -> Void,
        onTagPeople: @escaping () -> Void,
        onRepairProtectedSave: (() -> Void)? = nil,
        onDiscardProtectedSave: (() -> Void)? = nil,
        onUseLastSipSetup: @escaping () -> Void = {},
        onUseLastContextSetup: @escaping () -> Void = {},
        onDismissFirstSipGuidance: @escaping () -> Void = {},
        onPublish: @escaping () -> Void,
        onViewPublishedMugshot: @escaping () -> Void = {},
        onViewPassport: @escaping () -> Void = {},
        onUndoWantToTryRemoval: @escaping () -> Void = {},
        onPrivateHomeSaved: @escaping () -> Void = {},
        onFinish: @escaping () -> Void = {},
        onStartAnother: (() -> Void)? = nil,
        startAnotherTitle: String = "Pour another one"
    ) {
        _draft = draft
        _photoImages = photoImages
        _step = step
        self.isSaving = isSaving
        self.checkingAudience = checkingAudience
        self.publicationConfirmed = publicationConfirmed
        self.resumeDraftCount = resumeDraftCount
        self.isRecoveryLocked = isRecoveryLocked
        self.statusMessage = statusMessage
        self.isOpeningPublishedMugshot = isOpeningPublishedMugshot
        self.completionStatusMessage = completionStatusMessage
        self.completion = completion
        self.receiptVisibility = receiptVisibility
        self.cafeVisit = cafeVisit
        self.wantToTryAchievementCafeName = wantToTryAchievementCafeName
        self.showsFirstSipGuidance = showsFirstSipGuidance
        self.canUseLastSipSetup = canUseLastSipSetup
        self.canUseLastContextSetup = canUseLastContextSetup
        self.onCancel = onCancel
        self.onResumeDraft = onResumeDraft
        self.onAddPhoto = onAddPhoto
        self.onRemovePhoto = onRemovePhoto
        self.onOrganizePhotos = onOrganizePhotos
        self.onChooseCafe = onChooseCafe
        self.onTagPeople = onTagPeople
        self.onRepairProtectedSave = onRepairProtectedSave
        self.onDiscardProtectedSave = onDiscardProtectedSave
        self.onUseLastSipSetup = onUseLastSipSetup
        self.onUseLastContextSetup = onUseLastContextSetup
        self.onDismissFirstSipGuidance = onDismissFirstSipGuidance
        self.onPublish = onPublish
        self.onViewPublishedMugshot = onViewPublishedMugshot
        self.onViewPassport = onViewPassport
        self.onUndoWantToTryRemoval = onUndoWantToTryRemoval
        self.onPrivateHomeSaved = onPrivateHomeSaved
        self.onFinish = onFinish
        self.onStartAnother = onStartAnother
        self.startAnotherTitle = startAnotherTitle
    }

    @ViewBuilder
    var body: some View {
        if usesLegacyHomeRoute, completion == nil {
            HomeRecipeExperienceView(
                ownerID: draft.ownerUserID,
                initialAttempt: HomeAttemptRecord(id: draft.id, name: draft.drinkName),
                initialRecipeID: draft.launchContext.sourceRecipeIdentityID,
                onExit: onCancel
            ) { publication in
                draft = publication
                photoImages = SipDraftStore.shared.load(
                    id: publication.id,
                    in: .forUserID(publication.ownerUserID)
                )?.images ?? []
                step = .publish
            }
            .id(draft.ownerUserID)
        } else {
            composerBody
        }
    }

    private var composerBody: some View {
        NavigationStack {
            ZStack {
                Color.creamWhite.ignoresSafeArea()

                if let completion {
                    MugshotShareHubView(
                        summary: completion,
                        isOpeningMugshot: isOpeningPublishedMugshot,
                        statusMessage: completionStatusMessage,
                        onViewMugshot: onViewPublishedMugshot,
                        onViewPassport: onViewPassport,
                        onFinish: onFinish,
                        onStartAnother: onStartAnother,
                        startAnotherTitle: startAnotherTitle,
                        receiptVisibility: receiptVisibility,
                        usesCafeVisitAudience: completion.isRemote && cafeVisit != nil,
                        savedContext: draft.context,
                        savedNotesAudience: (draft.privateNotes.remoteTrimmedNonEmpty != nil ||
                            draft.contextNotes.remoteTrimmedNonEmpty != nil) ? draft.rawNoteVisibility : nil,
                        savedSipCriteria: draft.ratingCriteria,
                        savedContextCriteria: draft.contextRatingCriteria,
                        onShareCollage: { showCollageShare = true }
                    )
                    .sipCollageShare(
                        isPresented: $showCollageShare, summary: completion,
                        receiptVisibility: receiptVisibility, context: draft.context
                    )
                    .transition(.opacity)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if let cafeName = wantToTryAchievementCafeName {
                            WantToTryAchievementBanner(
                                cafeName: cafeName,
                                reduceMotion: reduceMotion,
                                onUndo: onUndoWantToTryRemoval
                            )
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                } else {
                    currentSurface
                        .id(surfaceID)
                        .transition(stepTransition)
                        .environment(
                            \.firstSipGuide,
                            showsFirstSipGuidance
                                ? MugshotFirstSipGuideBanner(step: step, onDismiss: onDismissFirstSipGuidance)
                                : nil
                        )
                }
            }
            .foregroundStyle(Color.espressoBrown)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    flowToolbar
                    if completion == nil, draft.linkedOrderIntent != nil {
                        LinkedOrderContext(draft: $draft, locked: isRecoveryLocked || checkingAudience)
                    }
                }
            }
            .disabled(isSavingHomeAttempt)
            .mugshotKeyboardControls()
            .sheet(item: $presentedSheet) { sheet in
                sheetContent(sheet)
                    .presentationBackground(Color.creamWhite)
            }
            .onChange(of: draft.visibility) { _, visibility in
                if draft.isLibraryHome { draft.restrictHomeAudience() }
                if draft.rawNoteVisibility.breadth > visibility.breadth {
                    draft.rawNoteVisibility = visibility
                }
            }
            .onChange(of: photoImages.count) { _, count in
                guard count > 0 else { return }
                draft.photoFallback = nil
                draft.posterPhotoIndex = min(
                    max(draft.posterPhotoIndex, 0),
                    max(count - 1, 0)
                )
            }
            .task(id: draft.ownerUserID) {
                homeStore.activate(.forUserID(draft.ownerUserID))
            }
        }
        .onChange(of: completion?.visitID) { _, visitID in
            guard let visitID,
                  trackedHomeCompletionVisitID != visitID,
                  (draft.context == .home || draft.context == .recipe),
                  draft.drinkType == .coffee else { return }
            trackedHomeCompletionVisitID = visitID
            MugshotAnalytics.shared.capture(.homeWorkbench(action: .completed))
            if draft.context == .recipe {
                MugshotAnalytics.shared.capture(.homeWorkbench(action: .recipeSaved))
            }
        }
    }

    @ViewBuilder
    private var currentSurface: some View {
        if isHomeFlow {
            homeSurface
        } else {
            standardSurface
        }
    }

    @ViewBuilder
    private var standardSurface: some View {
        switch step {
        case .setup:
            LogASipV3SetupSurface(
                draft: $draft,
                photoImages: $photoImages,
                resumeDraftCount: resumeDraftCount,
                isRecoveryLocked: isRecoveryLocked,
                onResumeDraft: onResumeDraft,
                onAddPhoto: onAddPhoto,
                onRemovePhoto: onRemovePhoto,
                onOrganizePhotos: onOrganizePhotos,
                onChooseCafe: onChooseCafe,
                onContinue: { move(to: .sip) }
            )
        case .sip:
            LogASipV3SipSurface(
                draft: $draft,
                coverImage: selectedCoverImage,
                coachIndex: $sipCoachIndex,
                flavorAdded: flavorAdded,
                isRecoveryLocked: isRecoveryLocked,
                canUseLastSetup: canUseLastSipSetup,
                onEditSetup: { move(to: .setup) },
                onExploreFlavors: { presentedSheet = .flavors },
                onAddCriterion: { presentedSheet = .addCriterion(.sip) },
                onUseLastSetup: onUseLastSipSetup,
                onContinue: { move(to: .context) }
            )
        case .context:
            LogASipV3ContextSurface(
                draft: $draft,
                coachIndex: $contextCoachIndex,
                coverImage: selectedCoverImage,
                onEditSetup: { move(to: .setup) },
                isRecoveryLocked: isRecoveryLocked,
                canUseLastSetup: canUseLastContextSetup,
                onAddCriterion: { presentedSheet = .addCriterion(.context) },
                onUseLastSetup: onUseLastContextSetup,
                onContinue: { move(to: .publish) }
            )
        case .publish:
            LogASipV3PublishSurface(
                draft: $draft,
                photoImages: $photoImages,
                isSaving: isSaving,
                checkingAudience: checkingAudience,
                publicationConfirmed: publicationConfirmed,
                cafeVisit: cafeVisit,
                isRecoveryLocked: isRecoveryLocked,
                statusMessage: statusMessage,
                onAddPhoto: onAddPhoto,
                onRemovePhoto: onRemovePhoto,
                onOrganizePhotos: onOrganizePhotos,
                onChooseCafe: onChooseCafe,
                onTagPeople: onTagPeople,
                onRepairProtectedSave: onRepairProtectedSave,
                onDiscardProtectedSave: onDiscardProtectedSave,
                onPublish: onPublish
            )
        }
    }

    @ViewBuilder
    var homeSurface: some View {
        switch draft.homeWorkbenchPhase {
        case .workbench:
            HomePhaseScreen {
                if let cup = draft.recipeCup {
                    makingView(cup)
                } else if usesLibrary && !advancedBrew && !draft.brewDetails.hasStructuredData &&
                            draft.brewMethod.isEmpty && draft.launchContext.sourceRecipeIdentityID == nil {
                    RecipeHomeStart(draft: $draft, store: homeStore, resumeCount: resumeDraftCount,
                                    onResumeDraft: onResumeDraft, onResumeSession: resumeHomeSession,
                                    onAdvanced: { advancedBrew = true }, onCompose: openHomeDraft,
                                    onUse: startRecipe)
                        .disabled(isRecoveryLocked)
                } else {
                    HomeSipV3SetupView(
                        draft: $draft,
                        isRecoveryLocked: isRecoveryLocked,
                        onStartMaking: startHomePreparation,
                        onSkipGuidance: {
                            draft.homeSipPath = .guided
                            MugshotAnalytics.shared.capture(.homeWorkbench(action: .preparationSkipped))
                            moveHome(to: .capture)
                        },
                        onQuickLog: {
                            draft.homeSipPath = .quick
                            draft.homeAttemptActuals = HomeAttemptActuals()
                            MugshotAnalytics.shared.capture(.homeWorkbench(action: .quickChosen))
                            moveHome(to: .quickCapture)
                        },
                        onResumeSession: resumeHomeSession
                    )
                }
            }
        case .brew:
            HomePhaseScreen {
                if let cup = draft.recipeCup {
                    makingView(cup)
                } else {
                    LogASipV3HomeBrewSurface(
                        draft: $draft,
                        content: homeContentFromDraft(),
                        session: activeHomeSession,
                        isRecoveryLocked: isRecoveryLocked,
                        onSessionChange: persistHomeSession,
                        onSkipGuidance: {
                            MugshotAnalytics.shared.capture(.homeWorkbench(action: .preparationSkipped))
                        },
                        onSaveDraft: onCancel,
                        onContinue: completeHomePreparation
                    )
                }
            }
        case .actuals:
            HomePhaseScreen {
                LogASipV3HomeActualsSurface(
                    draft: $draft,
                    isRecoveryLocked: isRecoveryLocked,
                    onContinue: {
                        moveHome(to: .capture)
                    }
                )
            }
        case .quickCapture, .capture:
            HomePhaseScreen {
                if usesLibrary {
                    LogASipV3SetupSurface(
                        draft: $draft, photoImages: $photoImages, resumeDraftCount: resumeDraftCount,
                        isRecoveryLocked: isRecoveryLocked, onResumeDraft: onResumeDraft,
                        onAddPhoto: onAddPhoto, onRemovePhoto: onRemovePhoto,
                        onOrganizePhotos: onOrganizePhotos, onChooseCafe: onChooseCafe,
                        onContinue: { moveHome(to: .sip) }
                    )
                } else {
                    LogASipV3HomeCaptureSurface(
                        draft: $draft,
                        photoImages: $photoImages,
                        isRecoveryLocked: isRecoveryLocked,
                        onAddPhoto: onAddPhoto,
                        onRemovePhoto: onRemovePhoto,
                        onOrganizePhotos: onOrganizePhotos,
                        onContinue: { moveHome(to: .sip) }
                    )
                }
            }
        case .sip:
            HomePhaseScreen {
                LogASipV3SipSurface(
                    draft: $draft,
                    coverImage: selectedCoverImage,
                    coachIndex: $sipCoachIndex,
                    flavorAdded: flavorAdded,
                    isRecoveryLocked: isRecoveryLocked,
                    canUseLastSetup: canUseLastSipSetup,
                    isHomeFlow: true,
                    onEditSetup: { moveHome(to: .capture) },
                    onExploreFlavors: { presentedSheet = .flavors },
                    onAddCriterion: { presentedSheet = .addCriterion(.sip) },
                    onUseLastSetup: onUseLastSipSetup,
                    onContinue: {
                        if usesLibrary { moveHome(to: .publish) }
                        else { saveHomeAttempt() }
                    }
                )
            }
        case .recipe, .saved:
            HomePhaseScreen {
                if draft.isLibraryHome, let id = draft.launchContext.homeAttemptID,
                   homeStore.scope == .forUserID(draft.ownerUserID) {
                    RecipeMemoryView(store: homeStore, owner: homeStore.scope, id: id,
                                     justSaved: true, saveError: homeSaveError, onClose: onPrivateHomeSaved) { next in
                        guard draft.ownerUserID == next.ownerUserID, homeStore.scope == .forUserID(next.ownerUserID) else { return }
                        if next.id != draft.id { SipDraftStore.shared.remove(draft, in: homeStore.scope) }
                        homeSaveError = nil
                        openHomeDraft(next)
                    }.id(id)
                } else {
                    LogASipV3HomeSavedSurface(
                        draft: $draft, coverImage: selectedCoverImage, store: homeStore, saveError: homeSaveError,
                        onShare: beginHomeShare, onDone: onPrivateHomeSaved, onMakeAgain: startHomeRepeat
                    )
                }
            }
        case .publish:
            HomePhaseScreen {
                LogASipV3PublishSurface(
                    draft: $draft,
                    photoImages: $photoImages,
                    isSaving: isSaving || isSavingHomeAttempt,
                    checkingAudience: checkingAudience,
                    publicationConfirmed: publicationConfirmed,
                    cafeVisit: nil,
                    isRecoveryLocked: isRecoveryLocked,
                    statusMessage: homeSaveError ?? statusMessage,
                    onAddPhoto: onAddPhoto,
                    onRemovePhoto: onRemovePhoto,
                    onOrganizePhotos: onOrganizePhotos,
                    onChooseCafe: onChooseCafe,
                    onTagPeople: onTagPeople,
                    onRepairProtectedSave: onRepairProtectedSave,
                    onDiscardProtectedSave: onDiscardProtectedSave,
                    onPublish: confirmHomeReview
                )
            }
        }
    }

    private var usesLibrary: Bool { RoadmapFeatureFlags.libraryEnabled || draft.recipeCup != nil }

    private func makingView(_ cup: HomeRecipeContent) -> some View {
        RecipeMakingView(draft: $draft, store: homeStore, cup: cup,
                         onStart: { moveHome(to: .brew) }, onCapture: { moveHome(to: .capture) })
            .disabled(isRecoveryLocked)
    }

    private func startRecipe(_ use: RecipeUse) {
        guard !isRecoveryLocked else { return }
        advancedBrew = false
        draft = draft.selectingForCurrentSip(use)
        step = .setup
        homeSaveError = nil
    }

    private func openHomeDraft(_ next: SipDraft) {
        guard next.ownerUserID == draft.ownerUserID else { return }
        photoImages = SipDraftStore.shared.load(id: next.id, in: .forUserID(next.ownerUserID))?.images ?? []
        draft = next
        step = next.v3Step ?? (next.homeWorkbenchPhase == .publish ? .publish : .setup)
    }

    private var pausesGuide: Bool {
        completion == nil && draft.isLibraryHome && draft.homeWorkbenchPhase == .brew
    }

    private var flowToolbar: some View {
        HStack(spacing: 4) {
            Button {
                if completion != nil { onFinish() }
                else if draft.launchContext.homeAttemptID != nil,
                        draft.homeWorkbenchPhase == .saved || draft.homeWorkbenchPhase == .recipe {
                    onPrivateHomeSaved()
                } else { onCancel() }
            } label: { toolbarIcon(pausesGuide ? "pause.fill" : "xmark") }
            .accessibilityLabel(pausesGuide ? "Pause and save" : (completion == nil ? "Close Log a Sip" : "Close saved Mugshot"))

            if completion == nil,
               draft.launchContext.homeAttemptID == nil ? canMoveBack : draft.homeWorkbenchPhase == .publish {
                Button(action: moveBack) { toolbarIcon("chevron.left") }
                    .accessibilityLabel(draft.launchContext.homeAttemptID == nil ? "Previous step" : "Back to saved sip")
            }
            Spacer()
            if completion == nil {
                if !isHomeFlow {
                    Button { presentedSheet = .steps } label: {
                        SipFlowProgress(number: stepNumber, count: 4)
                    }
                    .accessibilityLabel("Step \(stepNumber) of 4")
                    .accessibilityHint("View steps and go back to edit")
                    .accessibilityIdentifier("logASipV3.progress")
                    .disabled(isRecoveryLocked || publicationConfirmed)
                } else if !homeProgressLabel.isEmpty {
                    homeProgress
                        .accessibilityLabel(homeProgressAccessibilityLabel)
                        .accessibilityIdentifier("logASipV3.home.progress")
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
        .padding(.horizontal, 14)
        .frame(maxWidth: 680, minHeight: 48)
        .frame(maxWidth: .infinity)
        .background(Color.creamWhite)
    }

    @ViewBuilder
    private var homeProgress: some View {
        let components = homeProgressLabel.components(separatedBy: " of ")
        if components.count == 2, let number = Int(components[0]), let count = Int(components[1]) {
            SipFlowProgress(number: number, count: count)
        } else {
            Text(homeProgressLabel)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
        }
    }

    private func toolbarIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Color.espressoBrown)
            .frame(width: 40, height: 40)
            .background(Color.foamWhite, in: Circle())
            .overlay(Circle().strokeBorder(Color.roastBrown.opacity(0.10), lineWidth: 0.75))
            .shadow(color: Color.espressoBrown.opacity(0.08), radius: 4, y: 2)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private var isHomeFlow: Bool {
        draft.context == .home || draft.context == .recipe
    }

    private var usesLegacyHomeRoute: Bool {
        homeRecipesEnabled && !homeSipV3RouteEnabled && isHomeFlow
            && draft.homeWorkbenchPhase == .workbench
            && !draft.brewDetails.hasStructuredData && photoImages.isEmpty
            && draft.overallScore == 0 && draft.privateNotes.isEmpty
            && draft.socialCaption.isEmpty && draft.contextNotes.isEmpty
            && draft.localPhotoNames.isEmpty && draft.drinkName.isEmpty
            && draft.homeMakeAgain == nil && draft.homeComparisonSource == nil
            && draft.homeCoffeeBagID == nil && draft.sensorySnapshot == nil
            && draft.sipReorderIntention == nil && draft.contextScore == nil
            && draft.orderNotes.isEmpty && draft.tags.isEmpty
            && !draft.ratingCriteria.contains(where: { $0.score > 0 })
            && !draft.contextRatingCriteria.contains(where: { $0.score > 0 })
    }

    private var surfaceID: String {
        isHomeFlow ? "home-\(draft.homeWorkbenchPhase.rawValue)" : step.rawValue
    }

    private var canMoveBack: Bool {
        guard isHomeFlow else { return step != .setup }
        if draft.homeWorkbenchPhase == .workbench { return advancedBrew || draft.recipeCup != nil }
        return ![.recipe, .saved].contains(draft.homeWorkbenchPhase)
    }

    private var homeProgressLabel: String {
        if usesLibrary {
            switch draft.homeWorkbenchPhase {
            case .workbench: return draft.recipeCup == nil ? "" : "This cup"
            case .brew, .actuals: return "Make"
            case .quickCapture, .capture: return "1 of 3"
            case .sip: return "2 of 3"
            case .publish: return "3 of 3"
            case .recipe, .saved: return "Saved"
            }
        }
        switch draft.homeWorkbenchPhase {
        case .brew, .actuals: return "Make"
        case .quickCapture: return "1 of 2"
        case .sip where draft.homeSipPath == .quick: return "2 of 2"
        case .workbench: return "1 of 4"
        case .capture: return "2 of 4"
        case .sip: return "3 of 4"
        case .recipe, .saved: return "4 of 4"
        case .publish: return "Share"
        }
    }

    private var homeProgressAccessibilityLabel: String {
        switch homeProgressLabel {
        case "Make": return "Making"
        case "This cup", "Saved": return homeProgressLabel
        case "Share": return "Optional sharing"
        default: return "Step \(homeProgressLabel)"
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: LogASipV3Sheet) -> some View {
        switch sheet {
        case .steps:
            SipFlowStepPicker(step: step, elsewhere: draft.context == .elsewhere) { destination in
                presentedSheet = nil
                if destination != step, !isRecoveryLocked, !isSaving, !publicationConfirmed {
                    move(to: destination)
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        case .flavors:
            SipFlavorPicker(note: $draft.privateNotes) {
                flavorAdded = UUID()
                presentedSheet = nil
            }
                .disabled(isRecoveryLocked || isSaving || publicationConfirmed)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .addCriterion(let target):
            LogASipV3AddCriterionSheet(
                target: target,
                existingNames: (target == .sip ? draft.ratingCriteria : draft.contextRatingCriteria).map(\.name)
            ) { name in
                addCustomCriterion(name, to: target)
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }

    private var stepTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private var stepNumber: Int {
        switch step {
        case .setup: return 1
        case .sip: return 2
        case .context: return 3
        case .publish: return 4
        }
    }

    private var selectedCoverImage: UIImage? {
        guard !photoImages.isEmpty else { return nil }
        let index = min(max(draft.posterPhotoIndex, 0), photoImages.count - 1)
        return photoImages[index]
    }

    private func move(to destination: SipV3ComposerStep) {
        withAnimation(reduceMotion ? nil : DesignSystem.Motion.slow) {
            step = destination
        }
        MugshotHaptic.softImpact.play()
    }

    private func moveBack() {
        if isHomeFlow {
            moveBackHome()
            return
        }
        switch step {
        case .setup: break
        case .sip: move(to: .setup)
        case .context: move(to: .sip)
        case .publish: move(to: .context)
        }
    }

    private func moveHome(to destination: HomeWorkbenchPhase) {
        let outerStep: SipV3ComposerStep
        switch destination {
        case .workbench, .quickCapture, .brew, .actuals, .capture: outerStep = .setup
        case .sip: outerStep = .sip
        case .recipe, .saved: outerStep = .context
        case .publish: outerStep = .publish
        }
        withAnimation(reduceMotion ? nil : DesignSystem.Motion.slow) {
            draft.homeWorkbenchPhase = destination
            step = outerStep
        }
        MugshotHaptic.softImpact.play()
    }

    private func moveBackHome() {
        switch draft.homeWorkbenchPhase {
        case .workbench:
            guard usesLibrary else { return }
            advancedBrew = false
            draft = draft.selectingForCurrentSip(nil)
            moveHome(to: .workbench)
        case .quickCapture:
            if draft.recipeCup != nil {
                let name = draft.drinkName
                draft = draft.selectingForCurrentSip(nil)
                draft.drinkName = name
            }
            moveHome(to: .workbench)
        case .brew:
            if let step = draft.recipeGuideStep, step > 0, draft.isLibraryHome {
                draft.recipeGuideStarted = nil
                draft.recipeGuideDuration = nil
                draft.recipeGuideStep = step - 1
            } else { moveHome(to: .workbench) }
        case .actuals: moveHome(to: .brew)
        case .capture:
            let guided = draft.launchContext.homePreparationSessionID != nil || draft.recipeGuideStep != nil
            moveHome(to: guided ? .brew : .workbench)
        case .sip: moveHome(to: draft.homeSipPath == .quick ? .quickCapture : .capture)
        case .recipe, .saved: moveHome(to: .sip)
        case .publish: moveHome(to: draft.launchContext.homeAttemptID == nil ? .sip : .saved)
        }
    }

    private func rememberCurrentHomeSetup() {
        guard draft.currentHomeBrewSnapshot.brewDetails.hasStructuredData else { return }
        _ = try? HomeLibraryStore.shared.remember(
            draft.currentHomeBrewSnapshot,
            in: .forUserID(draft.ownerUserID)
        )
    }

    private var selectedHomeRecipeVersion: (recipe: HomeRecipeRecord, version: HomeRecipeVersion)? {
        guard let recipeID = draft.launchContext.sourceRecipeIdentityID,
              let versionID = draft.launchContext.homeRecipeVersionID,
              let recipe = homeStore.workspace.recipes.first(where: { $0.id == recipeID }),
              let version = recipe.versions.first(where: { $0.id == versionID }) else { return nil }
        return (recipe, version)
    }

    private func homeContentFromDraft() -> HomeRecipeContent {
        if var cup = draft.recipeCup {
            if draft.homeSipPath == .quick, cup.name != draft.drinkName.recipeTrim,
               cup.ingredients.isEmpty, cup.steps.isEmpty, cup.targets == HomeRecipeTargets(),
               cup.equipment.isEmpty, cup.coffee == nil, cup.fields.isEmpty {
                return homeStore.workspace.setup(for: .namedCup(draft.drinkName))
            }
            cup.name = draft.drinkName.recipeTrim
            return cup
        }
        if let selectedHomeRecipeVersion {
            let baseline = selectedHomeRecipeVersion.version.content.asBrewDetails(
                recipeID: selectedHomeRecipeVersion.recipe.id,
                versionNumber: selectedHomeRecipeVersion.version.number
            )
            if baseline == draft.brewDetails { return selectedHomeRecipeVersion.version.content }
        }
        let method = HomeBrewMethod(storedValue: draft.brewMethod)
        var content = selectedHomeRecipeVersion?.version.content ?? HomeRecipeContent()
        if selectedHomeRecipeVersion == nil { content.template = .preparation }
        content.name = draft.drinkName.remoteTrimmedNonEmpty ?? method.title
        if selectedHomeRecipeVersion == nil {
            content.method = method
            content.customMethodName = method == .other ? draft.brewMethod : ""
        }
        content.targets.dose = draft.brewDetails.doseGrams
        content.targets.output = draft.brewDetails.yieldGrams
            ?? draft.brewDetails.homeMethodDetails?.waterGrams
        content.targets.calculation = .output
        content.targets.seconds = draft.brewDetails.brewTimeSeconds.map(Double.init)
        content.targets.temperature = draft.brewDetails.waterTemperatureCelsius
        content.targets.grind = draft.brewDetails.grindSetting ?? ""
        content.targets.preinfusion = draft.brewDetails.homeMethodDetails?.preinfusionSeconds.map(Double.init)
        content.targets.pressure = draft.brewDetails.homeMethodDetails?.pressureBars
        content.targets.steepSeconds = draft.brewDetails.homeMethodDetails?.steepSeconds.map(Double.init)
            ?? draft.brewDetails.homeMethodDetails?.coldBrewSteepHours.map { $0 * 3_600 }
        content.steps = (draft.brewDetails.steps ?? []).map {
            HomePreparationStep(instruction: $0.instruction, waitSeconds: $0.durationSeconds.map(Double.init))
        }
        content.coffee = draft.brewDetails.coffeeBag
        content.equipment = draft.brewDetails.equipmentSnapshots ?? []
        return content
    }

    private func confirmHomeReview() {
        guard usesLibrary, !isRecoveryLocked, !publicationConfirmed else { onPublish(); return }
        guard !isSavingHomeAttempt, !isSaving, !checkingAudience,
              homeStore.scope == .forUserID(draft.ownerUserID) else { return }
        if let id = draft.launchContext.homeAttemptID {
            if draft.visibility == .private {
                draft.restrictHomeAudience()
                moveHome(to: .saved)
            } else {
                do {
                    if let saved = homeStore.workspace.attempts.first(where: { $0.id == id }),
                       saved.publicationDraftID == nil {
                        try linkPublication(for: id)
                    }
                    onPublish()
                } catch { homeSaveError = "Sip saved. Couldn’t prepare the post. \(error.localizedDescription)" }
            }
        } else { saveHomeAttempt() }
    }

    private func linkPublication(for id: UUID) throws {
        guard homeStore.scope == .forUserID(draft.ownerUserID) else { throw RecipeImportError.changedAccount }
        if draft.approvedRecipe != nil, draft.permittedAttachments(in: homeStore.workspace).isEmpty {
            throw HomeRecipeWorkspaceError.invalid("Review your recipe audience again before posting.")
        }
        let publication = draft.reviewedHomePublication(for: id)
        let saved = try SipDraftStore.shared.save(publication, images: photoImages, in: homeStore.scope)
        try homeStore.setPublicationDraft(saved.id, for: id)
        draft = saved
    }

    private func saveHomeAttempt() {
        guard !isSavingHomeAttempt, !draft.drinkName.recipeTrim.isEmpty else { return }
        isSavingHomeAttempt = true
        homeSaveError = nil
        let currentDraft = draft
        let images = photoImages
        let originalScope = homeStore.scope
        let selected = selectedHomeRecipeVersion
        let content = homeContentFromDraft()
        let social = usesLibrary && currentDraft.homeWorkbenchPhase == .publish && currentDraft.visibility != .private
        Task { @MainActor in
            defer { isSavingHomeAttempt = false }
            var photoNames: [String] = []
            var committed = false
            do {
                guard homeStore.scope == originalScope, originalScope == .forUserID(currentDraft.ownerUserID),
                      draft.id == currentDraft.id else { throw RecipeImportError.changedAccount }
                if let existing = homeStore.workspace.attempts.first(where: { $0.id == currentDraft.id }) {
                    photoNames = existing.photoNames
                    committed = true
                } else {
                    if currentDraft.launchContext.homeRecipeVersionID != nil && selected == nil {
                        throw HomeRecipeWorkspaceError.unavailableReference
                    }
                    for image in images {
                        guard let data = image.jpegData(compressionQuality: 0.9) else {
                            throw HomeRecipeWorkspaceError.invalid("Couldn’t save a photo. Replace it or try again.")
                        }
                        photoNames.append(try await homeStore.savePhotoAsync(data, attemptID: currentDraft.id))
                        guard homeStore.scope == originalScope, draft.id == currentDraft.id else {
                            throw RecipeImportError.changedAccount
                        }
                    }
                    let reference = selected.map { HomeRecipeReference(recipeID: $0.recipe.id, versionID: $0.version.id) }
                    let attempt = currentDraft.homeAttempt(content: content, reference: reference,
                                                           baseline: selected?.version.content, photos: photoNames)
                    let keep = currentDraft.homeMakeAgain == .withATweak && currentDraft.keepRecipeChanges == true
                    try homeStore.saveAttempt(attempt, keepPortions: keep)
                    committed = true
                    rememberCurrentHomeSetup()
                    MugshotAnalytics.shared.capture(.homeWorkbench(
                        action: attempt.rating == nil ? .privateResultSavedUnrated : .privateResultSavedRated
                    ))
                }
                draft.launchContext.homeAttemptID = currentDraft.id
                if homeStore.workspace.library.pendingDefaults.contains(currentDraft.id) {
                    do { try homeStore.keepPortions(from: currentDraft.id) }
                    catch { homeSaveError = "Sip saved. Try the recipe change again in Recipes." }
                }
                if social {
                    try linkPublication(for: currentDraft.id)
                    onPublish()
                } else {
                    if usesLibrary {
                        draft.restrictHomeAudience()
                        // The private attempt, including its photos, is durable.
                        // Closing the receipt must not be required for cleanup.
                        SipDraftStore.shared.remove(currentDraft, in: originalScope)
                    }
                    moveHome(to: .saved)
                }
                Task { await homeStore.synchronize() }
            } catch {
                if !committed {
                    for name in photoNames {
                        try? FileManager.default.removeItem(at: homeStore.directory(originalScope).appendingPathComponent(name))
                    }
                }
                guard homeStore.scope == originalScope, draft.id == currentDraft.id else { return }
                homeSaveError = committed ? "Sip saved. Couldn’t prepare the post. \(error.localizedDescription)" : error.localizedDescription
            }
        }
    }

    private func beginHomeShare() {
        guard let attemptID = draft.launchContext.homeAttemptID,
              let attempt = homeStore.workspace.attempts.first(where: { $0.id == attemptID }) else { return }
        do {
            if let publicationDraftID = attempt.publicationDraftID,
               let existing = SipDraftStore.shared.load(id: publicationDraftID, in: homeStore.scope),
               existing.draft.launchContext.homeAttemptID == attemptID {
                SipDraftStore.shared.remove(draft, in: homeStore.scope)
                draft = existing.draft
                photoImages = existing.images
                MugshotAnalytics.shared.capture(.homeWorkbench(action: .shareOpened))
                moveHome(to: .publish)
                return
            }

            let publicationDraftID = attempt.publicationDraftID ?? UUID()
            var publicDetails = (attempt.preparation ?? attempt.targets)?.asBrewDetails(
                recipeID: attempt.recipe?.recipeID,
                versionNumber: attempt.recipe.flatMap { homeStore.workspace.version($0)?.number }
            ) ?? .empty
            if let value = attempt.actuals.dose { publicDetails.doseGrams = value }
            if let value = attempt.actuals.output {
                if attempt.preparation?.method.usesYield == true { publicDetails.yieldGrams = value }
                else {
                    var methodDetails = publicDetails.homeMethodDetails ?? .empty
                    methodDetails.waterGrams = value
                    publicDetails.homeMethodDetails = methodDetails
                }
            }
            if let value = attempt.actuals.seconds { publicDetails.brewTimeSeconds = Int(value.rounded()) }
            if let value = attempt.actuals.temperature { publicDetails.waterTemperatureCelsius = value }
            if !attempt.actuals.grind.isEmpty { publicDetails.grindSetting = attempt.actuals.grind }

            var launch = SipComposerLaunchContext(source: .centralAdd)
            launch.homeAttemptID = attemptID
            launch.sourceRecipeIdentityID = attempt.recipe?.recipeID
            launch.homeRecipeVersionID = attempt.recipe?.versionID
            launch.sourceRecipeVersion = attempt.recipe.flatMap { homeStore.workspace.version($0) }.map { "v\($0.number)" }
            launch.homeRecipeAttachmentMode = attempt.recipe == nil ? .doNotAttach : .nameOnly
            var publication = SipDraft(
                id: publicationDraftID,
                ownerUserID: draft.ownerUserID,
                launchContext: launch,
                context: .home,
                locationName: "Home",
                drinkType: draft.drinkType,
                customDrinkType: draft.customDrinkType,
                drinkName: attempt.name,
                overallScore: attempt.resolvedRating ?? 0,
                socialCaption: "",
                privateNotes: "",
                visibility: .friends,
                ratingCriteria: attempt.ratingCriteria,
                recipePublication: draft.recipePublication,
                brewMethod: attempt.preparation?.methodDisplayName ?? draft.brewMethod,
                equipment: attempt.preparation?.equipment.map(\.displayName).joined(separator: " · ") ?? draft.equipment,
                brewDetails: publicDetails,
                sensorySnapshot: attempt.sensorySnapshot,
                photoFallback: draft.photoFallback,
                homeMakeAgain: attempt.makeAgain,
                homeWorkbenchPhase: .publish
            )
            publication.homeSipPath = draft.homeSipPath
            let saved = try SipDraftStore.shared.save(publication, images: photoImages, in: homeStore.scope)
            try homeStore.setPublicationDraft(publicationDraftID, for: attemptID)
            SipDraftStore.shared.remove(draft, in: homeStore.scope)
            draft = saved
            MugshotAnalytics.shared.capture(.homeWorkbench(action: .shareOpened))
            moveHome(to: .publish)
        } catch {
            homeSaveError = error.localizedDescription
        }
    }

    private func resumeHomeSession(_ sessionID: UUID) {
        guard let session = homeStore.workspace.sessions.first(where: { $0.id == sessionID }) else { return }
        restoreHomeDraft(from: session.attempt, id: session.attempt.id)
        draft.launchContext.homePreparationSessionID = session.id
        MugshotAnalytics.shared.capture(.homeWorkbench(action: .preparationResumed))
        moveHome(to: session.currentPhase == .awaitingReflection ? .capture : .brew)
    }

    private func startHomeRepeat() {
        guard let attemptID = draft.launchContext.homeAttemptID,
              let attempt = homeStore.workspace.attempts.first(where: { $0.id == attemptID }) else { return }
        if usesLibrary {
            let use = RecipeUse.repeatSip(attempt, in: homeStore.workspace)
            SipDraftStore.shared.remove(draft, in: homeStore.scope)
            draft = use.draft(ownerID: draft.ownerUserID)
            photoImages = []
            step = .setup
            homeSaveError = nil
            return
        }
        restoreHomeDraft(from: attempt, id: UUID())
        draft.launchContext.homeAttemptID = nil
        draft.homeAttemptActuals = HomeAttemptActuals()
        draft.homeMakeAgain = nil
        draft.homeNextTimeNote = ""
        draft.privateNotes = ""
        draft.ratingCriteria = []
        draft.setManualOverallScore(0)
        draft.sensorySnapshot = nil
        draft.socialCaption = ""
        photoImages = []
        MugshotAnalytics.shared.capture(.homeWorkbench(action: .repeatStarted))
        moveHome(to: .workbench)
    }

    private var activeHomeSession: HomePreparationSession? {
        guard let id = draft.launchContext.homePreparationSessionID else { return nil }
        return homeStore.workspace.sessions.first { $0.id == id }
    }

    private func startHomePreparation() {
        let content = homeContentFromDraft()
        let selected = selectedHomeRecipeVersion
        var attempt = HomeAttemptRecord(id: draft.id, name: draft.drinkName.remoteTrimmedNonEmpty ?? content.name)
        attempt.recipe = selected.map { HomeRecipeReference(recipeID: $0.recipe.id, versionID: $0.version.id) }
        attempt.targets = selected?.version.content
        attempt.preparation = content
        var session = HomePreparationSession(attempt: attempt, phase: .preparing)
        if content.method == .coldBrew || content.method == .coldBrewTea {
            session.timerStartedAt = session.startedAt
        }
        do {
            try homeStore.saveAttemptDraft(attempt)
            try homeStore.saveSession(session)
            draft.launchContext.homePreparationSessionID = session.id
            draft.homeSipPath = .guided
            MugshotAnalytics.shared.capture(.homeWorkbench(action: .guidedChosen))
            MugshotAnalytics.shared.capture(.homeWorkbench(action: .preparationStarted))
            moveHome(to: .brew)
        } catch {
            homeSaveError = error.localizedDescription
        }
    }

    private func persistHomeSession(_ session: HomePreparationSession) {
        do {
            try homeStore.saveSession(session)
        } catch {
            homeSaveError = error.localizedDescription
        }
    }

    private func completeHomePreparation() {
        if let id = draft.launchContext.homePreparationSessionID {
            do {
                _ = try homeStore.finishPreparation(
                    sessionID: id,
                    measuredTimer: false,
                    content: homeContentFromDraft()
                )
            } catch {
                homeSaveError = error.localizedDescription
                return
            }
        }
        MugshotAnalytics.shared.capture(.homeWorkbench(action: .preparationCompleted))
        moveHome(to: .capture)
    }

    private func restoreHomeDraft(from attempt: HomeAttemptRecord, id: UUID) {
        let content = attempt.preparation ?? attempt.targets ?? HomeRecipeContent()
        var launch = SipComposerLaunchContext(source: .brewAgain)
        launch.sourceRecipeIdentityID = attempt.recipe?.recipeID
        launch.homeRecipeVersionID = attempt.recipe?.versionID
        if let reference = attempt.recipe,
           let version = homeStore.workspace.version(reference) {
            launch.sourceRecipeVersion = "v\(version.number)"
        }
        draft = SipDraft(
            id: id,
            ownerUserID: draft.ownerUserID,
            launchContext: launch,
            context: .home,
            locationName: "Home",
            drinkType: content.method.drinkType,
            customDrinkType: content.method.drinkType == .other ? content.methodDisplayName : "",
            drinkName: attempt.name,
            brewMethod: content.methodDisplayName,
            equipment: content.equipment.map(\.displayName).joined(separator: " · "),
            brewDetails: content.asBrewDetails(
                recipeID: attempt.recipe?.recipeID,
                versionNumber: attempt.recipe.flatMap { homeStore.workspace.version($0)?.number }
            ),
            homeWorkbenchPhase: .workbench
        )
        draft.homeSipPath = .guided
        draft.homeComparisonSource = draft.currentHomeBrewSnapshot
        draft.homeAttemptActuals = attempt.actuals
    }

    private func addCustomCriterion(_ rawName: String, to target: LogASipV3CriterionTarget) {
        guard let name = rawName.remoteTrimmedNonEmpty else { return }
        switch target {
        case .sip:
            guard !draft.ratingCriteria.contains(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame
            }) else { return }
            draft.ratingCriteria.append(SipRatingCriterionSnapshot(
                name: name,
                weight: 1,
                sortOrder: draft.ratingCriteria.count,
                isPinned: false
            ))
        case .context:
            guard !draft.contextRatingCriteria.contains(where: {
                $0.name.caseInsensitiveCompare(name) == .orderedSame
            }) else { return }
            draft.contextRatingCriteria.append(SipRatingCriterionSnapshot(
                name: name,
                weight: 1,
                sortOrder: draft.contextRatingCriteria.count,
                isPinned: false
            ))
        }
    }
}

private struct WantToTryAchievementBanner: View {
    let cafeName: String
    let reduceMotion: Bool
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if reduceMotion {
                    MugsyModelView(configuration: configuration)
                } else {
                    MugsyAnimatedView(
                        configuration: configuration,
                        action: .celebrating,
                        tapBehavior: .disabled
                    )
                }
            }
            .frame(width: 58, height: 58)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("You tried a saved cafe")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.espressoBrown)
                Text("\(cafeName) was removed from Want to Try.")
                    .font(.system(size: 12))
                    .foregroundColor(.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)
            Button("Undo", action: onUndo)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(.mugshotSageText)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.mugshotMint.opacity(0.30), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.mugshotSageText, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Achievement. You tried \(cafeName). Removed from Want to Try.")
    }

    private var configuration: MugsyModelConfiguration {
        MugsyModelConfiguration(
            expression: .delighted,
            prop: .wishlistBadge,
            outfit: .cafeScout,
            pose: .leaningRight
        )
    }
}

// MARK: - Setup

private struct LogASipV3SetupSurface: View {
    @Binding var draft: SipDraft
    @Binding var photoImages: [UIImage]

    let resumeDraftCount: Int
    let isRecoveryLocked: Bool
    let onResumeDraft: () -> Void
    let onAddPhoto: () -> Void
    let onRemovePhoto: (Int) -> Void
    let onOrganizePhotos: () -> Void
    let onChooseCafe: () -> Void
    let onContinue: () -> Void

    private var hasVisual: Bool {
        !photoImages.isEmpty || draft.photoFallback == .mugsyMissedPhoto
    }

    private var placeholderBinding: Binding<Bool> {
        Binding(
            get: { photoImages.isEmpty && draft.photoFallback == .mugsyMissedPhoto },
            set: { usesPlaceholder in
                draft.photoFallback = usesPlaceholder ? .mugsyMissedPhoto : nil
            }
        )
    }

    private var hasContext: Bool {
        switch draft.context {
        case .cafe: return draft.cafe != nil
        case .home, .recipe, .elsewhere:
            return draft.locationName.remoteTrimmedNonEmpty != nil
        }
    }

    private var canContinue: Bool {
        if draft.isLibraryHome { return draft.drinkName.remoteTrimmedNonEmpty != nil }
        return isHome || (hasVisual && hasContext && draft.drinkName.remoteTrimmedNonEmpty != nil)
    }

    private var isHome: Bool {
        draft.context == .home || draft.context == .recipe
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: isHome && !draft.isLibraryHome ? "Use recipe & brew" : "Start my reflection",
            actionSubtitle: setupActionSubtitle,
            actionIcon: isHome && !draft.isLibraryHome ? "cup.and.heat.waves.fill" : "arrow.right",
            actionEnabled: canContinue,
            contentEnabled: !isRecoveryLocked,
            action: onContinue
        ) {
            SipFlowStartHeader(count: resumeDraftCount, onResume: onResumeDraft)
            if !draft.isLibraryHome {
                SipFlowContextPicker(draft: $draft)
                    .padding(.horizontal, 16)
            }

            if isHome && !draft.isLibraryHome {
                HomeWorkbenchView(draft: $draft)
                    .padding(.horizontal, DesignSystem.Space.md)
            } else {
                LogASipV3PhotoStrip(
                    images: photoImages,
                    posterPhotoIndex: $draft.posterPhotoIndex,
                    usesPlaceholder: placeholderBinding,
                    isOptional: draft.isLibraryHome,
                    onRemovePhoto: onRemovePhoto,
                    onAddPhoto: onAddPhoto,
                    onOrganizePhotos: onOrganizePhotos
                )
                .padding(.horizontal, DesignSystem.Space.md)

                LogASipV3LabeledField(
                    title: "Drink name",
                    placeholder: draft.isLibraryHome ? "What did you make?" : "What are you sipping?",
                    text: $draft.drinkName,
                    systemImage: "cup.and.saucer.fill",
                    accessibilityIdentifier: "logASipV3.drinkName"
                )
                .padding(.horizontal, DesignSystem.Space.md)

                if draft.isLibraryHome {
                    RecipeCaptureLinks(draft: $draft).padding(.horizontal, DesignSystem.Space.md)
                } else {
                    contextField.padding(.horizontal, DesignSystem.Space.md)
                }

                HStack(spacing: 7) {
                    Image(systemName: draft.isLibraryHome ? "lock.fill" : "info.circle")
                        .foregroundStyle(Color.mugshotSageText)
                        .accessibilityHidden(true)
                    Text(contextHelper)
                }
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DesignSystem.Space.md)
            }
        }
    }

    @ViewBuilder
    private var contextField: some View {
        switch draft.context {
        case .cafe:
            Button(action: onChooseCafe) {
                HStack(spacing: 12) {
                    SipFlowTile(systemImage: "storefront.fill")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Cafe")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.roastBrown)
                        Text(draft.cafe?.consumerDisplayName ?? "Choose a cafe")
                            .mugshotDisplay(size: 21)
                            .foregroundStyle(Color.espressoBrown)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.medium))
                        .accessibilityHidden(true)
                        .foregroundStyle(Color.mugshotSageText)
                }
                .padding(13)
                .frame(minHeight: 77)
                .sipFlowCard()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("logASipV3.cafe.selector")
            .accessibilityLabel("Cafe")
            .accessibilityValue(draft.cafe?.consumerDisplayName ?? "Choose a cafe")
            .accessibilityHint("Opens cafe search")
        case .home, .recipe:
            LogASipV3LabeledField(
                title: "Home setup",
                placeholder: "Joe’s Home Cafe",
                text: $draft.locationName,
                systemImage: "house.fill",
                accessibilityIdentifier: "logASipV3.locationName"
            )
        case .elsewhere:
            LogASipV3LabeledField(
                title: "Setting",
                placeholder: "Train, campsite, office…",
                text: $draft.locationName,
                systemImage: "mappin.and.ellipse",
                accessibilityIdentifier: "logASipV3.locationName"
            )
        }
    }

    private var setupActionSubtitle: String {
        if draft.isLibraryHome { return canContinue ? "" : "Enter a drink name." }
        if isHome {
            return "Actual values can be corrected when you finish."
        }
        guard canContinue else {
            if !hasVisual { return "Add a photo or choose “I missed the photo”." }
            if draft.drinkName.remoteTrimmedNonEmpty == nil { return "Enter a drink name." }
            return draft.context == .cafe ? "Choose the cafe." : "Name this setting."
        }
        return ""
    }

    private var contextHelper: String {
        switch draft.context {
        case .cafe:
            return "You’ll rate the drink and the cafe separately."
        case .home, .recipe:
            return draft.isLibraryHome ? "A name is enough for a private sip." : "Save as much or as little recipe evidence as helps future you."
        case .elsewhere:
            return "An exact location is optional."
        }
    }

}

// MARK: - Home brew and capture

private struct LogASipV3HomeSavedSurface: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var draft: SipDraft
    let coverImage: UIImage?
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let saveError: String?
    let onShare: () -> Void
    let onDone: () -> Void
    let onMakeAgain: () -> Void

    @State private var showsHistory = false
    @State private var showsRecipeChoice = false
    @State private var pickingCover = false
    @State private var showsSaveAsRecipeConfirmation = false
    private enum RecipeNotice {
        case saved(String)
        case failed(String)
    }
    @State private var recipeNotice: RecipeNotice?

    private var attempt: HomeAttemptRecord? {
        guard let id = draft.launchContext.homeAttemptID else { return nil }
        return store.workspace.attempts.first { $0.id == id }
    }

    private var method: HomeBrewMethod {
        attempt?.preparation?.method ?? HomeBrewMethod(storedValue: draft.brewMethod)
    }

    private var relatedAttempts: [HomeAttemptRecord] {
        guard let attempt else { return [] }
        return store.workspace.attempts.filter { candidate in
            guard candidate.id != attempt.id else { return false }
            if let recipeID = attempt.recipe?.recipeID {
                return candidate.recipe?.recipeID == recipeID
            }
            return candidate.preparation?.method == attempt.preparation?.method
                && candidate.name.caseInsensitiveCompare(attempt.name) == .orderedSame
        }
    }

    private var hasRecipeChange: Bool {
        guard let attempt, attempt.recipe != nil,
              let preparation = attempt.preparation,
              let targets = attempt.targets else { return false }
        guard preparation == targets else { return true }
        let actuals = attempt.actuals
        return differs(actuals.dose, targets.targets.dose)
            || differs(actuals.output, targets.targets.resolvedOutput)
            || differs(actuals.seconds, targets.targets.seconds ?? targets.targets.steepSeconds)
            || differs(actuals.temperature, targets.targets.temperature)
            || (!actuals.grind.isEmpty && actuals.grind != targets.targets.grind)
            || !actuals.customFields.isEmpty
    }

    private func differs(_ actual: Double?, _ target: Double?) -> Bool {
        guard let actual else { return false }
        guard let target else { return true }
        return abs(actual - target) > 0.001
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: "Done",
            actionSubtitle: "Your private sip is in your journal.",
            actionIcon: "checkmark",
            contentEnabled: true,
            action: onDone
        ) {
            MugshotScreenHeader(
                "Saved privately",
                subtitle: store.isSyncing ? "Saved here · Syncing" : "Your Home sip is in the journal."
            )

            if let attempt {
                VStack(alignment: .leading, spacing: 16) {
                    savedHero(attempt)
                    if RoadmapFeatureFlags.libraryEnabled {
                        RecipeDefaultRetry(store: store, attempt: attempt)
                        RecipePinControl(store: store, attempt: attempt)
                        if let id = attempt.recipe?.recipeID, !attempt.photoNames.isEmpty {
                            Button("Use my photo as cover", systemImage: "photo") { pickingCover = true }
                                .frame(minHeight: 44)
                                .sheet(isPresented: $pickingCover) {
                                    PrivateCoverPicker(store: store, recipeID: id, suggestedPhoto: attempt.coverPhoto)
                                }
                        }
                    }

                    if let summary = preparationSummary(attempt) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(summaryTitle(attempt))
                                .font(.headline)
                                .foregroundStyle(Color.espressoBrown)
                            Text(summary)
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if !attempt.ratingCriteria.filter(\.isRelevant).isEmpty {
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(attempt.ratingCriteria.filter(\.isRelevant)) { criterion in
                                    Text(criterion.score > 0
                                         ? "\(criterion.name) · \(HomeRecipeContent.number(criterion.score))"
                                         : criterion.name)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10).padding(.vertical, 7)
                                        .background(Color.mugshotMint.opacity(0.22), in: Capsule())
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }

                    if let makeAgain = attempt.makeAgain {
                        LabeledContent("Make again", value: makeAgain.title)
                            .font(.system(size: 14, weight: .semibold))
                    }

                    if let recipeNotice {
                        switch recipeNotice {
                        case .saved(let message):
                            Label(message, systemImage: "checkmark.circle")
                                .font(.subheadline).foregroundStyle(Color.mugshotSageText)
                        case .failed(let message):
                            Label(message, systemImage: "exclamationmark.triangle")
                                .font(.subheadline).foregroundStyle(Color.roastBrown)
                        }
                    }
                    if let message = saveError ?? store.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    let layout = textSize >= .xxLarge
                        ? AnyLayout(VStackLayout(spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        Button(action: onMakeAgain) {
                            Label("Make again", systemImage: "arrow.clockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SecondaryButtonStyle())

                        if draft.recipeCup == nil {
                            Button(action: onShare) {
                                Label("Share", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                    }
                    if draft.recipeCup == nil {
                        Text("Share opens a separate post for review. Your make notes stay private.")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        if attempt.recipe == nil {
                            Button {
                                showsSaveAsRecipeConfirmation = true
                            } label: {
                                receiptAction("Save as recipe", icon: "book.pages")
                            }
                        } else if hasRecipeChange && draft.recipeCup == nil {
                            Button {
                                MugshotAnalytics.shared.capture(.homeWorkbench(action: .recipeUpdateOffered))
                                showsRecipeChoice = true
                            } label: {
                                receiptAction("Save today's setup?", icon: "point.3.connected.trianglepath.dotted")
                            }
                        }

                        Button {
                            showsHistory = true
                        } label: {
                            receiptAction(relatedAttempts.isEmpty ? "History" : "Compare attempts", icon: "clock")
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, DesignSystem.Space.md)
            }
        }
        .confirmationDialog("Save today's setup?", isPresented: $showsRecipeChoice) {
            Button("Just this time", role: .cancel) {}
            Button("Save a new version") {
                if let attempt { updateRecipe(from: attempt) }
            }
        } message: {
            Text("Your sip is already saved. Earlier recipe versions will stay as they are.")
        }
        .confirmationDialog("Save as a recipe?", isPresented: $showsSaveAsRecipeConfirmation) {
            Button("Save preparation only") {
                if let attempt { saveAsRecipe(attempt) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Mugshot will save the method, preparation values, ingredients, and steps. Rating, private reflection, photos, and next-time notes stay with this journal entry.")
        }
        .sheet(isPresented: $showsHistory) {
            if RoadmapFeatureFlags.libraryEnabled, let id = attempt?.recipe?.recipeID {
                RecipeCupHistory(store: store, recipeID: id)
            } else {
            NavigationStack {
                List {
                    if let attempt {
                        savedAttemptRow(attempt, label: "This make")
                    }
                    ForEach(relatedAttempts.sorted { $0.createdAt > $1.createdAt }) { item in
                        savedAttemptRow(item, label: nil)
                    }
                }
                .scrollContentBackground(.hidden)
                .background(Color.creamWhite)
                .navigationTitle(relatedAttempts.isEmpty ? "History" : "Compare attempts")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    MugshotToolbarAction(placement: .confirmationAction) {
                        Button("Done") { showsHistory = false }
                    }
                }
            }
            }
        }
    }

    private func receiptAction(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.mugshotSageText)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
    }

    private func savedHero(_ attempt: HomeAttemptRecord) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Group {
                if let coverImage {
                    Image(uiImage: coverImage).resizable().scaledToFill()
                } else {
                    HomeMethodIconView(method: method, size: 38)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.mugshotMint.opacity(0.2))
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(attempt.name)
                    .font(.system(.title2, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                if method != .other && method.title.caseInsensitiveCompare(attempt.name) != .orderedSame {
                    Text(method.title)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
                Text(attempt.resolvedRating.map { "\(HomeRecipeContent.number($0)) / 5" } ?? "Unrated")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.mugshotSageText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func summaryTitle(_ attempt: HomeAttemptRecord) -> String {
        if draft.recipeCup != nil { return "In this cup" }
        let values = attempt.actuals
        return values.dose != nil || values.output != nil || values.seconds != nil
            ? "Recorded measurements" : "Planned setup"
    }

    private func preparationSummary(_ attempt: HomeAttemptRecord) -> String? {
        if draft.recipeCup != nil, let cup = attempt.preparation {
            return cup.ingredients.map { row in
                [row.name, row.recipeAmount].filter { !$0.isEmpty }.joined(separator: " · ")
            }.joined(separator: "\n").remoteTrimmedNonEmpty
        }
        let actuals = attempt.actuals
        var parts: [String] = []
        if let dose = actuals.dose { parts.append("\(HomeRecipeContent.number(dose)) g \(method.inputLabel.lowercased())") }
        if let output = actuals.output { parts.append("\(HomeRecipeContent.number(output)) \(method.outputUnit) \(method.outputLabel.lowercased())") }
        if let seconds = actuals.seconds { parts.append(HomeRecipeContent.durationSummary(seconds)) }
        if parts.isEmpty { return attempt.preparation?.displaySummary.remoteTrimmedNonEmpty }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func savedAttemptRow(_ attempt: HomeAttemptRecord, label: String?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let label { Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText) }
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text(attempt.createdAt, format: .dateTime.month(.abbreviated).day().year())
                if textSize < .xxLarge { Spacer() }
                Text(attempt.resolvedRating.map { "\(HomeRecipeContent.number($0)) / 5" } ?? "Unrated")
            }
            .font(.headline)
            if let summary = preparationSummary(attempt) {
                Text(summary).font(.subheadline).foregroundStyle(Color.roastBrown)
            }
            if !attempt.nextTimeNote.isEmpty {
                Label(attempt.nextTimeNote, systemImage: "lightbulb").font(.subheadline).foregroundStyle(Color.roastBrown)
            }
        }
        .padding(.vertical, 4)
    }

    private func saveAsRecipe(_ attempt: HomeAttemptRecord) {
        do {
            let recipeID: UUID
            if draft.recipeCup != nil {
                recipeID = try store.saveDrink(from: attempt.id, owner: .forUserID(draft.ownerUserID))
            } else {
                var content = attempt.recipeCandidate
                content.template = .preparation
                content.name = attempt.name
                recipeID = try store.saveRecipe(HomeRecipeEditorDraft(content: content))
            }
            recipeNotice = .saved("Saved to Recipes.")
            if let version = store.workspace.recipes.first(where: { $0.id == recipeID })?.current {
                draft.launchContext.sourceRecipeIdentityID = recipeID
                draft.launchContext.homeRecipeVersionID = version.id
                draft.launchContext.sourceRecipeVersion = "v\(version.number)"
            }
            Task { await store.synchronize() }
        } catch {
            recipeNotice = .failed(error.localizedDescription)
        }
    }

    private func updateRecipe(from attempt: HomeAttemptRecord) {
        guard let reference = attempt.recipe,
              let recipe = store.workspace.recipes.first(where: { $0.id == reference.recipeID }) else { return }
        do {
            var content = attempt.recipeCandidate
            content.name = recipe.current?.content.name ?? attempt.name
            let draft = HomeRecipeEditorDraft(
                recipeID: recipe.id,
                baseVersionID: reference.versionID,
                content: content
            )
            _ = try store.saveRecipe(draft)
            MugshotAnalytics.shared.capture(.homeWorkbench(action: .recipeUpdateAccepted))
            recipeNotice = .saved("Saved a new recipe version.")
            Task { await store.synchronize() }
        } catch {
            recipeNotice = .failed(error.localizedDescription)
        }
    }
}

private struct LogASipV3HomeBrewSurface: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var draft: SipDraft
    let content: HomeRecipeContent
    let session: HomePreparationSession?
    let isRecoveryLocked: Bool
    let onSessionChange: (HomePreparationSession) -> Void
    let onSkipGuidance: () -> Void
    let onSaveDraft: () -> Void
    let onContinue: () -> Void
    @State private var showsChanges = false
    @State private var changesDetent = PresentationDetent.large
    @State private var timerStartedAt: Date?
    @State private var stepIndex: Int
    @State private var completedIngredientIDs: Set<UUID>
    @State private var reminderError: String?
    @State private var pendingLinkedIngredient: HomeRecipeIngredient?
    @State private var linkedRecipeDetail: HomeLinkedRecipeSheet?
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared

    init(
        draft: Binding<SipDraft>,
        content: HomeRecipeContent,
        session: HomePreparationSession?,
        isRecoveryLocked: Bool,
        onSessionChange: @escaping (HomePreparationSession) -> Void,
        onSkipGuidance: @escaping () -> Void,
        onSaveDraft: @escaping () -> Void,
        onContinue: @escaping () -> Void
    ) {
        _draft = draft
        self.content = content
        self.session = session
        self.isRecoveryLocked = isRecoveryLocked
        self.onSessionChange = onSessionChange
        self.onSkipGuidance = onSkipGuidance
        self.onSaveDraft = onSaveDraft
        self.onContinue = onContinue
        _timerStartedAt = State(initialValue: session?.timerStartedAt)
        _stepIndex = State(initialValue: session?.stepIndex ?? 0)
        _completedIngredientIDs = State(initialValue: session?.completedIngredientIDs ?? [])
    }

    private var method: HomeBrewMethod {
        HomeBrewMethod(storedValue: draft.brewMethod)
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: "Finished making",
            actionSubtitle: "Actual measurements stay optional.",
            actionIcon: "cup.and.heat.waves.fill",
            contentEnabled: !isRecoveryLocked,
            action: finishMaking
        ) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    if !textSize.isAccessibilitySize {
                        HomeMethodIconView(method: method, size: 36)
                            .frame(width: 52, height: 52)
                            .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        let name = draft.brewDetails.coffeeBag?.name ?? draft.drinkName.remoteTrimmedNonEmpty ?? "Today’s brew"
                        Text(name).mugshotDisplay(size: 30).accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("mugshot.screen.title.make")
                        let context = [
                            name == method.title ? nil : method.title,
                            draft.equipment.remoteTrimmedNonEmpty,
                            draft.homeSourceRecipeVersion.map { "Recipe \($0)" }
                        ].compactMap { $0 }
                        if !context.isEmpty {
                            Text(context.joined(separator: " · ")).font(.subheadline).foregroundStyle(Color.roastBrown)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                LogASipV3HomeRecipeGlance(draft: draft)
            }
            .padding(.top, DesignSystem.Space.sm)
            .padding(.horizontal, DesignSystem.Space.md)

            if !content.ingredients.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ingredients").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(content.ingredients) { ingredient in
                        Button {
                            if ingredient.recipe != nil {
                                pendingLinkedIngredient = ingredient
                            } else if completedIngredientIDs.contains(ingredient.id) {
                                completedIngredientIDs.remove(ingredient.id)
                            } else {
                                completedIngredientIDs.insert(ingredient.id)
                            }
                            if ingredient.recipe == nil { persistProgress() }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: completedIngredientIDs.contains(ingredient.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(Color.mugshotSageText)
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(ingredientText(ingredient)).foregroundStyle(Color.espressoBrown)
                                    if ingredient.recipe != nil {
                                        Text("Linked recipe").font(.subheadline).foregroundStyle(Color.roastBrown)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(completedIngredientIDs.contains(ingredient.id) ? "Ready" : "Not marked ready")
                    }
                }
                .padding(.horizontal, DesignSystem.Space.md)
            }

            if !content.visibleSteps.isEmpty {
                let safeIndex = min(max(stepIndex, 0), content.visibleSteps.count - 1)
                let current = content.visibleSteps[safeIndex]
                VStack(alignment: .leading, spacing: 12) {
                    let flow = textSize >= .xxLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 10))
                    flow {
                        Text("Step \(safeIndex + 1) of \(content.visibleSteps.count)")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                            .accessibilityAddTraits(.isHeader)
                        if textSize < .xxLarge { Spacer(minLength: 0) }
                        if let water = content.cumulativeWater(through: safeIndex) {
                            Text("\(HomeRecipeContent.number(water)) g total")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.roastBrown)
                        }
                    }
                    Text(current.instruction.remoteTrimmedNonEmpty ?? "Continue this preparation")
                        .mugshotDisplay(size: 23)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 6) {
                        if let start = current.startSeconds {
                            Label("At \(HomeRecipeContent.durationSummary(start))", systemImage: "clock")
                        }
                        if let wait = current.waitSeconds {
                            Label("Wait \(HomeRecipeContent.durationSummary(wait))", systemImage: "timer")
                        }
                        if let water = current.waterGrams {
                            Label("\(current.waterMode == .incremental ? "Add" : "Pour to") \(HomeRecipeContent.number(water)) g", systemImage: "drop")
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.roastBrown)

                    flow {
                        Button("Previous") { stepIndex = max(0, safeIndex - 1); persistProgress() }
                            .disabled(safeIndex == 0)
                        if textSize < .xxLarge { Spacer(minLength: 0) }
                        Button(safeIndex == content.visibleSteps.count - 1 ? "Step complete" : "Next") {
                            stepIndex = min(content.visibleSteps.count - 1, safeIndex + 1)
                            persistProgress()
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.mugshotMint.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
                .padding(.horizontal, DesignSystem.Space.md)
            }

            if supportsTimer {
                VStack(spacing: 10) {
                    if let timerStartedAt {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(elapsedText(from: timerStartedAt, to: context.date))
                                .font(.largeTitle.weight(.medium).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                    } else {
                        Text("00:00").font(.largeTitle.weight(.medium).monospacedDigit())
                            .accessibilityLabel("Zero seconds")
                    }
                    Button(timerStartedAt == nil ? "Start optional timer" : "Timer running") {
                        if timerStartedAt == nil { timerStartedAt = .now }
                        persistProgress()
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    if isLongPreparation, let readyAt = workingSession?.readyAt {
                        Text(readyAt > .now ? "Ready around \(readyAt.formatted(date: .abbreviated, time: .shortened))" : "Ready to finish")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Color.roastBrown)
                        Button(workingSession?.reminderEnabled == true ? "Reminder on" : "Remind me when ready") {
                            toggleReminder()
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, DesignSystem.Space.md)
            }

            if let note = store.workspace.recipes.first(where: { $0.id == draft.launchContext.sourceRecipeIdentityID })?.nextTimeNote.remoteTrimmedNonEmpty {
                Label("Next time: \(note)", systemImage: "arrow.uturn.forward.circle")
                    .font(.body)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.sandBeige.opacity(0.38))
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                    .padding(.horizontal, DesignSystem.Space.md)
            }

            VStack(spacing: 0) {
                Button { finishMaking() } label: {
                    brewAction("I already made this", icon: "cup.and.saucer")
                }
                Divider()
                Button { onSkipGuidance(); finishMaking() } label: {
                    brewAction("Skip guidance", icon: "forward.end")
                }
                Divider()
                Button { persistProgress(); onSaveDraft() } label: {
                    brewAction("Save draft and exit", icon: "square.and.arrow.down")
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, DesignSystem.Space.md)

            if let reminderError {
                Label(reminderError, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Color.roastBrown)
                    .padding(.horizontal, DesignSystem.Space.md)
            }
        }
        .sheet(isPresented: $showsChanges) {
            NavigationStack {
                Form {
                    Section {
                        Text("Record what you measured. Leave anything unknown blank. Your targets stay separate.")
                            .font(.subheadline).foregroundStyle(Color.roastBrown)
                    }
                    Section("This make") {
                        HomeNumberField(title: "Actual \(method.inputLabel.lowercased()) (g)", value: Binding(
                            get: { draft.homeAttemptActuals.dose },
                            set: { draft.homeAttemptActuals.dose = $0 }
                        ))
                        HomeNumberField(title: "Actual \(method.outputLabel.lowercased()) (\(method.outputUnit))", value: Binding(
                            get: { draft.homeAttemptActuals.output },
                            set: { draft.homeAttemptActuals.output = $0 }
                        ))
                        HomeNumberField(title: "Time (seconds)", value: Binding(
                            get: { draft.homeAttemptActuals.seconds },
                            set: { draft.homeAttemptActuals.seconds = $0 }
                        ), format: .number.precision(.fractionLength(0...2)))
                        if method.defaultShowsTemperature {
                            HomeNumberField(title: "Temperature (°C)", value: Binding(
                                get: { draft.homeAttemptActuals.temperature },
                                set: { draft.homeAttemptActuals.temperature = $0 }
                            ))
                        }
                    }
                    if !content.fields.filter(\.isVisible).isEmpty {
                        Section("Custom actuals") {
                            ForEach(content.fields.filter(\.isVisible)) { field in
                                if field.kind == .choice {
                                    Picker(field.label, selection: customActualBinding(for: field)) {
                                        Text("Not recorded").tag("")
                                        ForEach(field.choices, id: \.self) { Text($0).tag($0) }
                                    }
                                } else {
                                    TextField(field.label, text: customActualBinding(for: field))
                                        .mugshotInput()
                                        .keyboardType(field.kind == .number || field.kind == .duration ? .decimalPad : .default)
                                }
                            }
                        }
                    }
                    Section {
                        Button("Save changes & continue") {
                            MugshotAnalytics.shared.capture(.homeWorkbench(action: .changesUsed))
                            showsChanges = false
                            onContinue()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        Button("Skip changes") {
                            draft.homeAttemptActuals = HomeAttemptActuals()
                            MugshotAnalytics.shared.capture(.homeWorkbench(action: .changesSkipped))
                            showsChanges = false
                            onContinue()
                        }
                    } footer: {
                        Text("If you skip, the measurements and timer result for this make will be cleared.")
                            .foregroundStyle(Color.roastBrown)
                    }
                }
                .mugshotKeyboardControls()
                .scrollDismissesKeyboard(.interactively)
                .tint(.mugshotSageText)
                .scrollContentBackground(.hidden).background(Color.creamWhite)
                .navigationTitle("Anything different?")
                .navigationBarTitleDisplayMode(.inline)
            }
            .modifier(MugshotDebugDynamicTypeModifier())
            .presentationDetents([.large, .medium], selection: $changesDetent)
            .presentationDragIndicator(.visible)
        }
        .confirmationDialog(
            pendingLinkedIngredient?.name.remoteTrimmedNonEmpty ?? "Linked component",
            isPresented: Binding(
                get: { pendingLinkedIngredient != nil },
                set: { if !$0 { pendingLinkedIngredient = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Already prepared") {
                if let ingredient = pendingLinkedIngredient {
                    completedIngredientIDs.insert(ingredient.id)
                    persistProgress()
                }
                pendingLinkedIngredient = nil
            }
            Button("Open linked recipe") {
                if let reference = pendingLinkedIngredient?.recipe {
                    linkedRecipeDetail = HomeLinkedRecipeSheet(reference: reference)
                }
                pendingLinkedIngredient = nil
            }
            Button("Cancel", role: .cancel) { pendingLinkedIngredient = nil }
        } message: {
            Text("Is this component ready, or do you need its preparation details first?")
        }
        .sheet(item: $linkedRecipeDetail) { item in
            HomeLinkedRecipeDetail(store: store, reference: item.reference)
        }
    }

    private func brewAction(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.body.weight(.medium))
            .foregroundStyle(Color.mugshotSageText)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .contentShape(Rectangle())
    }

    private var workingSession: HomePreparationSession? {
        guard let id = draft.launchContext.homePreparationSessionID else { return session }
        return store.workspace.sessions.first { $0.id == id } ?? session
    }

    private var supportsTimer: Bool {
        method != .pod && method != .instant && method != .tonicSoda && method != .completeDrink
    }

    private var isLongPreparation: Bool {
        method == .coldBrew || method == .coldBrewTea
    }

    private func finishMaking() {
        if let timerStartedAt {
            draft.homeAttemptActuals.seconds = max(1, Date().timeIntervalSince(timerStartedAt))
        }
        persistProgress()
        showsChanges = true
    }

    private func persistProgress() {
        guard var updated = workingSession else { return }
        updated.stepIndex = stepIndex
        updated.completedIngredientIDs = completedIngredientIDs
        updated.timerStartedAt = timerStartedAt
        onSessionChange(updated)
    }

    private func toggleReminder() {
        guard let current = workingSession else { return }
        Task { @MainActor in
            do {
                try await store.setReminder(for: current, enabled: !current.reminderEnabled)
                reminderError = nil
            } catch {
                reminderError = error.localizedDescription
            }
        }
    }

    private func ingredientText(_ ingredient: HomeRecipeIngredient) -> String {
        let amount = ingredient.amount.map { "\(HomeRecipeContent.number($0)) \(ingredient.unit) " } ?? ""
        return amount + (ingredient.name.remoteTrimmedNonEmpty ?? "Linked recipe")
    }

    private func elapsedText(from start: Date, to end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSince(start)))
        let hours = total / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%02d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%02d:%02d", minutes, seconds)
    }

    private func customActualBinding(for definition: HomeCustomField) -> Binding<String> {
        Binding(
            get: {
                draft.homeAttemptActuals.customFields.first(where: {
                    ($0.stableKey ?? $0.id.uuidString) == (definition.stableKey ?? definition.id.uuidString)
                })?.value ?? ""
            },
            set: { value in
                var actuals = draft.homeAttemptActuals
                let key = definition.stableKey ?? definition.id.uuidString
                actuals.customFields.removeAll {
                    ($0.stableKey ?? $0.id.uuidString) == key
                }
                if !value.isEmpty {
                    var field = definition
                    field.value = value
                    actuals.customFields.append(field)
                }
                draft.homeAttemptActuals = actuals
            }
        )
    }
}

private struct LogASipV3HomeActualsSurface: View {
    @Binding var draft: SipDraft
    let isRecoveryLocked: Bool
    let onContinue: () -> Void

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: "Save actuals & capture cup",
            actionSubtitle: "Differences stay private unless you later share a recipe.",
            actionIcon: "camera.fill",
            contentEnabled: !isRecoveryLocked,
            action: onContinue
        ) {
            MugshotScreenHeader(
                "What changed?",
                subtitle: "Record what actually happened."
            )
            HomeBrewActualsView(draft: $draft)
                .padding(.horizontal, DesignSystem.Space.md)
        }
    }
}

private struct LogASipV3HomeCaptureSurface: View {
    @Binding var draft: SipDraft
    @Binding var photoImages: [UIImage]
    let isRecoveryLocked: Bool
    let onAddPhoto: () -> Void
    let onRemovePhoto: (Int) -> Void
    let onOrganizePhotos: () -> Void
    let onContinue: () -> Void
    @ObservedObject private var homeStore = HomeRecipeWorkspaceStore.shared
    @State private var showsRecipePicker = false
    @State private var showsRememberedDetails = false

    private var canContinue: Bool {
        draft.drinkName.remoteTrimmedNonEmpty != nil
    }

    private var selectedRecipeContent: HomeRecipeContent? {
        guard let recipeID = draft.launchContext.sourceRecipeIdentityID,
              let versionID = draft.launchContext.homeRecipeVersionID else { return nil }
        return homeStore.workspace.recipes.first(where: { $0.id == recipeID })?
            .versions.first(where: { $0.id == versionID })?.content
    }

    private var placeholderBinding: Binding<Bool> {
        Binding(
            get: { photoImages.isEmpty && draft.photoFallback == .mugsyMissedPhoto },
            set: { draft.photoFallback = $0 ? .mugsyMissedPhoto : nil }
        )
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: "Continue to sip",
            actionSubtitle: canContinue
                ? "Rating and notes are optional."
                : "Name the sip to continue. Photos stay optional.",
            actionIcon: "arrow.right",
            actionEnabled: canContinue,
            contentEnabled: !isRecoveryLocked,
            action: onContinue
        ) {
            SipFlowTitle(draft.homeSipPath == .quick ? "Log a Sip" : "Capture your sip") {
                Label("Private", systemImage: "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
            }

            LogASipV3PhotoStrip(
                images: photoImages,
                posterPhotoIndex: $draft.posterPhotoIndex,
                usesPlaceholder: placeholderBinding,
                isOptional: true,
                onRemovePhoto: onRemovePhoto,
                onAddPhoto: onAddPhoto,
                onOrganizePhotos: onOrganizePhotos
            )
            .padding(.horizontal, DesignSystem.Space.md)

            LogASipV3LabeledField(
                title: "Drink name",
                placeholder: "Name this sip",
                text: $draft.drinkName,
                systemImage: "cup.and.saucer.fill",
                accessibilityIdentifier: "logASipV3.drinkName"
            )
            .padding(.horizontal, DesignSystem.Space.md)

            Text("A name is enough for a private sip.")
                .font(.footnote)
                .foregroundStyle(Color.roastBrown)
                .padding(.horizontal, DesignSystem.Space.md)

            if draft.homeSipPath == .quick {
                Button {
                    showsRecipePicker = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "book.pages")
                            .foregroundStyle(Color.mugshotSageText)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(draft.launchContext.sourceRecipeIdentityID == nil ? "Attach a recipe" : "Change attached recipe")
                                .font(.body.weight(.semibold))
                            Text(draft.brewDetails.recipeDisplayName ?? "Optional. Choosing a recipe fills in the name.")
                                .font(.caption).foregroundStyle(Color.roastBrown)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(Color.mugshotSageText)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, DesignSystem.Space.md)
            }

            DisclosureGroup(isExpanded: $showsRememberedDetails) {
                VStack(spacing: 10) {
                    let method = HomeBrewMethod(storedValue: draft.brewMethod)
                    HomeNumberField(title: "\(method.inputLabel) (g)", value: Binding(
                        get: { draft.homeAttemptActuals.dose },
                        set: { draft.homeAttemptActuals.dose = $0 }
                    ))
                    HomeNumberField(title: "\(method.outputLabel) (\(method.outputUnit))", value: Binding(
                        get: { draft.homeAttemptActuals.output },
                        set: { draft.homeAttemptActuals.output = $0 }
                    ))
                    HomeNumberField(title: "Time (seconds)", value: Binding(
                        get: { draft.homeAttemptActuals.seconds },
                        set: { draft.homeAttemptActuals.seconds = $0 }
                    ), format: .number.precision(.fractionLength(0...2)))
                    ForEach(selectedRecipeContent?.fields.filter(\.isVisible) ?? []) { field in
                        TextField(field.label, text: quickCustomActualBinding(for: field))
                            .mugshotInput()
                            .keyboardType(field.kind == .number || field.kind == .duration ? .decimalPad : .default)
                    }
                }
                .font(.body)
                .padding(.top, 10)
            } label: {
                Text(draft.homeSipPath == .quick ? "Add what I remember" : "Add or edit changes")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .font(.body.weight(.semibold))
            .tint(Color.mugshotSageText)
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(Color.foamWhite)
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DesignSystem.Radius.control).stroke(Color.mugshotLine))
            .padding(.horizontal, DesignSystem.Space.md)

            LogASipV3HomePublishSummary(draft: draft)
                .padding(.horizontal, DesignSystem.Space.md)
        }
        .onAppear {
            if draft.homeSipPath == .guided, draft.drinkName.remoteTrimmedNonEmpty == nil {
                draft.drinkName = draft.brewDetails.coffeeBag?.name
                    ?? "Home \(HomeBrewMethod(storedValue: draft.brewMethod).title)"
            }
        }
        .sheet(isPresented: $showsRecipePicker) {
            HomeSipRecipePicker(store: homeStore) { recipe, version in
                draft.launchContext.sourceRecipeIdentityID = recipe.id
                draft.launchContext.homeRecipeVersionID = version.id
                draft.launchContext.sourceRecipeVersion = "v\(version.number)"
                draft.drinkName = version.content.name
                draft.brewMethod = version.content.methodDisplayName
                draft.drinkType = version.content.method.drinkType
                draft.customDrinkType = version.content.method.drinkType == .other ? version.content.methodDisplayName : ""
                draft.brewDetails = version.content.asBrewDetails(
                    recipeID: recipe.id,
                    versionNumber: version.number
                )
                showsRecipePicker = false
            }
            .modifier(MugshotDebugDynamicTypeModifier())
        }
    }


    private func quickCustomActualBinding(for definition: HomeCustomField) -> Binding<String> {
        Binding(
            get: {
                draft.homeAttemptActuals.customFields.first(where: {
                    ($0.stableKey ?? $0.id.uuidString) == (definition.stableKey ?? definition.id.uuidString)
                })?.value ?? ""
            },
            set: { value in
                var actuals = draft.homeAttemptActuals
                let key = definition.stableKey ?? definition.id.uuidString
                actuals.customFields.removeAll { ($0.stableKey ?? $0.id.uuidString) == key }
                if !value.isEmpty {
                    var field = definition
                    field.value = value
                    actuals.customFields.append(field)
                }
                draft.homeAttemptActuals = actuals
            }
        )
    }
}

private struct LogASipV3HomeRecipeDecisionSurface: View {
    @Binding var draft: SipDraft
    let coverImage: UIImage?
    let isRecoveryLocked: Bool
    let onContinue: () -> Void
    let onSkip: () -> Void

    private var sourceVersion: String {
        draft.homeSourceRecipeVersion ?? "v0"
    }

    private var keepTitle: String {
        draft.homeSourceRecipeVersion == nil ? "Keep as today’s attempt" : "Keep Recipe \(sourceVersion)"
    }

    private var createTitle: String {
        draft.homeSourceRecipeVersion == nil
            ? "Save Recipe \(draft.homeNextRecipeVersion)"
            : "Create Recipe \(draft.homeNextRecipeVersion)"
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: "Save recipe & review",
            actionSubtitle: "Recipe visibility starts Private.",
            actionIcon: "arrow.right",
            contentEnabled: !isRecoveryLocked,
            action: onContinue
        ) {
            MugshotScreenHeader(
                "Save your brew",
                subtitle: "Choose what happens to the recipe."
            )

            HStack(spacing: 14) {
                Group {
                    if let coverImage {
                        Image(uiImage: coverImage).resizable().scaledToFill()
                    } else {
                        Color.mugshotMint.opacity(0.2)
                            .overlay(Image(systemName: "cup.and.heat.waves.fill").foregroundStyle(Color.mugshotSage))
                    }
                }
                .frame(width: 92, height: 108)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 7) {
                    Text(draft.drinkName)
                        .font(.system(size: 20, weight: .semibold, design: .serif))
                    Label(
                        "\(draft.overallScore.formatted(.number.precision(.fractionLength(1)))) · \(draft.homeMakeAgain?.title ?? "Decision saved")",
                        systemImage: "star.fill"
                    )
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.mugshotSage)
                    Text(draft.brewDetails.extractionSummary ?? HomeBrewMethod(storedValue: draft.brewMethod).title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.secondaryText)
                }
                Spacer()
            }
            .padding(14)
            .cardStyle(radius: DesignSystem.Radius.card, shadow: DesignSystem.subtleShadow)
            .padding(.horizontal, DesignSystem.Space.md)

            VStack(alignment: .leading, spacing: 10) {
                LogASipV3SectionHeader(
                    title: "Your recipe",
                    subtitle: draft.homeSourceRecipeVersion == nil
                        ? "Save a reusable first version only if it helps."
                        : "Recipe \(sourceVersion) stays unchanged unless you create a new version."
                )

                decisionCard(
                    .keepExisting,
                    title: keepTitle,
                    detail: draft.homeSourceRecipeVersion == nil
                        ? "Keep the result in your Home journal without making a recipe."
                        : "Attach today’s result without changing the existing recipe."
                )
                decisionCard(
                    .createNewVersion,
                    title: createTitle,
                    detail: "Freeze today’s changed values as an immutable version."
                )

                if draft.homeRecipeDecision == .createNewVersion,
                   let summary = HomeBrewComparison.compare(
                       current: draft.currentHomeBrewSnapshot,
                       with: draft.homeComparisonSource
                   ).summary {
                    Label(summary, systemImage: "list.bullet.clipboard.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(14)
                        .background(Color.mugshotMint.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                }

                HStack {
                    Label("Recipe visibility", systemImage: "lock.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("Private")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.mugshotSage)
                }
                .padding(14)
                .background(Color.foamWhite)
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DesignSystem.Radius.control).stroke(Color.mugshotLine, lineWidth: 1))

                Button("Skip recipe changes", action: onSkip)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.mugshotSage)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, DesignSystem.Space.md)
        }
    }

    private func decisionCard(
        _ decision: HomeRecipeDecision,
        title: String,
        detail: String
    ) -> some View {
        let selected = draft.homeRecipeDecision == decision
        return Button {
            draft.homeRecipeDecision = decision
            MugshotHaptic.selection.play()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(selected ? Color.mugshotSage : Color.secondaryText)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Color.espressoBrown)
                    Text(detail)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if selected && decision == .createNewVersion {
                    Text("New version")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.mugshotSage)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(Color.mugshotMint.opacity(0.2), in: Capsule())
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.mugshotMint.opacity(0.12) : Color.foamWhite)
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DesignSystem.Radius.control)
                    .stroke(selected ? Color.mugshotSage : Color.mugshotLine, lineWidth: selected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("logASipV3.home.recipeDecision.\(decision.rawValue)")
    }
}

private struct LogASipV3HomeRecipeGlance: View {
    let draft: SipDraft

    private var method: HomeBrewMethod { HomeBrewMethod(storedValue: draft.brewMethod) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Divider()
            Text("Today’s targets")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if draft.brewDetails.extractionSummary != nil {
                HomeTargetSummary(details: draft.brewDetails, method: method)
            } else {
                Text("No dose, output or time set. You can record what you used when you finish.")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
            }
            if let grind = draft.brewDetails.grindSetting?.remoteTrimmedNonEmpty {
                LabeledContent("Grind", value: grind)
            }
            if let temperature = draft.brewDetails.waterTemperatureCelsius {
                LabeledContent("Temperature", value: "\(HomeRecipeContent.number(temperature)) °C")
            }
            if let ratio = draft.brewDetails.brewRatio {
                LabeledContent("Ratio", value: "1:\(ratio.formatted(.number.precision(.fractionLength(1))))")
            }
            Divider()
        }
        .font(.subheadline)
        .foregroundStyle(Color.espressoBrown, Color.roastBrown)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Sip reflection

private struct LogASipV3SipSurface: View {
    @Binding var draft: SipDraft
    let coverImage: UIImage?
    @Binding var coachIndex: Int
    let flavorAdded: UUID?

    let isRecoveryLocked: Bool
    let canUseLastSetup: Bool
    var isHomeFlow = false
    let onEditSetup: () -> Void
    let onExploreFlavors: () -> Void
    let onAddCriterion: () -> Void
    let onUseLastSetup: () -> Void
    let onContinue: () -> Void

    private var scoreBinding: Binding<Double> {
        Binding(
            get: { draft.overallScore },
            set: { draft.setManualOverallScore($0) }
        )
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
            reflection
                .onChange(of: flavorAdded) { _, _ in
                    withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) {
                        proxy.scrollTo("sip.note", anchor: .center)
                    }
                }
                .onChange(of: draft.homeMakeAgain) { _, choice in
                    guard isHomeFlow, choice == .withATweak else { return }
                    Task { @MainActor in
                        await Task.yield()
                        guard draft.homeMakeAgain == .withATweak else { return }
                        withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) {
                            proxy.scrollTo("home.tweak", anchor: .center)
                        }
                    }
                }
        }
    }

    private var reflection: some View {
        LogASipV3ScrollableSurface(
            actionTitle: isHomeFlow ? (draft.isLibraryHome ? "Review Mugshot" : "Save private sip") : continueTitle,
            actionSubtitle: isHomeFlow || draft.overallScore > 0 ? "" : "Choose a sip rating to continue.",
            actionIcon: "arrow.right",
            actionEnabled: isHomeFlow || draft.overallScore > 0,
            contentEnabled: !isRecoveryLocked,
            action: onContinue
        ) {
            SipFlowTitle("How was the sip?")

            LogASipV3MemorySummary(
                image: coverImage,
                title: draft.drinkName,
                subtitle: draft.contextDisplayNameV3,
                onEdit: onEditSetup
            )
            .padding(.horizontal, DesignSystem.Space.md)

            VStack(spacing: 0) {
                LogASipV3ScoreBlock(
                    title: "Sip rating",
                    subtitle: isHomeFlow ? "Optional" : "Required",
                    score: scoreBinding,
                    accessibilityLabel: "Sip score",
                    isDerived: draft.isOverallScoreDerivedFromCriteria
                )
                LogASipV3MugsyCoach(
                    prompts: LogASipV3CoachPrompt.sip,
                    index: $coachIndex,
                    onExploreFlavors: onExploreFlavors
                )
            }
            .sipFlowCard(radius: 20)
            .padding(.horizontal, DesignSystem.Space.md)

            criteriaEditor

            if isHomeFlow {
                LogASipV3JournalEditor(
                    title: draft.isLibraryHome ? "Sip note" : "Just for my journal",
                    prompt: "What hit first? What stayed with you?",
                    text: $draft.privateNotes,
                    privacyLabel: draft.isLibraryHome ? draft.flowNoteDisclosure : "Only you"
                )
                .id("sip.note")
                .padding(.horizontal, DesignSystem.Space.md)

                VStack(alignment: .leading, spacing: 10) {
                    LogASipV3SectionHeader(
                        title: "Would you make it again?",
                        subtitle: "Optional"
                    )
                    LogASipV3MakeAgainControl(selection: $draft.homeMakeAgain)

                    if draft.homeMakeAgain == .withATweak {
                        VStack(alignment: .leading, spacing: 10) {
                            KeepRecipePortionsChoice(draft: $draft)
                            TextField("What would you change next time?", text: $draft.homeNextTimeNote, axis: .vertical)
                                .mugshotInput()
                                .lineLimit(2...5)
                                .padding(14)
                                .background(Color.foamWhite)
                                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: DesignSystem.Radius.control).stroke(Color.mugshotLine))
                            Label("Private · shown the next time you make this", systemImage: "lock.fill")
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                        }.id("home.tweak")
                    }
                }
                .padding(.horizontal, DesignSystem.Space.md)
            } else {
                LogASipV3JournalEditor(
                    title: "Sip note",
                    prompt: "What hit first? What stayed with you?",
                    text: $draft.privateNotes,
                    privacyLabel: draft.flowNoteDisclosure
                )
                .id("sip.note")
                .padding(.horizontal, DesignSystem.Space.md)
            }
        }
        .onAppear { draft.synchronizeOverallScoreWithCriteria() }
    }

    private var criteriaEditor: some View {
        LogASipV3CriteriaEditor(
            title: "What shaped it?",
            subtitle: "Optional",
            suggestionLabel: isHomeFlow
                ? (draft.recipeCup != nil ? "Suggested for this drink" : "Suggested for your \(HomeBrewMethod(storedValue: draft.brewMethod).title)")
                : "Suggested for this drink",
            criteria: $draft.ratingCriteria,
            suggestions: LogASipV3CriterionSuggestion.sip(for: draft),
            accessibilityScope: "sip",
            canUseLastSetup: canUseLastSetup,
            onUseLastSetup: onUseLastSetup,
            onAddOwn: onAddCriterion
        )
        .padding(.horizontal, DesignSystem.Space.md)
        .onChange(of: draft.ratingCriteria) { _, _ in
            draft.synchronizeOverallScoreWithCriteria()
        }
    }

    private var continueTitle: String {
        switch draft.context {
        case .cafe: return "Continue to cafe"
        case .home, .recipe: return "Continue to home"
        case .elsewhere: return "Continue to setting"
        }
    }
}

// MARK: - Context reflection

private struct LogASipV3ContextSurface: View {
    @Binding var draft: SipDraft
    @Binding var coachIndex: Int
    let coverImage: UIImage?
    let onEditSetup: () -> Void

    let isRecoveryLocked: Bool
    let canUseLastSetup: Bool
    let onAddCriterion: () -> Void
    let onUseLastSetup: () -> Void
    let onContinue: () -> Void

    private var isCafe: Bool { draft.context == .cafe }
    private var isHome: Bool { draft.context == .home || draft.context == .recipe }
    private var showsCoffeeWorkbench: Bool { isHome && draft.drinkType == .coffee }

    private var canContinue: Bool {
        !isCafe || (draft.contextScore ?? 0) >= 1
    }

    private var contextScoreBinding: Binding<Double> {
        Binding(
            get: { draft.contextScore ?? 0 },
            set: {
                draft.setManualContextScore($0, minimum: isCafe ? 1 : 0.5)
            }
        )
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: "Review sip",
            actionSubtitle: canContinue ? "" : "Choose a cafe rating to continue.",
            actionIcon: "arrow.right",
            actionEnabled: canContinue,
            contentEnabled: !isRecoveryLocked,
            action: continueFromContext
        ) {
            SipFlowTitle(reflectionTitle)
            LogASipV3MemorySummary(
                image: coverImage,
                title: draft.contextDisplayNameV3,
                subtitle: draft.drinkName,
                onEdit: onEditSetup
            )
            .padding(.horizontal, DesignSystem.Space.md)

            if isHome {
                LogASipV3MugsyCoach(
                    prompts: contextPrompts,
                    index: $coachIndex,
                    onExploreFlavors: nil
                )
                .padding(.horizontal, DesignSystem.Space.md)

                if showsCoffeeWorkbench {
                    HomeWorkbenchView(draft: $draft)
                        .padding(.horizontal, DesignSystem.Space.md)
                }

                LogASipV3HomeReflection(draft: $draft)
                    .padding(.horizontal, DesignSystem.Space.md)

                LogASipV3JournalEditor(
                    title: "What did you change?",
                    prompt: journalPrompt,
                    text: $draft.contextNotes,
                    privacyLabel: draft.flowNoteDisclosure,
                    minimumHeight: 112
                )
                .padding(.horizontal, DesignSystem.Space.md)
            } else {
                VStack(spacing: 0) {
                    LogASipV3ScoreBlock(
                        title: isCafe ? "Cafe rating" : "Setting rating",
                        subtitle: isCafe ? "Required" : "Optional",
                        score: contextScoreBinding,
                        accessibilityLabel: isCafe ? "Cafe score" : "Setting score",
                        minimumScore: isCafe ? 1 : 0.5,
                        isDerived: draft.isContextScoreDerivedFromCriteria
                    )
                    LogASipV3MugsyCoach(
                        prompts: contextPrompts,
                        index: $coachIndex,
                        onExploreFlavors: nil
                    )
                }
                .sipFlowCard(radius: 20)
                .padding(.horizontal, DesignSystem.Space.md)

                LogASipV3CriteriaEditor(
                    title: "What shaped it?",
                    subtitle: "Optional",
                    suggestionLabel: isCafe ? "Suggested for this cafe" : "Suggested for this setting",
                    criteria: $draft.contextRatingCriteria,
                    suggestions: isCafe
                        ? LogASipV3CriterionSuggestion.cafe
                        : LogASipV3CriterionSuggestion.elsewhere,
                    accessibilityScope: isCafe ? "cafe" : "setting",
                    canUseLastSetup: canUseLastSetup,
                    onUseLastSetup: onUseLastSetup,
                    onAddOwn: onAddCriterion
                )
                .padding(.horizontal, DesignSystem.Space.md)
                .onChange(of: draft.contextRatingCriteria) { _, _ in
                    draft.synchronizeContextScoreWithCriteria()
                }

                LogASipV3JournalEditor(
                    title: isCafe ? "Cafe note" : "Setting note",
                    prompt: journalPrompt,
                    text: $draft.contextNotes,
                    privacyLabel: draft.flowNoteDisclosure,
                    minimumHeight: 63
                )
                .padding(.horizontal, DesignSystem.Space.md)
            }
        }
        .onAppear {
            guard !isHome else { return }
            draft.synchronizeContextScoreWithCriteria()
        }
    }

    private var reflectionTitle: String {
        if showsCoffeeWorkbench { return "Home workbench" }
        if isHome { return "How was it at home?" }
        return isCafe ? "How was the cafe?" : "How was the setting?"
    }

    private var journalPrompt: String {
        if showsCoffeeWorkbench { return "What did you try, and what might future you repeat?" }
        if isHome { return "What will future you want to remember?" }
        return isCafe
            ? "How did the room, service, and value feel?"
            : "How did this place change the memory?"
    }

    private var contextPrompts: [LogASipV3CoachPrompt] {
        if isHome { return LogASipV3CoachPrompt.home }
        return isCafe ? LogASipV3CoachPrompt.cafe : LogASipV3CoachPrompt.elsewhere
    }

    private func continueFromContext() {
        if showsCoffeeWorkbench, draft.currentHomeBrewSnapshot.brewDetails.hasStructuredData {
            _ = try? HomeLibraryStore.shared.remember(
                draft.currentHomeBrewSnapshot,
                in: .forUserID(draft.ownerUserID)
            )
        }
        onContinue()
    }
}

// MARK: - Publish

extension VisitVisibility {
    var postAudienceExplanation: String {
        switch self {
        case .private:
            return "Only you can see this sip in Mugshot."
        case .friends:
            return "Appears in Friends Feed. It can also appear on your public profile and tagged friends’ public profiles, depending on each profile’s settings. It stays out of Everyone Feed."
        case .everyone:
            return "This sip is public. Anyone can see it, including people outside your friends."
        }
    }
}

/// An appended sip inherits the remote visit's audience. Its own selection
/// still drives note limits and future defaults. Never infer a visit audience
/// from a retry record that contains only the requested sip visibility.
struct CafeVisitAudienceDisclosure: Equatable {
    let previousAudience: VisitVisibility?

    init?(draft: SipDraft, signedInID: UUID?) {
        guard let signedInID, draft.context == .cafe,
              draft.cafeSessionSipRole == .secondary, draft.cafeSessionID != nil else { return nil }
        guard let reference = draft.cafeSessionReference,
              reference.id == draft.cafeSessionID, reference.primaryVisitID != nil,
              reference.cafeID == draft.cafe?.id, reference.ownerUserID == signedInID,
              draft.ownerUserID == signedInID else {
            previousAudience = nil
            return
        }
        previousAudience = reference.visibility
    }

    var reminder: String {
        switch previousAudience {
        case .everyone: "Visit was set to Everyone. This sip may be public."
        case .friends: "Visit was set to Friends. This sip may appear on public profiles."
        case .private: "Visit was set to Private. Check whether it changed."
        case nil: "Uses the visit’s audience. This sip may be public."
        }
    }

    var explanation: String {
        let consequence = previousAudience == nil
            ? "The visit’s current audience is unknown. This sip may be public."
            : reminder
        return "Once added, this sip and caption use the cafe visit’s audience, even if you choose Private here. \(consequence) Start a separate sip for a different audience."
    }
}

/// The preparation in a post and the saved version attached to it have
/// separate permissions. A recovered submission may only have the approvals.
enum HomeRecipeAttachmentDisclosure: Equatable {
    case friends, everyone, unverified

    init?(_ attachments: [HomeRecipePostAttachment]?) {
        guard let attachments, !attachments.isEmpty else { return nil }
        if attachments.allSatisfy({ $0.acknowledgesSharing && $0.audience == "everyone" }) {
            self = .everyone
        } else if attachments.allSatisfy({ $0.acknowledgesSharing && $0.audience == "friends" }) {
            self = .friends
        } else {
            self = .unverified
        }
    }

    var summary: String {
        switch self {
        case .everyone: "Instructions · Everyone"
        case .friends: "Instructions · Friends or wider"
        case .unverified: "Check access to attached instructions"
        }
    }

    var explanation: String {
        switch self {
        case .everyone:
            "You approved the attached instructions for Everyone. Anyone can save and adapt them."
        case .friends:
            "You approved the attached instructions for Friends. A public version stays public."
        case .unverified:
            "Check who can see each attachment. Its audience can be broader than the post’s."
        }
    }
}

#if DEBUG
/// Render transient save states without submitting a draft or slowing the save path.
struct PublishStatusPreviewHost: View {
    enum Phase: String, CaseIterable {
        case checking, saving, finishing, finishingPrivate, repair
        case noticePrivate, noticeFriends, noticeEveryone, noticeSaving
        case cafeFollowUp, cafeFollowUpRetry, cafeFollowUpNotice
        case reviewPeople, reviewRecipe, reviewPurchased
        case reviewAttached, reviewAttachedFriends, reviewAttachedRetry
    }

    static var current: Self? {
        let args = ProcessInfo.processInfo.arguments
        return Phase.allCases.first { args.contains("--publish-preview=" + $0.rawValue) }
            .map { Self(phase: $0) }
    }

    let phase: Phase
    @State private var showsNotice = false
    @State private var noticeError: String?

    @State private var showsTags = false
    @State private var sample: SipDraft

    init(phase: Phase) {
        self.phase = phase
        let owner = UUID()
        let cafe = Cafe(name: "Mugshot Test Cafe")
        var draft: SipDraft
        switch phase {
        case .cafeFollowUp, .cafeFollowUpRetry, .cafeFollowUpNotice:
            var visit = CafeSessionDraft(
                ownerUserID: owner, cafeID: cafe.id, status: .complete,
                visibility: phase == .cafeFollowUpRetry ? .private : .everyone,
                primaryVisitID: phase == .cafeFollowUpRetry ? nil : UUID(),
                primarySipDraftID: UUID()
            )
            draft = SipDraft.additionalSip(in: &visit, cafe: cafe, ownerUserID: owner)
            draft.visibility = .private
            draft.contextScore = 3
        case .reviewAttached, .reviewAttachedFriends, .reviewAttachedRetry:
            let versionID = UUID()
            let audience: VisitVisibility = phase == .reviewAttachedFriends ? .friends : .everyone
            // A Home attachment carries its own approval. A restored pending
            // record can have this approval without the original picker state.
            var launch = SipComposerLaunchContext(source: .centralAdd)
            launch.homeAttemptID = UUID()
            launch.homeRecipeAttachments = [
                HomeRecipePostAttachment(
                    versionID: versionID, audience: audience.v3DatabaseValue, acknowledgesSharing: true
                )
            ]
            if phase != .reviewAttachedRetry {
                launch.sourceRecipeIdentityID = UUID()
                launch.homeRecipeVersionID = versionID
                launch.homeRecipeAttachmentMode = .fullDetails
            }
            draft = SipDraft(launchContext: launch, context: .home, locationName: "Home", visibility: audience)
            draft.brewDetails.recipeName = "Morning maple"
            draft.brewDetails.sourceRecipeVersion = "v2"
            draft.brewDetails.doseGrams = 18
            draft.brewMethod = "Espresso"
            if phase == .reviewAttachedRetry { draft.uploadState = .failed }
        case .reviewRecipe, .reviewPurchased:
            draft = SipDraft(context: .recipe, locationName: "On the counter", visibility: .friends)
            draft.recipePublication = SipRecipePublicationContract(
                visibility: .everyone,
                sourceKind: phase == .reviewRecipe ? .original : .purchased,
                redistributionAllowed: false,
                sourceRecipeVersionID: nil,
                acknowledgesPublicReuse: false
            )
        default:
            let audience: VisitVisibility = switch phase {
            case .noticePrivate, .finishingPrivate: .private
            case .noticeEveryone: .everyone
            default: .friends
            }
            draft = SipDraft(
                context: .cafe, cafe: cafe, locationName: "Mugshot Test Cafe",
                visibility: audience, contextScore: 3
            )
            if phase == .reviewPeople {
                draft.taggedCompanions = ["June", "Martin", "Camille Rosenberg", "Hal"].map { name in
                    SipCompanion(
                        userID: UUID(), displayName: name,
                        username: name.replacingOccurrences(of: " ", with: "").lowercased(), avatarURL: nil
                    )
                }
                draft.ratingCriteria = [.init(name: "Silky milk and maple sweetness", score: 4, sortOrder: 0)]
                draft.contextRatingCriteria = [.init(name: "Quiet seats by the window", score: 3, sortOrder: 0)]
            }
        }
        draft.drinkName = "Maple cortado"
        draft.socialCaption = "Rain at the window. Just enough maple."
        draft.overallScore = 3
        if phase == .reviewPeople {
            draft.synchronizeOverallScoreWithCriteria()
            draft.synchronizeContextScoreWithCriteria()
        }
        draft.photoFallback = .mugsyMissedPhoto
        _sample = State(initialValue: draft)
    }

    private var cafeVisit: CafeVisitAudienceDisclosure? {
        CafeVisitAudienceDisclosure(draft: sample, signedInID: sample.ownerUserID)
    }

    var body: some View {
        LogASipV3PublishSurface(
            draft: $sample,
            photoImages: .constant([]),
            isSaving: phase == .saving || phase == .finishing || phase == .finishingPrivate,
            checkingAudience: phase == .checking || phase == .noticeSaving,
            publicationConfirmed: phase == .finishing || phase == .finishingPrivate,
            cafeVisit: cafeVisit,
            isRecoveryLocked: [
                .repair, .finishing, .finishingPrivate, .cafeFollowUpRetry, .saving, .reviewAttachedRetry
            ].contains(phase),
            statusMessage: phase == .repair ? "A saved photo is missing." : nil,
            onAddPhoto: {}, onRemovePhoto: { _ in }, onOrganizePhotos: {}, onChooseCafe: {},
            onTagPeople: { showsTags = true }, onRepairProtectedSave: phase == .repair ? {} : nil,
            onDiscardProtectedSave: phase == .repair ? {} : nil,
            onPublish: {
                if phase == .reviewAttachedFriends { showsNotice = true }
            }
        )
        // The isolated preview has no navigation bar above its scroll view.
        .clipped()
        .background(Color.creamWhite.ignoresSafeArea())
        .onAppear {
            showsNotice = [.noticePrivate, .noticeFriends, .noticeEveryone, .noticeSaving, .cafeFollowUpNotice]
                .contains(phase)
        }
        .sheet(isPresented: $showsTags) {
            SipCompanionPicker(mode: .tag, selected: sample.taggedCompanions ?? []) { companions in
                sample.taggedCompanions = companions
                sample.companions = companions.map(\.displayName)
            }
            .modifier(MugshotDebugDynamicTypeModifier())
        }
        .sheet(isPresented: $showsNotice) {
            SipPublicationNotice(
                audience: sample.visibility,
                cafeVisit: cafeVisit,
                instructions: HomeRecipeAttachmentDisclosure(sample.launchContext.homeRecipeAttachments),
                noticeProfileEnabled: phase != .noticeFriends,
                checkingPublicationPolicy: phase == .noticeSaving,
                errorMessage: noticeError,
                acknowledgePublication: { noticeError = "Couldn’t confirm your sharing preference. Please try again." },
                onBack: { showsNotice = false }
            )
            .modifier(MugshotDebugDynamicTypeModifier())
        }
    }
}
#endif

private struct LogASipV3PublishSurface: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var draft: SipDraft
    @Binding var photoImages: [UIImage]

    let isSaving: Bool
    let checkingAudience: Bool
    let publicationConfirmed: Bool
    let cafeVisit: CafeVisitAudienceDisclosure?
    let isRecoveryLocked: Bool
    let statusMessage: String?
    let onAddPhoto: () -> Void
    let onRemovePhoto: (Int) -> Void
    let onOrganizePhotos: () -> Void
    let onChooseCafe: () -> Void
    let onTagPeople: () -> Void
    let onRepairProtectedSave: (() -> Void)?
    let onDiscardProtectedSave: (() -> Void)?
    let onPublish: () -> Void

    @State private var previewIndex = 0
    @State private var presentedEditSheet: LogASipV3PublishEditSheet?
    @State private var editDetent: PresentationDetent = .large
    @State private var chooseCafeOnDismiss = false
    @State private var customCriterionTarget: LogASipV3CriterionTarget?
    @State private var customCriterionName = ""
    @State private var recipeConsent: HomeLinkedRecipeSheet?

    private var isHome: Bool { draft.context == .home || draft.context == .recipe }
    private var hasRequiredContextScore: Bool {
        draft.context != .cafe || (draft.contextScore ?? 0) >= 1
    }

    private var privateHome: Bool { draft.isLibraryHome && draft.visibility == .private }

    private var isReadyToPublish: Bool {
        if privateHome { return draft.drinkName.remoteTrimmedNonEmpty != nil && !captionIsOverLimit }
        return draft.drinkName.remoteTrimmedNonEmpty != nil
            && SipCaptionPolicy.validationError(for: draft.socialCaption) == nil
            && draft.overallScore > 0
            && hasRequiredContextScore
            && (!photoImages.isEmpty || draft.photoFallback == .mugsyMissedPhoto)
            && draft.recipePublicationRequirement == .ready
            && recipeAttachmentReady
    }

    private var selectedRecipeReference: HomeRecipeReference? {
        guard let recipeID = draft.launchContext.sourceRecipeIdentityID,
              let versionID = draft.launchContext.homeRecipeVersionID else { return nil }
        return HomeRecipeReference(recipeID: recipeID, versionID: versionID)
    }

    private var recipeAttachmentMode: HomeRecipeAttachmentMode {
        draft.launchContext.homeRecipeAttachmentMode ?? .nameOnly
    }

    private var instructions: HomeRecipeAttachmentDisclosure? {
        HomeRecipeAttachmentDisclosure(draft.launchContext.homeRecipeAttachments)
    }

    private var recipeAttachmentReady: Bool {
        guard isHome, recipeAttachmentMode == .fullDetails,
              let versionID = selectedRecipeReference?.versionID else { return true }
        return (draft.launchContext.homeRecipeAttachments ?? []).contains { $0.versionID == versionID }
    }

    private var contextScoreForBlend: Double? {
        if isHome { return nil }
        guard let contextScore = draft.contextScore, contextScore > 0 else { return nil }
        return contextScore
    }

    private var mugshotScore: Double {
        LogASipV3ScoreMath.mugshotScore(
            sipScore: draft.overallScore,
            contextScore: contextScoreForBlend
        )
    }

    var body: some View {
        LogASipV3ScrollableSurface(
            actionTitle: publishTitle,
            actionSubtitle: publishSubtitle,
            actionDisclosure: hasRawNote && publishSubtitle.isEmpty
                ? "Raw note · \(draft.rawNoteVisibility.rawValue)" : nil,
            actionIcon: cafeVisit != nil ? "cup.and.saucer" : draft.visibility == .private ? "lock" : "arrow.up.circle",
            actionEnabled: isReadyToPublish && !isSaving && !checkingAudience && onDiscardProtectedSave == nil,
            showsProgress: isSaving || checkingAudience,
            statusMessage: isSaving || checkingAudience ? nil : statusMessage,
            contentEnabled: !isRecoveryLocked,
            recoveryPrimaryTitle: onRepairProtectedSave == nil ? nil : "Replace photos",
            recoveryPrimaryAction: onRepairProtectedSave,
            recoverySecondaryTitle: onDiscardProtectedSave == nil
                ? nil
                : "Discard interrupted save",
            recoverySecondaryAction: onDiscardProtectedSave,
            action: onPublish
        ) {
            SipFlowTitle("Review Mugshot", identifier: isHome ? nil : "mugshot.screen.title.publish mugshot")

            LogASipV3PublishMediaCard(
                images: photoImages,
                posterPhotoIndex: draft.posterPhotoIndex,
                usesPlaceholder: draft.photoFallback == .mugsyMissedPhoto,
                photoOptional: privateHome,
                previewIndex: $previewIndex,
                drinkName: draft.drinkName,
                contextName: draft.contextDisplayNameV3,
                sipRating: draft.overallScore,
                contextRating: contextScoreForBlend,
                onAddPhoto: onAddPhoto,
                onOrganizePhotos: onOrganizePhotos,
                onRemovePhoto: onRemovePhoto,
                onEdit: {
                    editDetent = textSize.isAccessibilitySize ? .large : .medium
                    presentedEditSheet = .identity
                }
            )
            .padding(.horizontal, DesignSystem.Space.md)

            VStack(alignment: .leading, spacing: 8) {
                let captionLayout = textSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                captionLayout {
                    Text("Caption").font(.headline)
                    Text(privateHome ? "Optional" : "Required").font(.footnote).foregroundStyle(Color.roastBrown)
                    if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                    Text("\(captionCharacterCount.formatted()) / \(SipCaptionPolicy.maximumLength.formatted())")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(captionIsOverLimit ? Color.red : Color.roastBrown)
                }
                TextField("What do you want to remember?", text: $draft.socialCaption, axis: .vertical)
                    .mugshotInput()
                    .font(.body)
                    .accessibilityLabel(privateHome ? "Caption, optional" : "Caption, required")
                    .lineLimit(2...4)
                    .padding(14)
                    .background(Color.foamWhite)
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous)
                            .stroke(
                                captionIsOverLimit ? Color.red : Color.mugshotLine,
                                lineWidth: captionIsOverLimit ? 1.5 : 1
                            )
                    )
                    .accessibilityIdentifier("logASipV3.caption")
            }
            .padding(.horizontal, DesignSystem.Space.md)

            VStack(spacing: 0) {
                LogASipV3VisibilitySelector(
                    title: "Audience",
                    detail: cafeVisit == nil
                        ? "Who can see your post, ratings and custom criteria"
                        : "Who can see your post, ratings and custom criteria. Notes can stay private.",
                    systemImage: "person.2.fill",
                    selection: $draft.visibility,
                    enabledOptions: isHome && !draft.isLibraryHome ? [.friends, .everyone] : VisitVisibility.allCases
                )

                Text(cafeVisit?.explanation ?? draft.visibility.postAudienceExplanation)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("logASipV3.audienceExplanation")
                    .padding(.bottom, 16)

                Divider()

                LogASipV3VisibilitySelector(
                    title: "Journal notes",
                    detail: privateHome ? "Only you can read your note." : isHome && !hasRawNote
                        ? "Your private make notes stay out of this post."
                        : hasRawNote ? rawNoteExplanation : "Only the same audience or a smaller one",
                    systemImage: "lock.doc.fill",
                    selection: $draft.rawNoteVisibility,
                    enabledOptions: VisitVisibility.allCases.filter {
                        $0.breadth <= draft.visibility.breadth
                    }
                )

                if draft.isLibraryHome {
                    RecipePostOptions(draft: $draft)
                } else if draft.includesRecipeBlueprint {
                    Divider()
                    LogASipV3RecipeSharingControls(draft: $draft, instructions: instructions)
                } else if let instructions, !draft.isLibraryHome {
                    HomeRecipeAttachmentNotice(disclosure: instructions)
                }

                LinkedOrderReview(draft: $draft)
                    .disabled(checkingAudience || isRecoveryLocked)

                // Keep a way to inspect or remove existing tags on a private cafe or setting.
                if draft.visibility != .private || (!privateHome && draft.taggedCompanions?.isEmpty == false) {
                    Divider()
                    LogASipV3PeopleStrip(
                        title: "Tag people",
                        emptyDetail: "Tags give credit. They don’t change ownership.",
                        populatedDetail: { "\($0) tagged" },
                        people: draft.taggedCompanions ?? [],
                        actionAccessibilityLabel: "Choose people to tag",
                        action: onTagPeople
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 3)
            .sipReviewCard()
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("logASipV3.publish.audienceControls")

            VStack(alignment: .leading, spacing: 8) {
                reviewSectionHeader(title: "Ratings & criteria") {
                    Button {
                        presentedEditSheet = .scores
                    } label: {
                        Text("Edit").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit scores and criteria")
                    .accessibilityIdentifier("logASipV3.publish.edit.scores")
                }
                SipReviewReceipt(
                    sip: draft.overallScore, context: contextScoreForBlend,
                    contextName: draft.context == .cafe ? "Cafe" : "Setting",
                    score: mugshotScore, sipCriteria: draft.ratingCriteria,
                    contextCriteria: draft.contextRatingCriteria,
                    edit: { presentedEditSheet = .scores }
                )
            }
            .padding(.horizontal, DesignSystem.Space.md)

            if hasRawNote {
                SipReviewNotes(
                    drink: draft.privateNotes, place: draft.contextNotes,
                    contextTitle: draft.context == .cafe ? "Cafe" : "Setting",
                    audience: draft.rawNoteVisibility
                )
                .padding(.horizontal, 16)
            }

            if isHome && !draft.isLibraryHome, draft.brewDetails.hasStructuredData {
                LogASipV3HomePublishSummary(draft: draft)
                    .padding(.horizontal, DesignSystem.Space.md)

                if selectedRecipeReference != nil {
                    LogASipV3HomeRecipeAttachmentControls(
                        mode: Binding(
                            get: { recipeAttachmentMode },
                            set: { selectRecipeAttachmentMode($0) }
                        ),
                        isConfirmed: recipeAttachmentReady,
                        instructions: instructions
                    )
                    .padding(.horizontal, DesignSystem.Space.md)
                }
            }
        }
        .onAppear {
            previewIndex = min(
                max(draft.posterPhotoIndex, 0),
                max(photoImages.count - 1, 0)
            )
        }
        .onChange(of: photoImages.count) { _, count in
            previewIndex = min(max(previewIndex, 0), max(count - 1, 0))
        }
        .onChange(of: draft.posterPhotoIndex) { _, poster in
            if photoImages.indices.contains(poster) { previewIndex = poster }
        }
        .onChange(of: draft.visibility) { _, _ in
            draft.launchContext.homeRecipeAttachments = []
            draft.approvedRecipe = nil
            if recipeAttachmentMode == .fullDetails {
                draft.launchContext.homeRecipeAttachmentMode = .nameOnly
            }
        }
        .sheet(item: $presentedEditSheet, onDismiss: {
            editDetent = .large
            if chooseCafeOnDismiss {
                chooseCafeOnDismiss = false
                onChooseCafe()
            }
        }) { sheet in
            publishEditSheet(sheet)
                .modifier(MugshotDebugDynamicTypeModifier())
                .presentationDetents([.medium, .large], selection: $editDetent)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $recipeConsent) { selected in
            HomeRecipeSharingConsent(
                reference: selected.reference,
                audience: draft.visibility,
                ownerID: draft.ownerUserID
            ) { attachment in
                draft.launchContext.homeRecipeAttachments = [attachment]
                draft.launchContext.homeRecipeAttachmentMode = .fullDetails
                recipeConsent = nil
            }
        }
    }

    private var captionCharacterCount: Int {
        SipCaptionPolicy.characterCount(draft.socialCaption)
    }

    private func selectRecipeAttachmentMode(_ mode: HomeRecipeAttachmentMode) {
        draft.launchContext.homeRecipeAttachmentMode = mode
        switch mode {
        case .fullDetails:
            guard let selectedRecipeReference else { return }
            draft.launchContext.homeRecipeAttachments = []
            recipeConsent = HomeLinkedRecipeSheet(reference: selectedRecipeReference)
        case .nameOnly, .doNotAttach:
            draft.launchContext.homeRecipeAttachments = []
        }
    }

    private var sipScoreBinding: Binding<Double> {
        Binding(
            get: { draft.overallScore },
            set: { draft.setManualOverallScore($0) }
        )
    }

    private var contextScoreBinding: Binding<Double> {
        Binding(
            get: { draft.contextScore ?? 0 },
            set: { draft.setManualContextScore($0, minimum: draft.context == .cafe ? 1 : 0.5) }
        )
    }

    private var customCriterionAlertPresented: Binding<Bool> {
        Binding(
            get: { customCriterionTarget != nil },
            set: { if !$0 { clearCustomCriterion() } }
        )
    }

    private func reviewSectionHeader<Action: View>(
        title: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: DesignSystem.Space.sm))
        return layout {
            Text(title)
                .font(.system(.title2, design: .serif))
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            action()
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.mugshotSageText)
                .fixedSize()
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    private func publishEditSheet(_ sheet: LogASipV3PublishEditSheet) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch sheet {
                    case .identity:
                        identityEditor
                    case .scores:
                        scoresEditor
                    }
                }
                .padding(16)
            }
            .background(Color.creamWhite)
            .navigationTitle(sheet.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.creamWhite, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button {
                        presentedEditSheet = nil
                    } label: {
                        Text("Done").fontWeight(.bold).frame(minHeight: 48)
                    }
                }
            }
            .alert("Add criterion", isPresented: customCriterionAlertPresented) {
                TextField("Criterion name", text: $customCriterionName)
                    .mugshotInput()
                Button("Cancel", role: .cancel) { clearCustomCriterion() }
                Button("Add") { addCustomCriterion() }
                    .disabled(customCriterionName.remoteTrimmedNonEmpty == nil)
            } message: {
                Text("Give this part of the sip a short, memorable name.")
            }
        }
    }

    private var identityEditor: some View {
        VStack(alignment: .leading, spacing: 16) {
            LogASipV3LabeledField(
                title: "Drink name",
                placeholder: "What are you sipping?",
                text: $draft.drinkName,
                systemImage: "cup.and.saucer.fill"
            )

            if draft.context == .cafe {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Cafe", systemImage: "mappin.and.ellipse")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.roastBrown)
                    Text(draft.cafe?.consumerDisplayName ?? draft.contextDisplayNameV3)
                        .font(.headline)
                        .foregroundStyle(Color.espressoBrown)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        chooseCafeOnDismiss = true
                        presentedEditSheet = nil
                    } label: {
                        Text("Choose a different cafe").frame(minHeight: 24)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            } else {
                LogASipV3LabeledField(
                    title: "Location",
                    placeholder: draft.context.locationFallback,
                    text: $draft.locationName,
                    systemImage: draft.context.systemImage
                )
            }
        }
    }

    private var scoresEditor: some View {
        VStack(alignment: .leading, spacing: 18) {
            LogASipV3ScoreBlock(
                title: "Sip score",
                subtitle: "How it worked for you",
                score: sipScoreBinding,
                accessibilityLabel: "Sip score",
                isDerived: draft.isOverallScoreDerivedFromCriteria
            )

            LogASipV3CriteriaEditor(
                title: "Sip criteria",
                subtitle: "Edit anything that shaped the sip",
                suggestionLabel: "Suggested for this drink",
                criteria: $draft.ratingCriteria,
                suggestions: LogASipV3CriterionSuggestion.sip(for: draft),
                accessibilityScope: "publish-sip",
                canUseLastSetup: false,
                onUseLastSetup: {},
                onAddOwn: { beginCustomCriterion(.sip) }
            )
            .onChange(of: draft.ratingCriteria) { _, _ in
                draft.synchronizeOverallScoreWithCriteria()
            }

            if !isHome {
                Divider().overlay(Color.mugshotLine)

                LogASipV3ScoreBlock(
                    title: draft.context == .cafe ? "Cafe score" : "Setting score",
                    subtitle: "How the setting shaped the memory",
                    score: contextScoreBinding,
                    accessibilityLabel: draft.context == .cafe ? "Cafe score" : "Setting score",
                    minimumScore: draft.context == .cafe ? 1 : 0.5,
                    isDerived: draft.isContextScoreDerivedFromCriteria
                )

                LogASipV3CriteriaEditor(
                    title: draft.context == .cafe ? "Cafe criteria" : "Setting criteria",
                    subtitle: "Edit anything that shaped the setting",
                    suggestionLabel: draft.context == .cafe ? "Suggested for this cafe" : "Suggested for this setting",
                    criteria: $draft.contextRatingCriteria,
                    suggestions: draft.context == .cafe
                        ? LogASipV3CriterionSuggestion.cafe
                        : LogASipV3CriterionSuggestion.elsewhere,
                    accessibilityScope: "publish-context",
                    canUseLastSetup: false,
                    onUseLastSetup: {},
                    onAddOwn: { beginCustomCriterion(.context) }
                )
                .onChange(of: draft.contextRatingCriteria) { _, _ in
                    draft.synchronizeContextScoreWithCriteria()
                }
            }
        }
    }

    private func beginCustomCriterion(_ target: LogASipV3CriterionTarget) {
        customCriterionTarget = target
        customCriterionName = ""
    }

    private func addCustomCriterion() {
        guard let target = customCriterionTarget,
              let name = customCriterionName.remoteTrimmedNonEmpty else { return }
        let existing = target == .sip ? draft.ratingCriteria : draft.contextRatingCriteria
        guard !existing.contains(where: {
            $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) else {
            clearCustomCriterion()
            return
        }
        let criterion = SipRatingCriterionSnapshot(
            name: name,
            weight: 1,
            sortOrder: existing.count,
            isPinned: false
        )
        if target == .sip {
            draft.ratingCriteria.append(criterion)
        } else {
            draft.contextRatingCriteria.append(criterion)
        }
        clearCustomCriterion()
    }

    private func clearCustomCriterion() {
        customCriterionTarget = nil
        customCriterionName = ""
    }

    private var captionIsOverLimit: Bool {
        captionCharacterCount > SipCaptionPolicy.maximumLength
    }

    private var hasRawNote: Bool {
        draft.privateNotes.remoteTrimmedNonEmpty != nil || draft.contextNotes.remoteTrimmedNonEmpty != nil
    }

    private var rawNoteExplanation: String {
        let notes: String = switch draft.context {
        case .cafe: "sip and cafe notes"
        case .elsewhere: "sip and setting notes"
        case .home, .recipe: "notes on this post"
        }
        switch draft.rawNoteVisibility {
        case .private: return "Only you can read your \(notes)."
        case .friends: return "Only friends who can see this sip can read your \(notes)."
        case .everyone: return "Anyone who can see this sip can read your \(notes)."
        }
    }

    private var publishTitle: String {
        let audience = draft.visibility.rawValue
        if checkingAudience { return "Checking sharing…" }
        if privateHome && !isRecoveryLocked { return isSaving ? "Saving…" : "Save to Journal" }
        if cafeVisit != nil {
            if isSaving { return publicationConfirmed ? "Finishing save…" : "Adding to cafe visit…" }
            if publicationConfirmed { return "Finish save" }
            return draft.uploadState == .failed || isRecoveryLocked ? "Retry cafe sip" : "Add to cafe visit"
        }
        if isSaving { return publicationConfirmed ? "Finishing save…" : "Saving · \(audience)…" }
        if publicationConfirmed { return "Finish save · \(audience)" }
        if draft.uploadState == .failed || isRecoveryLocked { return "Retry · \(audience)" }
        return draft.visibility == .private ? "Save · Private" : "Publish · \(audience)"
    }

    private var publishSubtitle: String {
        if isReadyToPublish && !isSaving && !checkingAudience && !isRecoveryLocked &&
            !publicationConfirmed && cafeVisit == nil && instructions == nil &&
            !draft.includesRecipeBlueprint && draft.uploadState != .failed {
            return ""
        }
        if let instructions {
            return publishGuidance + "\n" + instructions.summary
        }
        return publishGuidance
    }

    private var publishGuidance: String {
        if checkingAudience { return "Checking your sharing preferences." }
        if let cafeVisit, publicationConfirmed {
            return "Save confirmed. \(cafeVisit.reminder)"
        }
        if let cafeVisit, (isSaving || isRecoveryLocked) && onDiscardProtectedSave == nil {
            return cafeVisit.reminder
        }
        if publicationConfirmed {
            return draft.visibility == .private
                ? "Saved privately. Finish the remaining steps on this device."
                : "Save confirmed. Sharing may still need to finish."
        }
        if isSaving { return "Your draft stays protected while you wait." }
        if onDiscardProtectedSave != nil { return "Review the interrupted save before continuing." }
        if isRecoveryLocked { return "Retry continues the same save with its original details." }
        if privateHome {
            if draft.drinkName.recipeTrim.isEmpty { return "Enter a drink name." }
            if captionIsOverLimit { return "Shorten the caption to save." }
            return "Only you can see this sip."
        }
        switch draft.recipePublicationRequirement {
        case .ready:
            break
        case .needsImmutableSource:
            return "Reconnect this adaptation to its exact source recipe."
        case .sourceCannotBePublic:
            return "This source cannot share recipe instructions with Everyone."
        case .needsRedistributionPermission:
            return "Confirm that this recipe may be saved and adapted."
        case .needsPublicReuseAcknowledgment:
            return "Acknowledge public recipe reuse before publishing."
        }
        if draft.drinkName.remoteTrimmedNonEmpty == nil { return "Enter a drink name." }
        if photoImages.isEmpty && draft.photoFallback != .mugsyMissedPhoto {
            return "Add a photo or go back to choose Mugsy."
        }
        if let error = SipCaptionPolicy.validationError(for: draft.socialCaption) {
            return error.localizedDescription
        }
        if draft.overallScore <= 0 { return "Choose a sip score." }
        if !hasRequiredContextScore { return "Choose a cafe score." }
        if !recipeAttachmentReady { return "Review the recipe details before sharing." }
        let message: String
        if let cafeVisit {
            message = cafeVisit.reminder
        } else if draft.uploadState == .failed {
            message = "Continue the same save with this draft."
        } else {
            message = switch draft.visibility {
            case .private: "Only you can see this sip."
            case .friends: "Friends Feed and eligible public profiles."
            case .everyone: "Anyone can see this sip."
            }
        }
        var lines = [message]
        if hasRawNote { lines.append("Raw note · \(draft.rawNoteVisibility.rawValue)") }
        if draft.includesRecipeBlueprint,
           draft.launchContext.homeAttemptID == nil || recipeAttachmentMode == .fullDetails {
            let label = instructions == nil ? "Recipe" : "Post recipe"
            lines.append("\(label) · \(draft.recipePublication.visibility.rawValue)")
        }
        return lines.joined(separator: "\n")
    }
}

private enum LogASipV3PublishEditSheet: String, Identifiable {
    case identity
    case scores

    var id: String { rawValue }

    var title: String {
        switch self {
        case .identity: "Edit Mugshot details"
        case .scores: "Edit scores & criteria"
        }
    }
}

private struct LogASipV3HomePublishSummary: View {
    let draft: SipDraft

    private var method: HomeBrewMethod {
        HomeBrewMethod(storedValue: draft.brewMethod)
    }

    private var summary: String {
        [
            draft.brewDetails.coffeeBag?.displayName,
            draft.brewDetails.extractionSummary,
            draft.brewDetails.equipmentDisplayName ?? draft.equipment.remoteTrimmedNonEmpty
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if !textSize.isAccessibilitySize {
                HomeMethodIconView(method: method, size: 28)
                    .frame(width: 38, height: 38)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text([
                    draft.context == .recipe ? "Saved recipe" : "Home",
                    draft.brewMethod.remoteTrimmedNonEmpty.map { _ in method.title },
                    draft.homeSourceRecipeVersion.map { "Recipe \($0)" }
                ].compactMap { $0 }.joined(separator: " · "))
                .font(.headline)
                if !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
                if draft.context == .recipe {
                    Label(
                        "Recipe audience · \(draft.recipePublication.visibility.rawValue)",
                        systemImage: draft.recipePublication.visibility == .private ? "lock.fill" : "book.pages"
                    )
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.roastBrown)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("logASipV3.home.publishSummary")
    }
}

private struct LogASipV3HomeRecipeAttachmentControls: View {
    @Binding var mode: HomeRecipeAttachmentMode
    let isConfirmed: Bool
    let instructions: HomeRecipeAttachmentDisclosure?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recipe attachment").font(.headline).accessibilityAddTraits(.isHeader)
            Picker("Recipe attachment", selection: $mode) {
                ForEach(HomeRecipeAttachmentMode.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.menu)
            .tint(Color.mugshotSageText)
            .frame(minHeight: 44)

            if mode == .fullDetails {
                Label(
                    isConfirmed
                        ? instructions?.summary ?? "Check access to this version"
                        : "Confirm the proposed recipe audience to continue",
                    systemImage: isConfirmed ? "checkmark.shield.fill" : "lock.trianglebadge.exclamationmark"
                )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isConfirmed ? Color.mugshotSageText : Color.roastBrown)
            } else if mode == .nameOnly {
                Text("Only the recipe name can appear. Access to the original instructions stays the same.")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
            } else {
                Text("The post keeps the sip and method summary without identifying the recipe.")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
            }

            Text("Linked component instructions are never shared automatically.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.roastBrown)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Passport completion

struct LogASipV3PassportSummary {
    var shareContextRating: Bool? = nil
    let visitID: UUID
    let visibility: VisitVisibility
    let isOwner: Bool
    let isRemote: Bool
    let displayName: String
    let authorUsername: String?
    let drinkName: String
    let contextName: String
    let locationDetail: String?
    let createdAt: Date
    let sipScore: Double
    let contextScore: Double?
    let mugshotScore: Double
    let identityTitle: String
    let identityDetail: String
    let memoryCount: Int
    let criteria: [String]
    let evidence: [LogASipV3PassportEvidence]
    let publicCaption: String?
    let photoImages: [UIImage]
    let coverImage: UIImage?

    init(
        visitID: UUID,
        visibility: VisitVisibility,
        isOwner: Bool,
        isRemote: Bool,
        displayName: String,
        authorUsername: String? = nil,
        drinkName: String,
        contextName: String,
        locationDetail: String? = nil,
        createdAt: Date,
        sipScore: Double,
        contextScore: Double?,
        mugshotScore: Double,
        identityTitle: String,
        identityDetail: String,
        memoryCount: Int,
        criteria: [String],
        evidence: [LogASipV3PassportEvidence],
        publicCaption: String?,
        photoImages: [UIImage],
        coverImage: UIImage?,
        shareContextRating: Bool? = nil
    ) {
        self.shareContextRating = shareContextRating
        self.visitID = visitID
        self.visibility = visibility
        self.isOwner = isOwner
        self.isRemote = isRemote
        self.displayName = displayName
        self.authorUsername = authorUsername
        self.drinkName = drinkName
        self.contextName = contextName
        self.locationDetail = locationDetail
        self.createdAt = createdAt
        self.sipScore = sipScore
        self.contextScore = contextScore
        self.mugshotScore = mugshotScore
        self.identityTitle = identityTitle
        self.identityDetail = identityDetail
        self.memoryCount = memoryCount
        self.criteria = criteria
        self.evidence = evidence
        self.publicCaption = publicCaption
        self.photoImages = photoImages
        self.coverImage = coverImage
    }
}

struct LogASipV3PassportEvidence: Identifiable {
    let id: String
    let title: String
    let detail: String
    let systemImage: String

    init(id: String, title: String, detail: String, systemImage: String) {
        self.id = id
        self.title = title
        self.detail = detail
        self.systemImage = systemImage
    }
}

struct LogASipV3PassportCompletionView: View {
    let summary: LogASipV3PassportSummary
    let isOpeningMugshot: Bool
    let statusMessage: String?
    let onViewMugshot: () -> Void
    let onFinish: () -> Void
    let onStartAnother: (() -> Void)?

    var body: some View {
        ScrollView {
            ZStack(alignment: .top) {
                Image("V3TastePassportBackdrop")
                    .resizable()
                    .scaledToFill()
                    .frame(height: 340)
                    .clipped()
                    .opacity(0.30)
                    .mask(
                        LinearGradient(
                            colors: [.black, .black.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignSystem.Space.md) {
                    MugshotScreenHeader(
                        "Taste Passport",
                        subtitle: "Built gently from memories you choose to keep"
                    )

                    completionHero
                    identityCard

                    if !summary.evidence.isEmpty {
                        evidenceCard
                    }

                    if !summary.criteria.isEmpty {
                        criteriaCard
                    }

                    Button(action: onFinish) {
                        Text("Done")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    if let onStartAnother {
                        Button(action: onStartAnother) {
                            Label("Pour another one", systemImage: "plus.circle")
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.mugshotSage)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DesignSystem.Space.md)
                .padding(.bottom, 120)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            LogASipV3BottomAction(
                title: isOpeningMugshot ? "Opening Mugshot…" : "View my Mugshot",
                subtitle: "Published and safely in your journal.",
                systemImage: "checkmark.seal.fill",
                isEnabled: !isOpeningMugshot,
                showsProgress: isOpeningMugshot,
                statusMessage: statusMessage,
                action: onViewMugshot
            )
        }
        .accessibilityIdentifier("logASipV3.passport")
    }

    private var completionHero: some View {
        VStack(spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                if let coverImage = summary.coverImage {
                    Image(uiImage: coverImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 92, height: 112)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                } else {
                    MugsyAnimatedView(
                        configuration: MugsyModelConfiguration(
                            expression: .delighted,
                            prop: .journalNotebook,
                            pose: .leaningRight
                        ),
                        action: .celebrating,
                        tapBehavior: .playfulCycle
                    )
                    .frame(width: 108, height: 118)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Label("Mugshot published", systemImage: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.mugshotSage)
                    Text(summary.drinkName)
                        .mugshotDisplay(size: 25)
                        .lineLimit(2)
                    Text("\(summary.contextName) · \(summary.createdAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.tertiaryText)
                }
                Spacer(minLength: 0)
            }

            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("MUGSHOT")
                        .font(.system(size: 10, weight: .heavy))
                        .tracking(1.2)
                        .foregroundStyle(Color.mugshotSage)
                    Text(summary.mugshotScore, format: .number.precision(.fractionLength(1)))
                        .mugshotDisplay(size: 48)
                        .monospacedDigit()
                }
                Spacer()
                LogASipV3MiniScore(label: "Sip", score: summary.sipScore, icon: "cup.and.saucer.fill")
                if let contextScore = summary.contextScore {
                    LogASipV3MiniScore(
                        label: completionContextLabel,
                        score: contextScore,
                        icon: completionContextLabel == "Cafe"
                            ? "storefront.fill"
                            : "mappin.and.ellipse"
                    )
                }
            }
        }
        .padding(18)
        .background(Color.foamWhite.opacity(0.94))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard, style: .continuous)
                .stroke(Color.mugshotMint.opacity(0.8), lineWidth: 1.5)
        )
        .shadow(color: DesignSystem.cardShadow.color, radius: 18, y: 8)
    }

    private var completionContextLabel: String {
        let scoreEvidence = summary.evidence.first { $0.id == "score-evidence" }?.detail
        return scoreEvidence?.localizedCaseInsensitiveContains(" and Cafe ") == true
            ? "Cafe"
            : "Setting"
    }

    private var identityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Your taste identity", systemImage: "book.closed.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.mugshotSage)
                Spacer()
                Text(summary.memoryCount > 0 ? MugshotCount.memories(summary.memoryCount) : "Still learning")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.mugshotSage)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.mugshotMint.opacity(0.30), in: Capsule())
            }
            Text(summary.identityTitle)
                .mugshotDisplay(size: 29)
            Text(summary.identityDetail)
                .font(.system(size: 13))
                .foregroundStyle(Color.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .cardStyle(radius: DesignSystem.Radius.card, shadow: DesignSystem.subtleShadow)
    }

    private var evidenceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            LogASipV3SectionHeader(
                title: "Evidence from your journal",
                subtitle: "Patterns, not verdicts"
            )
            ForEach(summary.evidence) { evidence in
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: evidence.systemImage)
                        .foregroundStyle(Color.mugshotSage)
                        .frame(width: 28, height: 28)
                        .background(Color.mugshotMint.opacity(0.25), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(evidence.title)
                            .font(.system(size: 13, weight: .bold))
                        Text(evidence.detail)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.secondaryText)
                    }
                    Spacer()
                }
            }
        }
        .padding(16)
        .cardStyle(radius: DesignSystem.Radius.card, shadow: DesignSystem.subtleShadow)
    }

    private var criteriaCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            LogASipV3SectionHeader(
                title: "Your criteria",
                subtitle: "The things you choose to notice"
            )
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 112), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(summary.criteria, id: \.self) { criterion in
                    Text(criterion)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.espressoBrown)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 36)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.sandBeige.opacity(0.62), in: Capsule())
                }
            }
        }
        .padding(16)
        .cardStyle(radius: DesignSystem.Radius.card, shadow: DesignSystem.subtleShadow)
    }
}

// MARK: - Shared production components

private struct LogASipV3ScrollableSurface<Content: View>: View {
    let actionTitle: String
    let actionSubtitle: String
    let actionDisclosure: String?
    let actionIcon: String
    let actionEnabled: Bool
    let showsProgress: Bool
    let statusMessage: String?
    let contentEnabled: Bool
    let recoveryPrimaryTitle: String?
    let recoveryPrimaryAction: (() -> Void)?
    let recoverySecondaryTitle: String?
    let recoverySecondaryAction: (() -> Void)?
    let action: () -> Void
    @ViewBuilder let content: Content

    init(
        actionTitle: String,
        actionSubtitle: String,
        actionDisclosure: String? = nil,
        actionIcon: String,
        actionEnabled: Bool = true,
        showsProgress: Bool = false,
        statusMessage: String? = nil,
        contentEnabled: Bool = true,
        recoveryPrimaryTitle: String? = nil,
        recoveryPrimaryAction: (() -> Void)? = nil,
        recoverySecondaryTitle: String? = nil,
        recoverySecondaryAction: (() -> Void)? = nil,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.actionTitle = actionTitle
        self.actionSubtitle = actionSubtitle
        self.actionDisclosure = actionDisclosure
        self.actionIcon = actionIcon
        self.actionEnabled = actionEnabled
        self.showsProgress = showsProgress
        self.statusMessage = statusMessage
        self.contentEnabled = contentEnabled
        self.recoveryPrimaryTitle = recoveryPrimaryTitle
        self.recoveryPrimaryAction = recoveryPrimaryAction
        self.recoverySecondaryTitle = recoverySecondaryTitle
        self.recoverySecondaryAction = recoverySecondaryAction
        self.action = action
        self.content = content()
    }

    @Environment(\.firstSipGuide) private var firstSipGuide
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let firstSipGuide { firstSipGuide }
                content
                    .disabled(!contentEnabled)
                if textSize.isAccessibilitySize {
                    actionBar
                }
            }
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier("logASipV3.scroll")
        .scrollDismissesKeyboard(.interactively)
        // Keep the whole field, including its border, above the pinned action.
        .safeAreaPadding(.bottom, DesignSystem.Space.lg)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize {
                actionBar
            }
        }
    }

    private var actionBar: some View {
        LogASipV3BottomAction(
            title: actionTitle,
            subtitle: actionSubtitle,
            systemImage: actionIcon,
            isEnabled: actionEnabled,
            showsProgress: showsProgress,
            statusMessage: statusMessage,
            recoveryPrimaryTitle: recoveryPrimaryTitle,
            recoveryPrimaryAction: recoveryPrimaryAction,
            recoverySecondaryTitle: recoverySecondaryTitle,
            recoverySecondaryAction: recoverySecondaryAction,
            disclosure: actionDisclosure,
            action: action
        )
    }
}

struct LogASipV3BottomAction: View {
    let title: String
    let subtitle: String
    let systemImage: String
    var isEnabled = true
    var showsProgress = false
    var statusMessage: String? = nil
    var recoveryPrimaryTitle: String? = nil
    var recoveryPrimaryAction: (() -> Void)? = nil
    var recoverySecondaryTitle: String? = nil
    var recoverySecondaryAction: (() -> Void)? = nil
    var disclosure: String? = nil
    var identifier = "logASipV3.primaryAction"
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    // A multi-audience label can otherwise turn almost the entire
    // viewport into one Publish target at large accessibility sizes.
    private var separatesAudiences: Bool {
        textSize.isAccessibilitySize && subtitle.contains("\n")
    }

    var body: some View {
        VStack(spacing: 8) {
            if let statusMessage = statusMessage?.remoteTrimmedNonEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "info.circle").accessibilityHidden(true)
                    Text(statusMessage)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.espressoBrown)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("logASipV3.saveStatus")
            }

            if recoveryPrimaryTitle != nil || recoverySecondaryTitle != nil {
                let group = textSize >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 12))
                group {
                    if let recoveryPrimaryTitle, let recoveryPrimaryAction {
                        Button(action: recoveryPrimaryAction) {
                            Text(recoveryPrimaryTitle).frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .foregroundStyle(Color.mugshotSageText)
                    }
                    if let recoverySecondaryTitle, let recoverySecondaryAction {
                        Button(role: .destructive, action: recoverySecondaryAction) {
                            Text(recoverySecondaryTitle).frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }
                }
                .font(.subheadline.weight(.semibold))
            }

            if separatesAudiences {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Color.espressoBrown)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Read the audience once, with the action it describes.
                    .accessibilityHidden(true)
            }

            Button(action: action) {
                VStack(spacing: 2) {
                    Text(title).font(.headline)
                    if !subtitle.isEmpty && !separatesAudiences {
                        Text(subtitle)
                            .font(.caption)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, textSize.isAccessibilitySize && !showsProgress ? 12 : 42)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, minHeight: 51)
                .overlay(alignment: .trailing) {
                    if showsProgress {
                        ProgressView().tint(Color.mugshotSageText).padding(.trailing, 18)
                    } else if !textSize.isAccessibilitySize, !systemImage.isEmpty {
                        Image(systemName: systemImage)
                            .font(.headline)
                            .padding(.trailing, 19)
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(isEnabled ? Color.espressoBrown : Color.roastBrown)
                .background(isEnabled ? Color.mugshotMint : Color.sandBeige, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .accessibilityLabel(Text("\(title), \(disclosure ?? subtitle)"),
                                isEnabled: separatesAudiences || disclosure != nil)
            .accessibilityIdentifier(identifier)
        }
        .padding(7)
        .background(Color.foamWhite.opacity(0.65),
                    in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .mugshotGlassSurface(radius: 34)
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
    }
}

private struct LogASipV3SectionHeader: View {
    let title: String
    let subtitle: String?

    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(Color.espressoBrown)
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct LogASipV3LabeledField: View {
    let title: String
    let placeholder: String
    @Binding var text: String
    let systemImage: String
    var accessibilityIdentifier: String? = nil
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 13) {
                SipFlowTile(systemImage: systemImage)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.roastBrown)
                    TextField("", text: $text, prompt: Text(placeholder).font(.callout)
                        .foregroundColor(.tertiaryText))
                        .mugshotInput()
                        .mugshotDisplay(size: 21)
                        .focused($isFocused)
                        .textInputAutocapitalization(.sentences)
                        .accessibilityLabel(title)
                        .accessibilityHint(placeholder)
                        .accessibilityIdentifier(accessibilityIdentifier ?? "")
                }
                Image(systemName: "pencil")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)
            }
            .padding(13)
            .frame(minHeight: 77)
            .sipFlowCard()
            .contentShape(Rectangle())
            .onTapGesture { isFocused = true }
        }
    }
}

private struct LogASipV3PhotoStrip: View {
    let images: [UIImage]
    @Binding var posterPhotoIndex: Int
    @Binding var usesPlaceholder: Bool
    var isOptional = false
    let onRemovePhoto: (Int) -> Void
    let onAddPhoto: () -> Void
    let onOrganizePhotos: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize

    private var height: CGFloat { verticalSize == .compact ? 174 : images.count > 2 ? 211 : 230 }
    private let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text("Photos")
                    .mugshotDisplay(size: 25)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 15) {
                    if images.count > 1 {
                        Button(action: onOrganizePhotos) {
                            Label("Reorder", systemImage: "rectangle.2.swap")
                                .frame(minHeight: 44)
                        }
                    }
                    if !images.isEmpty && images.count < 10 || usesPlaceholder {
                        Button(action: onAddPhoto) {
                            Label("Add", systemImage: "plus").frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("logASipV3.photos.add")
                        .accessibilityLabel("Add photos")
                    }
                }
                .foregroundStyle(Color.mugshotSageText)
                .font(.subheadline.weight(.medium))
            }
            if images.isEmpty {
                if usesPlaceholder {
                    VStack(spacing: 8) {
                        mugsy(size: 132)
                        Text("Mugsy’s got you covered.").mugshotDisplay(size: 21)
                    }
                    .frame(maxWidth: .infinity, minHeight: 227)
                    .background(LinearGradient(colors: [.sandBeige, .mugshotMint.opacity(0.25)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
                } else {
                    photoButton(compact: false)
                }
                if isOptional && !usesPlaceholder {
                    helper("A photo is optional at home.")
                } else {
                    Button { usesPlaceholder.toggle() } label: {
                        HStack(spacing: 5) {
                            if !usesPlaceholder { mugsy(size: 48) }
                            Text(usesPlaceholder ? "Remove Mugsy" : "I missed the photo")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("logASipV3.photoFallback.missed")
                    .accessibilityValue(usesPlaceholder ? "Mugsy will stand in for the photo" : "")
                    .accessibilityHint(usesPlaceholder ? "Deselect to require a photo again" : "Use Mugsy for this sip")
                    .accessibilityAddTraits(usesPlaceholder ? .isSelected : [])
                }
            } else {
                if images.count > 2 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 10) {
                            ForEach(images.indices, id: \.self) { index in
                                thumbnail(index, width: 160)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.viewAligned)
                    .frame(height: height)
                } else {
                    GeometryReader { proxy in
                        let width = images.count == 1 ? proxy.size.width * 0.68 : (proxy.size.width - 10) / 2
                        HStack(spacing: 10) {
                            ForEach(images.indices, id: \.self) { index in
                                thumbnail(index, width: max(1, width))
                            }
                            if images.count == 1 { photoButton(compact: true) }
                        }
                    }
                    .frame(height: height)
                }
                helper(images.count == 1 ? "This photo will be your cover." : "Tap a photo to make it your cover.")
            }
        }
        .buttonStyle(.plain)
    }

    private func helper(_ title: String) -> some View {
        Text(title)
            .font(.footnote)
            .foregroundStyle(Color.roastBrown)
            .multilineTextAlignment(.center)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
    }

    private func mugsy(size: CGFloat) -> some View {
        Image(MugsyCatalogPose.cameraCompanion.assetName)
            .resizable().scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private func photoButton(compact: Bool) -> some View {
        Button(action: onAddPhoto) {
            VStack(spacing: 10) {
                Image(systemName: compact ? "camera" : "camera.fill")
                    .font(.system(size: compact ? 21 : 27))
                    .frame(width: compact ? 44 : 60, height: compact ? 44 : 60)
                    .background(Color.mugshotMint.opacity(0.22), in: Circle())
                Text("Add photos")
                    .font(compact ? .footnote.weight(.medium) : .callout.weight(.medium))
                if !compact {
                    Text("Choose up to 10 photos").font(.footnote).foregroundStyle(Color.roastBrown)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: compact ? height : 186)
            .foregroundStyle(Color.mugshotSageText)
            .background(Color.foamWhite, in: shape)
            .overlay(shape.strokeBorder(Color.mugshotLatte, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4])))
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(compact ? "logASipV3.photos.more" : "logASipV3.photos.add")
        .accessibilityLabel("Add photos")
        .accessibilityHint("Choose or take photos that carry this memory")
    }

    private func thumbnail(_ index: Int, width: CGFloat) -> some View {
        Button {
            posterPhotoIndex = index
            usesPlaceholder = false
            MugshotHaptic.softImpact.play()
        } label: {
            Image(uiImage: images[index])
                .resizable().scaledToFill()
                .frame(width: width, height: height)
                .clipShape(shape)
                .contentShape(shape)
                .overlay(alignment: .bottomLeading) {
                    if index == posterPhotoIndex {
                        Label("Cover", systemImage: "checkmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.espressoBrown)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color.mugshotMint, in: Capsule())
                            .padding(10)
                    }
                }
        }
        .accessibilityIdentifier("logASipV3.photos.thumbnail.\(index)")
        .accessibilityLabel("Photo \(index + 1)")
        .accessibilityValue(index == posterPhotoIndex ? "Cover" : "")
        .accessibilityHint("Makes this the cover photo")
        .overlay(alignment: .topTrailing) {
            Button(role: .destructive) { onRemovePhoto(index) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.foamWhite)
                    .frame(width: 28, height: 28)
                    .background(Color.espressoBrown.opacity(0.58), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("logASipV3.photos.remove.\(index)")
            .accessibilityLabel("Remove photo \(index + 1)")
        }
    }
}

private struct LogASipV3MemorySummary: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let image: UIImage?
    let title: String
    let subtitle: String
    var editIdentifier: String? = nil
    let onEdit: () -> Void

    var body: some View {
        Button(action: onEdit) { card }
            .buttonStyle(.plain)
            .multilineTextAlignment(.leading)
            .modifier(LogASipOptionalAccessibilityIdentifier(identifier: editIdentifier))
    }

    private var card: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.mugshotMint.opacity(0.24))
                }
            }
            .frame(width: 59, height: 62)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .mugshotDisplay(size: 21)
                    .fixedSize(horizontal: false, vertical: true)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Label("Edit", systemImage: "pencil")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.mugshotSageText)
                .fixedSize()
        }
        .padding(10)
        .padding(.trailing, 3)
        .sipFlowCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct LogASipOptionalAccessibilityIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

private struct LogASipV3JournalEditor: View {
    let title: String
    let prompt: String
    @Binding var text: String
    let privacyLabel: String
    var minimumHeight: CGFloat = 63

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).mugshotDisplay(size: 23).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("Optional")
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
            }

            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(prompt)
                        .font(.body)
                        .foregroundStyle(Color.roastBrown)
                        .accessibilityHidden(true)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $text)
                    .mugshotInput()
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: minimumHeight)
                    .padding(.horizontal, 1)
                    .background(Color.clear)
                    .accessibilityLabel(title)
                    .accessibilityHint(prompt)
                    .onChange(of: text) { _, updatedText in
                        guard updatedText.v3DatabaseCharacterCount
                                > V3VisitReflection.rawNoteCharacterLimit else {
                            return
                        }
                        text = updatedText.v3PrefixDatabaseCharacters(
                            V3VisitReflection.rawNoteCharacterLimit
                        )
                    }
            }
            .padding(10)
            .sipFlowCard(radius: 16)

            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)
                Text(privacyLabel)
                Spacer(minLength: 8)
                if text.v3DatabaseCharacterCount >= 9_000 {
                    Text("\(text.v3DatabaseCharacterCount.formatted()) / 10,000")
                        .monospacedDigit()
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.roastBrown)
        }
    }
}

private struct LogASipV3MugsyCoach: View {
    let prompts: [LogASipV3CoachPrompt]
    @Binding var index: Int
    let onExploreFlavors: (() -> Void)?

    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride

    private var prompt: LogASipV3CoachPrompt {
        guard !prompts.isEmpty else {
            return LogASipV3CoachPrompt(id: "fallback", prompt: "What stands out?", hint: "Start with the first honest detail.")
        }
        return prompts[min(max(index, 0), prompts.count - 1)]
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.base) {
                    if isExpanded { index = (index + 1) % max(1, prompts.count) }
                    isExpanded = true
                }
                MugshotHaptic.softImpact.play()
            } label: {
                HStack(spacing: 9) {
                    Image((onExploreFlavors == nil ? MugsyCatalogPose.journalKeeper : .tasteExplorer).assetName)
                        .resizable().scaledToFit().frame(width: 63, height: 63)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isExpanded ? prompt.prompt : "Need a nudge?")
                            .mugshotDisplay(size: 19)
                        Text(isExpanded ? "Try another question" : "Tap Mugsy for a question.")
                            .font(.footnote)
                            .foregroundStyle(Color.roastBrown)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: isExpanded ? "arrow.clockwise" : "chevron.right")
                        .foregroundStyle(Color.mugshotSageText)
                        .font(.subheadline.weight(.medium))
                }
                .padding(.leading, 8)
                .padding(.trailing, 16)
                .padding(.vertical, 6)
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(isExpanded ? "\(prompt.prompt) Try another question" : "Need a nudge from Mugsy")
            .accessibilityHint(isExpanded ? prompt.hint : "Tap Mugsy for a question")
            if isExpanded {
                HStack(spacing: 8) {
                    if let onExploreFlavors {
                        Button(action: onExploreFlavors) {
                            Label("Explore flavors", systemImage: "leaf.fill")
                                .frame(minHeight: 44)
                        }
                    }
                    Spacer()
                    Button {
                        withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.base) {
                            isExpanded = false
                        }
                    } label: {
                        Text("Hide").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel("Close Mugsy prompt")
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.mugshotSageText)
                .padding(.leading, 80)
                .padding(.trailing, 16)
            }
        }
        .buttonStyle(.plain)
        .background(Color.mugshotMint.opacity(0.24))
        .overlay(alignment: .top) { Divider() }
    }
}

private struct LogASipV3ScoreBlock: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    let subtitle: String
    @Binding var score: Double
    let accessibilityLabel: String
    var minimumScore = 0.5
    var isDerived = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.headline)
                Spacer(minLength: 0)
                Text(isDerived ? "From rated criteria" : subtitle)
                    .font(.footnote)
                    .foregroundStyle(Color.roastBrown)
                    .multilineTextAlignment(.trailing)
            }
            .padding(.leading, 8)
            let layout = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 2))
            layout {
                Group {
                    if isDerived {
                        LogASipV3DerivedStarRating(rating: score, label: accessibilityLabel)
                    } else {
                        LogASipV3HalfStarRating(rating: $score, label: accessibilityLabel, minimumScore: minimumScore)
                    }
                }
                .accessibilityIdentifier(accessibilityLabel == "Sip score" ? "logASipV3.sipScore" : "logASipV3.contextScore")
                if textSize < .xxLarge { Spacer(minLength: 2) }
                if score > 0 {
                    Text(score.formatted(.number.precision(.fractionLength(1))))
                        .mugshotDisplay(size: 36)
                        .foregroundStyle(Color.mugshotSageText)
                        .monospacedDigit()
                        .minimumScaleFactor(0.78)
                        .lineLimit(1)
                        .accessibilityLabel(String(format: "%.1f out of 5", score))
                } else {
                    Text("Unrated")
                        .font(.callout)
                        .foregroundStyle(Color.roastBrown)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                }
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 17)
        .padding(.top, 15)
        .padding(.bottom, 12)
    }
}

private struct LogASipV3DerivedStarRating: View {
    let rating: Double
    let label: String

    private let starSize: CGFloat = 33

    var body: some View {
        HStack(spacing: 16) {
            ForEach(0..<5, id: \.self) { index in
                let fill = min(max(rating - Double(index), 0), 1)
                ZStack(alignment: .leading) {
                    Image(systemName: "star")
                        .font(.system(size: starSize, weight: .regular))
                        .foregroundStyle(Color.roastBrown.opacity(0.68))
                    Image(systemName: "star.fill")
                        .font(.system(size: starSize, weight: .regular))
                        .foregroundStyle(Color.mugshotSageText)
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: starSize * fill)
                        }
                }
                .frame(width: starSize, height: starSize)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(
            rating.formatted(.number.precision(.fractionLength(1)))
                + " out of 5, from rated criteria"
        )
    }
}

private struct LogASipV3HalfStarRating: View {
    @Binding var rating: Double
    let label: String
    var minimumScore = 0.5

    var body: some View {
        MugshotV3HalfStarRating(
            rating: $rating,
            label: label,
            starSize: 33,
            spacing: 5,
            minimumScore: minimumScore
        )
    }
}

private struct LogASipV3CriteriaEditor: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let title: String
    let subtitle: String
    let suggestionLabel: String
    @Binding var criteria: [SipRatingCriterionSnapshot]
    let suggestions: [LogASipV3CriterionSuggestion]
    let accessibilityScope: String
    let canUseLastSetup: Bool
    let onUseLastSetup: () -> Void
    let onAddOwn: () -> Void

    @State private var renameCriterionID: UUID?
    @State private var renameText = ""

    private var remainingSuggestions: [LogASipV3CriterionSuggestion] {
        suggestions.filter { item in
            !criteria.contains { $0.name.caseInsensitiveCompare(item.title) == .orderedSame }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            let row = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                : AnyLayout(HStackLayout(spacing: 8))
            row {
                Text(title)
                    .mugshotDisplay(size: 25)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onAddOwn) {
                    Label("Add my own", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MugshotCriterionButtonStyle())
                .accessibilityIdentifier("logASipV3.\(accessibilityScope).suggestion.add-own")
            }

            if !remainingSuggestions.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(remainingSuggestions) { suggestion in
                            LogASipV3SuggestionChip(
                                suggestion: suggestion,
                                isAdded: false,
                                accessibilityIdentifier: "logASipV3.\(accessibilityScope).suggestion.\(suggestion.id)"
                            ) { add(suggestion) }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.horizontal, -16)
                .accessibilityLabel(suggestionLabel)
                .accessibilityValue("\(remainingSuggestions.count) of \(suggestions.count) ideas available")
                .accessibilityIdentifier("logASipV3.\(accessibilityScope).suggestions")
            }

            if !criteria.isEmpty {
                VStack(spacing: 9) {
                    ForEach($criteria) { $criterion in
                        LogASipV3CriterionCard(
                            criterion: $criterion,
                            systemImage: systemImage(for: criterion.name),
                            accessibilityBaseIdentifier: criterionIdentifier(for: criterion.name),
                            onRename: { beginRename(criterion) },
                            onRemove: {
                                criteria.removeAll { $0.id == criterion.id }
                                reindexCriteria()
                            }
                        )
                        .sipFlowCard()
                    }
                }
            }
            if canUseLastSetup {
                Button(action: onUseLastSetup) {
                    Label("Use last setup", systemImage: "clock.arrow.circlepath")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityHint(subtitle)
        .alert("Rename criterion", isPresented: renameAlertPresented) {
            TextField("Criterion name", text: $renameText)
                .mugshotInput()
            Button("Cancel", role: .cancel) {
                renameCriterionID = nil
                renameText = ""
            }
            Button("Save") {
                commitRename()
            }
            .disabled(renameValidationMessage != nil)
        } message: {
            Text(renameValidationMessage ?? "Use a name that is distinct from your other criteria.")
        }
    }

    private var renameAlertPresented: Binding<Bool> {
        Binding(
            get: { renameCriterionID != nil },
            set: { isPresented in
                if !isPresented {
                    renameCriterionID = nil
                    renameText = ""
                }
            }
        )
    }

    private var renameValidationMessage: String? {
        guard let name = renameText.remoteTrimmedNonEmpty else {
            return "Enter a criterion name."
        }
        if criteria.contains(where: {
            $0.id != renameCriterionID && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) {
            return "That criterion is already in this sip."
        }
        return nil
    }

    private func beginRename(_ criterion: SipRatingCriterionSnapshot) {
        renameCriterionID = criterion.id
        renameText = criterion.name
    }

    private func commitRename() {
        guard renameValidationMessage == nil,
              let id = renameCriterionID,
              let name = renameText.remoteTrimmedNonEmpty,
              let index = criteria.firstIndex(where: { $0.id == id }) else { return }
        criteria[index].name = name
        renameCriterionID = nil
        renameText = ""
        MugshotHaptic.softImpact.play()
    }

    private func add(_ suggestion: LogASipV3CriterionSuggestion) {
        guard !criteria.contains(where: {
            $0.name.caseInsensitiveCompare(suggestion.title) == .orderedSame
        }) else { return }
        criteria.append(SipRatingCriterionSnapshot(
            name: suggestion.title,
            weight: 1,
            sortOrder: criteria.count,
            isPinned: false
        ))
        MugshotHaptic.softImpact.play()
    }

    private func reindexCriteria() {
        for index in criteria.indices {
            criteria[index].sortOrder = index
        }
    }

    private func systemImage(for criterionName: String) -> String {
        if let exactMatch = suggestions.first(where: {
            $0.title.caseInsensitiveCompare(criterionName) == .orderedSame
        }) {
            return exactMatch.systemImage
        }

        if criterionName.caseInsensitiveCompare("Flavor balance") == .orderedSame {
            return "circle.lefthalf.filled"
        }

        return "slider.horizontal.3"
    }

    private func criterionIdentifier(for criterionName: String) -> String {
        let suggestionID = suggestions.first(where: {
            $0.title.caseInsensitiveCompare(criterionName) == .orderedSame
        })?.id
        let slug = suggestionID ?? criterionName.v3AccessibilitySlug
        return "logASipV3.\(accessibilityScope).criterion.\(slug)"
    }
}

private struct LogASipV3CriterionCard: View {
    @Binding var criterion: SipRatingCriterionSnapshot
    let systemImage: String
    let accessibilityBaseIdentifier: String
    let onRename: () -> Void
    let onRemove: () -> Void

    var body: some View {
        MugshotV3CriterionRow(
            title: criterion.name,
            systemImage: systemImage,
            rating: $criterion.score,
            importance: $criterion.importance,
            isPinned: Binding(
                get: { criterion.isPinned ?? false },
                set: { criterion.isPinned = $0 }
            ),
            accessibilityBaseIdentifier: accessibilityBaseIdentifier,
            compact: true,
            onRename: onRename,
            onRemove: onRemove
        )
    }
}

private struct LogASipV3SuggestionChip: View {
    let suggestion: LogASipV3CriterionSuggestion
    let isAdded: Bool
    let accessibilityIdentifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: suggestion.systemImage)
                Text(suggestion.title).foregroundStyle(Color.espressoBrown)
                Image(systemName: "plus").font(.caption.weight(.semibold))
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.mugshotSageText)
            .padding(.horizontal, 13)
            .frame(minHeight: 40)
            .background(Color.foamWhite, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.roastBrown.opacity(0.1)))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isAdded)
        .accessibilityLabel("Add \(suggestion.title) criterion")
        .accessibilityIdentifier(accessibilityIdentifier)
    }
}

private struct LogASipV3HomeReflection: View {
    @Binding var draft: SipDraft

    private var savesRecipe: Binding<Bool> {
        Binding(
            get: { draft.context == .recipe },
            set: { enabled in
                if enabled {
                    draft.context = .recipe
                    if draft.brewDetails.recipeName?.remoteTrimmedNonEmpty == nil {
                        draft.brewDetails.recipeName = draft.brewDetails.coffeeBag?.name
                            ?? draft.drinkName.remoteTrimmedNonEmpty
                            ?? "Home recipe"
                    }
                } else {
                    draft.context = .home
                    draft.brewDetails.recipeName = nil
                    draft.brewDetails.recipeVersion = nil
                }
            }
        )
    }

    private var recipeName: Binding<String> {
        Binding(
            get: { draft.brewDetails.recipeName ?? "" },
            set: { draft.brewDetails.recipeName = $0.remoteTrimmedNonEmpty }
        )
    }

    private var recipeVersion: Binding<String> {
        Binding(
            get: { draft.brewDetails.recipeVersion ?? "" },
            set: { draft.brewDetails.recipeVersion = $0.remoteTrimmedNonEmpty }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LogASipV3SectionHeader(
                title: "Would you make it again?",
                subtitle: "Optional"
            )

            LogASipV3MakeAgainControl(selection: $draft.homeMakeAgain)

            if draft.homeMakeAgain != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(isOn: savesRecipe) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Save as recipe", systemImage: "book.pages.fill")
                                .font(.body.weight(.semibold))
                            Text("Keep this setup for next time. You can share it later.")
                                .font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                        }
                    }
                    .tint(Color.mugshotSageText)
                    .accessibilityIdentifier("logASipV3.home.saveRecipe")

                    if savesRecipe.wrappedValue {
                        TextField("Recipe name", text: recipeName)
                            .mugshotInput()
                            .font(.body.weight(.semibold))
                            .padding(12)
                            .background(Color.foamWhite)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.mugshotLine, lineWidth: 1))

                        TextField("Version note (optional)", text: recipeVersion)
                            .mugshotInput()
                            .font(.body.weight(.semibold))
                            .padding(12)
                            .background(Color.foamWhite)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.mugshotLine, lineWidth: 1))
                    }
                }
                .padding(14)
                .background(Color.sandBeige.opacity(0.38))
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
            }

            if hasRecipeEvidence {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Recipe snapshot", systemImage: "list.clipboard.fill")
                        .font(.body.weight(.semibold))
                    Text(recipeSummary)
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Equipment and method stay with the sip. Only your drink gets a score.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                }
                .padding(14)
                .cardStyle(radius: DesignSystem.Radius.control, shadow: DesignSystem.subtleShadow)
            }
        }
    }

    private var hasRecipeEvidence: Bool {
        draft.brewMethod.remoteTrimmedNonEmpty != nil
            || draft.equipment.remoteTrimmedNonEmpty != nil
            || draft.brewDetails.hasStructuredData
    }

    private var recipeSummary: String {
        [
            draft.brewMethod.remoteTrimmedNonEmpty,
            draft.equipment.remoteTrimmedNonEmpty,
            draft.brewDetails.extractionSummary,
            draft.brewDetails.recipeDisplayName
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }
}

private struct LogASipV3MakeAgainControl: View {
    @Binding var selection: HomeMakeAgain?

    var body: some View {
        MugshotSegmentedControl(
            options: HomeMakeAgain.allCases.map(Optional.some),
            selection: $selection,
            title: { $0?.title ?? "" },
            accessibilityIdentifier: { option in option.map { "logASipV3.homeMakeAgain.\($0.rawValue)" } },
            stacksAtAccessibilitySizes: true
        )
    }
}

private struct LogASipV3PublishMediaCard: View {
    let images: [UIImage]
    let posterPhotoIndex: Int
    let usesPlaceholder: Bool
    let photoOptional: Bool
    @Binding var previewIndex: Int
    @State private var showsFullPhoto = false
    let drinkName: String
    let contextName: String
    let sipRating: Double
    let contextRating: Double?
    let onAddPhoto: () -> Void
    let onOrganizePhotos: () -> Void
    let onRemovePhoto: (Int) -> Void
    let onEdit: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    // Keep the draft's original photo indices for removal and editing.
    private var displayOrder: [Int] {
        guard images.indices.contains(posterPhotoIndex) else { return Array(images.indices) }
        return [posterPhotoIndex] + images.indices.filter { $0 != posterPhotoIndex }
    }

    private var currentPage: Int { (displayOrder.firstIndex(of: previewIndex) ?? 0) + 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                media
                LinearGradient(
                    stops: [.init(color: .clear, location: 0.38),
                            .init(color: .black.opacity(0.70), location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
            .frame(height: 232)
            .overlay(alignment: .top) {
                HStack {
                    photoMenu
                    Spacer()
                    Button(action: onEdit) {
                        Label("Edit", systemImage: "pencil")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 13)
                            .frame(minHeight: 38)
                            .background(.black.opacity(0.43), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit drink details")
                    .accessibilityIdentifier("logASipV3.publish.edit.identity")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.top, 5)
            }
            .overlay(alignment: .bottomLeading) {
                if !textSize.isAccessibilitySize {
                    titles
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.4), radius: 5, y: 1)
                        .padding(.horizontal, 16)
                        .padding(.bottom, images.count > 1 ? 29 : 17)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if images.count > 1 {
                    HStack(spacing: 5) {
                        ForEach(displayOrder, id: \.self) { index in
                            Circle().fill(Color.white.opacity(index == previewIndex ? 1 : 0.48))
                                .frame(width: 5, height: 5)
                        }
                    }
                    .padding(.bottom, 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .sipReviewCard()
            if textSize.isAccessibilitySize { titles.foregroundStyle(Color.espressoBrown) }
        }
        .fullScreenCover(isPresented: $showsFullPhoto) {
            SipReviewPhotoViewer(images: images, order: displayOrder, selection: $previewIndex)
        }
    }

    private var titles: some View {
        VStack(alignment: .leading, spacing: 4) {
            titleLine(drinkName, value: sipRating, large: true)
            titleLine(contextName, value: contextRating, large: false)
        }
    }

    private func titleLine(_ title: String, value: Double?, large: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(large ? .system(.title, design: .serif) : .body.weight(.medium))
                .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                .minimumScaleFactor(0.83)
            if let value, value > 0 {
                Text("│").font(.body).opacity(0.70).accessibilityHidden(true)
                Text(value, format: .number.precision(.fractionLength(1)))
                    .font(large ? .title3.weight(.semibold) : .body.weight(.semibold))
                    .fixedSize()
            }
        }
    }

    private var photoMenu: some View {
        Menu {
            if images.count < 10 {
                Button("Add photos", systemImage: "photo.badge.plus", action: onAddPhoto)
            }
            if images.count > 1 {
                Button("Organize photos", systemImage: "rectangle.2.swap", action: onOrganizePhotos)
            }
            if images.indices.contains(previewIndex) {
                Button("Remove this photo", systemImage: "trash", role: .destructive) {
                    onRemovePhoto(previewIndex)
                }
            }
        } label: {
            Group {
                if images.isEmpty {
                    Image(systemName: "photo.badge.plus")
                } else {
                    Text("\(currentPage) / \(images.count)")
                }
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(.black.opacity(0.43), in: Capsule())
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("logASipV3.publish.edit.photos")
        .accessibilityValue(images.count == 1 ? "1 photo" : "\(images.count) photos")
    }

    @ViewBuilder
    private var media: some View {
        if !images.isEmpty {
            TabView(selection: $previewIndex) {
                ForEach(displayOrder, id: \.self) { index in
                    GeometryReader { geometry in
                        Image(uiImage: images[index])
                            .resizable().scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height)
                            .clipped()
                            .contentShape(Rectangle())
                            .onTapGesture { showsFullPhoto = true }
                            .accessibilityLabel(index == posterPhotoIndex ? "Cover" : "Photo \(currentPage) of \(images.count)")
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("View full photo")
                            .accessibilityAction { showsFullPhoto = true }
                    }
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        } else if usesPlaceholder {
            ZStack {
                Color.sandBeige.opacity(0.65)
                MugsyAnimatedView(
                    configuration: MugsyModelConfiguration(
                        expression: .curious, prop: .camera, pose: .leaningLeft
                    ),
                    action: .resting,
                    tapBehavior: .wave
                )
                .padding(6)
                .accessibilityLabel("Oops, missed the photo")
            }
        } else {
            Color.sandBeige.overlay {
                Image(systemName: "photo.badge.plus")
                    .font(.title2)
                    .foregroundStyle(Color.roastBrown)
                    .accessibilityLabel(photoOptional ? "No photo added. Photos are optional." : "A photo is required")
            }
        }
    }
}

private struct LogASipV3MiniScore: View {
    let label: String
    let score: Double
    let icon: String

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSystem.Space.sm) {
            if !textSize.isAccessibilitySize {
                Image(systemName: icon)
                    .font(.footnote)
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(width: 18)
                    .accessibilityHidden(true)
            }
            Text(label).font(.subheadline)
            Text(score, format: .number.precision(.fractionLength(1)))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .fixedSize()
        }
        .foregroundStyle(Color.espressoBrown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) score")
        .accessibilityValue("\(score, format: .number.precision(.fractionLength(1))) out of 5")
    }
}

struct LogASipV3VisibilitySelector: View {
    let title: String
    let detail: String
    let systemImage: String
    @Binding var selection: VisitVisibility
    let enabledOptions: [VisitVisibility]

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if !textSize.isAccessibilitySize {
                    Image(systemName: systemImage)
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail)
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(title == "Journal notes" ? "logASipV3.rawNoteExplanation" : "logASipV3.disclosure.\(title)")
                }
                Spacer(minLength: 0)
            }

            let options = textSize >= .xxLarge
                ? AnyLayout(VStackLayout(spacing: 4))
                : AnyLayout(HStackLayout(spacing: 4))
            options {
                ForEach(VisitVisibility.allCases) { option in
                    let selected = selection == option
                    let enabled = enabledOptions.contains(option)
                    let accessibilityScope = title == "Audience" ? "audience" : (title == "Recipe" ? "recipe" : "rawNote")
                    Button {
                        guard enabled else { return }
                        selection = option
                    } label: {
                        Text(option.rawValue)
                            .font(.subheadline.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.espressoBrown : Color.roastBrown)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(selected ? Color.mugshotMint : Color.clear, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!enabled)
                    .opacity(enabled ? 1 : 0.60)
                    .accessibilityLabel(option.rawValue)
                    .accessibilityIdentifier(
                        "logASipV3.visibility.\(accessibilityScope).\(option.rawValue.lowercased())"
                    )
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Color.sandBeige, in: RoundedRectangle(cornerRadius: 22))
        }
        .padding(.vertical, 13)
    }
}

private struct HomeRecipeAttachmentNotice: View {
    let disclosure: HomeRecipeAttachmentDisclosure

    var body: some View {
        Text(disclosure.explanation)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.espressoBrown)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, DesignSystem.Space.sm)
            .accessibilityIdentifier("logASipV3.approvedInstructions")
    }
}

private struct LogASipV3RecipeSharingControls: View {
    @Binding var draft: SipDraft
    let instructions: HomeRecipeAttachmentDisclosure?

    private var audienceDetail: String {
        if instructions != nil {
            return "This setting covers the post’s recipe. Attached instructions have their own audience."
        }
        guard draft.launchContext.homeAttemptID != nil else {
            return "Set separately from the sip and its caption."
        }
        if draft.launchContext.homeRecipeVersionID == nil || draft.launchContext.sourceRecipeIdentityID == nil {
            return "No saved version is attached. These settings won’t apply to this post."
        }
        return "Only used with Full details. Choose a recipe attachment below."
    }

    private var visibility: Binding<VisitVisibility> {
        Binding(
            get: { draft.recipePublication.visibility },
            set: { value in
                var contract = draft.recipePublication
                contract.visibility = value
                draft.recipePublication = contract
            }
        )
    }

    private var sourceKind: Binding<SipRecipeSourceKind> {
        Binding(
            get: { draft.recipePublication.sourceKind },
            set: { value in
                var contract = draft.recipePublication
                contract.selectSource(value)
                draft.recipePublication = contract
            }
        )
    }

    private var redistributionAllowed: Binding<Bool> {
        Binding(
            get: { draft.recipePublication.redistributionAllowed },
            set: { value in
                var contract = draft.recipePublication
                contract.redistributionAllowed = value
                if !value { contract.acknowledgesPublicReuse = false }
                draft.recipePublication = contract
            }
        )
    }

    private var acknowledgesPublicReuse: Binding<Bool> {
        Binding(
            get: { draft.recipePublication.acknowledgesPublicReuse },
            set: { value in
                var contract = draft.recipePublication
                contract.acknowledgesPublicReuse = value
                draft.recipePublication = contract
            }
        )
    }

    private var availableSources: [SipRecipeSourceKind] {
        SipRecipeSourceKind.allCases.filter {
            $0 != .adapted
                || draft.recipePublication.sourceRecipeVersionID != nil
                || draft.recipePublication.sourceKind == .adapted
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            LogASipV3VisibilitySelector(
                title: "Recipe audience",
                detail: audienceDetail,
                systemImage: "book.pages.fill",
                selection: visibility,
                enabledOptions: VisitVisibility.allCases
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("logASipV3.recipe.audienceControls")

            if let instructions {
                HomeRecipeAttachmentNotice(disclosure: instructions)
            }
            Divider()

            VStack(alignment: .leading, spacing: DesignSystem.Space.sm) {
                MugshotSectionTitle(
                    title: "Recipe source and rights",
                    subtitle: "Attribution stays with this version of the recipe."
                )

                Menu {
                    Picker("Recipe source", selection: sourceKind) {
                        ForEach(availableSources) { source in
                            Text(source.title).tag(source)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    HStack(spacing: DesignSystem.Space.sm) {
                        Text(sourceKind.wrappedValue.title)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(Color.mugshotSageText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Recipe source")
                .accessibilityValue(sourceKind.wrappedValue.title)
                .accessibilityIdentifier("logASipV3.recipe.source")

                Toggle(isOn: redistributionAllowed) {
                    Text("Allow save and adapt")
                        .font(.body.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minHeight: 44)
                .tint(.mugshotSage)
                .disabled(!draft.recipePublication.sourceKind.permitsRedistribution)

                if draft.recipePublication.visibility != .everyone,
                   draft.recipePublication.sourceKind.permitsRedistribution {
                    Text("Sharing with Everyone requires permission to save and adapt this recipe.")
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if draft.recipePublication.visibility == .everyone,
                   draft.recipePublication.sourceKind.permitsRedistribution,
                   draft.recipePublication.redistributionAllowed {
                    Toggle(isOn: acknowledgesPublicReuse) {
                        Text("I understand that anyone can save and adapt this exact public recipe.")
                            .font(.body.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(minHeight: 44)
                    .tint(.mugshotSage)
                }

                if let guidance = requirementGuidance {
                    Text(guidance)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.espressoBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, DesignSystem.Space.md)
        }
    }

    private var requirementGuidance: String? {
        switch draft.recipePublicationRequirement {
        case .ready: return nil
        case .needsImmutableSource:
            return "Use Brew Again from the source recipe so Mugshot can preserve its exact attribution."
        case .sourceCannotBePublic:
            return "Purchased and external instructions can stay Private or Friends, but cannot be shared with Everyone."
        case .needsRedistributionPermission:
            return "Confirm save-and-adapt rights to use the Everyone recipe audience."
        case .needsPublicReuseAcknowledgment:
            return "Acknowledge how public recipe reuse works before publishing."
        }
    }
}

private struct LogASipV3PeopleStrip: View {
    let title: String
    let emptyDetail: String
    let populatedDetail: (Int) -> String
    let people: [SipCompanion]
    let actionAccessibilityLabel: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Space.sm) {
            HStack(alignment: .top, spacing: DesignSystem.Space.sm) {
                MugshotSectionTitle(
                    title: title,
                    subtitle: people.isEmpty ? emptyDetail : populatedDetail(people.count)
                )
                MugshotIconButton(systemName: "plus", size: 44, action: action)
                    .accessibilityLabel(actionAccessibilityLabel)
            }

            if !people.isEmpty {
                HStack(spacing: DesignSystem.Space.xs) {
                    ForEach(people.prefix(4)) { companion in
                        LogASipV3Avatar(companion: companion)
                    }
                }
            }
        }
        .padding(.vertical, DesignSystem.Space.md)
    }
}

private struct LogASipV3Avatar: View {
    let companion: SipCompanion

    var body: some View {
        Group {
            if let value = companion.avatarURL {
                ProtectedRemoteImage(storedValue: value) { image in
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        initial
                    }
                }
            } else {
                initial
            }
        }
        .frame(width: 40, height: 40)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.foamWhite, lineWidth: 2))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(companion.displayName)
    }

    private var initial: some View {
        Text(companion.displayName.prefix(1).uppercased())
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color.espressoBrown)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.sandBeige)
    }

}

// MARK: - Helper sheets

private enum LogASipV3Sheet: Identifiable {
    case steps
    case flavors
    case addCriterion(LogASipV3CriterionTarget)

    var id: String {
        switch self {
        case .steps: return "steps"
        case .flavors: return "flavors"
        case .addCriterion(let target): return "criterion-\(target.rawValue)"
        }
    }
}

private enum LogASipV3CriterionTarget: String {
    case sip
    case context
}

private struct LogASipV3AddCriterionSheet: View {
    let target: LogASipV3CriterionTarget
    let existingNames: [String]
    let onAdd: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private var validationMessage: String? {
        guard let trimmedName = name.remoteTrimmedNonEmpty else {
            return "Enter a criterion name."
        }
        if existingNames.contains(where: {
            $0.caseInsensitiveCompare(trimmedName) == .orderedSame
        }) {
            return "That criterion is already in this sip."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                MugshotScreenHeader(
                    "Add your own",
                    subtitle: "Name what mattered in plain language."
                )
                TextField(target == .sip ? "Flavor balance" : "Menu clarity", text: $name)
                    .textInputAutocapitalization(.sentences)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 52)
                    .background(Color.foamWhite)
                    .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous)
                            .stroke(Color.mugshotLine, lineWidth: 1)
                    )

                Button {
                    guard let trimmedName = name.remoteTrimmedNonEmpty,
                          validationMessage == nil else { return }
                    onAdd(trimmedName)
                    dismiss()
                } label: {
                    Text("Add criterion")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(validationMessage != nil)
                if let validationMessage, name.remoteTrimmedNonEmpty != nil {
                    Text(validationMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.red)
                }
                Spacer()
            }
            .padding(.horizontal, DesignSystem.Space.md)
            .background(Color.creamWhite)
            .toolbar {
                MugshotToolbarAction(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

private struct SipFlavorPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var note: String
    let onAdd: () -> Void
    @State private var full = false
    @State private var exploring = false

    private let options = ["Citrus", "Orange peel", "Stone fruit", "Brown sugar", "Cocoa", "Toasted nuts",
                           "Floral", "Honey", "Vanilla", "Velvety", "Bright", "Creamy"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Explore flavors").mugshotDisplay(size: 28).accessibilityAddTraits(.isHeader)
                Text("Tap a word to add it to your sip note.").foregroundStyle(Color.roastBrown)
                TastingLensFlowLayout {
                    ForEach(options, id: \.self) { option in
                        Button {
                            let newNote = note + (note.isEmpty || note.last?.isWhitespace == true ? "" : " ") + option + "."
                            guard newNote.v3DatabaseCharacterCount <= V3VisitReflection.rawNoteCharacterLimit else {
                                full = true
                                return
                            }
                            note = newNote
                            onAdd()
                        } label: {
                            HStack(spacing: 6) {
                                Text(option)
                                Image(systemName: "plus").foregroundStyle(Color.mugshotSageText)
                            }
                            .padding(.horizontal, 12)
                            .frame(minHeight: 40)
                            .background(Color.foamWhite, in: Capsule())
                            .overlay(Capsule().stroke(Color.mugshotLine))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.subheadline.weight(.medium))
                if full {
                    Text("Shorten your sip note to add a flavor.").font(.footnote)
                }
                Button("Browse the flavor guide") { exploring = true }
                    .foregroundStyle(Color.mugshotSageText)
                Button("Done") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle())
            }
            .padding(16)
            .padding(.top, 8)
        }
        .foregroundStyle(Color.espressoBrown)
        .sheet(isPresented: $exploring) { LogASipV3FlavorHelperSheet() }
    }
}

private struct LogASipV3FlavorHelperSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [LogASipV3FlavorNode] = []
    @State private var selectedLeafIDs: Set<String> = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MugshotScreenHeader(
                        path.last?.title ?? "Explore what you notice",
                        subtitle: "A Mugshot-made thinking aid—not a test and never a generated tasting claim."
                    )

                    if !path.isEmpty {
                        Button {
                            _ = path.popLast()
                        } label: {
                            Label("Back one level", systemImage: "chevron.left")
                                .frame(minHeight: 44)
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color.mugshotSage)
                        .buttonStyle(.plain)
                        .padding(.horizontal, DesignSystem.Space.md)
                    }

                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 142), spacing: 10)],
                        spacing: 10
                    ) {
                        ForEach(currentNodes) { node in
                            Button {
                                if node.children.isEmpty {
                                    if selectedLeafIDs.contains(node.id) {
                                        selectedLeafIDs.remove(node.id)
                                    } else {
                                        selectedLeafIDs.insert(node.id)
                                    }
                                } else {
                                    path.append(node)
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: node.systemImage)
                                        .foregroundStyle(Color.mugshotSage)
                                        .frame(width: 26)
                                    Text(node.title)
                                        .font(.system(size: 13, weight: .bold))
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                    Image(systemName: node.children.isEmpty
                                        ? (selectedLeafIDs.contains(node.id) ? "checkmark.circle.fill" : "circle")
                                        : "chevron.right")
                                        .foregroundStyle(Color.mugshotSage)
                                }
                                .foregroundStyle(Color.espressoBrown)
                                .padding(12)
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                .background(Color.foamWhite)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Color.mugshotLine, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, DesignSystem.Space.md)

                    Text("These words stay inside this helper. Use only the ones that genuinely help your own note.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.tertiaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, DesignSystem.Space.md)
                }
                .padding(.bottom, 30)
            }
            .background(Color.creamWhite)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }

    private var currentNodes: [LogASipV3FlavorNode] {
        path.last?.children ?? LogASipV3FlavorNode.roots
    }
}

// MARK: - View data

struct LogASipV3CoachPrompt: Identifiable {
    let id: String
    let prompt: String
    let hint: String

    static let sip: [Self] = [
        .init(id: "sip-first", prompt: "What hits first?", hint: "Notice the opening second before naming a flavor."),
        .init(id: "sip-after", prompt: "What’s after the sip?", hint: "Think about finish, texture, and what lingers."),
        .init(id: "sip-change", prompt: "How does it change?", hint: "A drink can become brighter, thinner, sweeter, or quieter."),
        .init(id: "sip-feeling", prompt: "What feeling does it leave?", hint: "Your experience matters more than a technical answer."),
        .init(id: "sip-temperature", prompt: "What changes as it warms or cools?", hint: "Notice whether flavor, sweetness, aroma, or texture shifts with temperature."),
        .init(id: "sip-location", prompt: "Where do you feel it most?", hint: "Pay attention to weight, sparkle, dryness, and where the sip seems to land."),
        .init(id: "sip-balance", prompt: "What feels in or out of balance?", hint: "Look for one quality that leads and another that supports or disappears."),
        .init(id: "sip-again", prompt: "Would you want this exact sip again?", hint: "Name the detail you would keep—or the one you would change.")
    ]

    static let cafe: [Self] = [
        .init(id: "cafe-arrival", prompt: "How did the room greet you?", hint: "Notice light, sound, movement, and how easy it felt to settle in."),
        .init(id: "cafe-interaction", prompt: "How did the interaction feel?", hint: "Describe what happened without turning an employee into the review."),
        .init(id: "cafe-value", prompt: "Did the experience feel worth it?", hint: "Value can include care, comfort, craft, and price."),
        .init(id: "cafe-return", prompt: "What would bring you back?", hint: "Look for the part of the memory you would want again."),
        .init(id: "cafe-settle", prompt: "Where did you want to settle in?", hint: "Notice which seat, corner, window, or flow made the cafe feel usable."),
        .init(id: "cafe-sound", prompt: "What did the sound do to the mood?", hint: "Music, voices, machines, and silence can each shape the visit."),
        .init(id: "cafe-friction", prompt: "Was anything harder than it needed to be?", hint: "Think about ordering, prices, waiting, seating, or finding what you needed."),
        .init(id: "cafe-detail", prompt: "What detail made this place itself?", hint: "Hold onto one visual, interaction, or atmosphere cue that made it distinct.")
    ]

    static let home: [Self] = [
        .init(id: "home-change", prompt: "What changed this time?", hint: "Name the smallest variable you remember."),
        .init(id: "home-result", prompt: "What did this version make possible?", hint: "Describe the result without assuming one change caused it."),
        .init(id: "home-next", prompt: "What’s one next experiment?", hint: "Change one variable so tomorrow can teach you something.")
    ]

    static let elsewhere: [Self] = [
        .init(id: "elsewhere-place", prompt: "How did the setting change the sip?", hint: "A view, journey, person, or pause can shape the memory."),
        .init(id: "elsewhere-sense", prompt: "What else could you hear or feel?", hint: "Let the setting be evidence, not merely a location."),
        .init(id: "elsewhere-memory", prompt: "What will future you want to remember?", hint: "Keep the one detail that makes this moment distinct.")
    ]
}

struct LogASipV3CriterionSuggestion: Identifiable {
    let id: String
    let title: String
    let systemImage: String

    private static let sipCatalog: [Self] = [
        item("aroma", "Aroma", "wind"),
        item("flavor", "Flavor", "mouth"),
        item("sweetness", "Sweetness", "cube.fill"),
        item("brightness", "Brightness", "sun.max"),
        item("acidity", "Acidity", "bolt.fill"),
        item("bitterness", "Bitterness", "drop.triangle"),
        item("body", "Body / Smoothness", "water.waves"),
        item("texture", "Texture", "waveform.path"),
        item("balance", "Balance", "scale.3d"),
        item("finish", "Finish", "hourglass.bottomhalf.filled"),
        item("presentation", "Presentation", "sparkles"),
        item("coffee-presence", "Coffee presence", "cup.and.saucer"),
        item("crema", "Crema", "circle.dotted"),
        item("extraction", "Extraction", "dial.medium"),
        item("consistency", "Consistency", "equal.circle"),
        item("freshness", "Freshness", "leaf"),
        item("strength", "Strength", "gauge.with.dots.needle.67percent"),
        item("milk-integration", "Milk integration", "cloud.fill"),
        item("flavor-accuracy", "Flavor accuracy", "scope"),
        item("flavor-balance", "Flavor balance", "circle.lefthalf.filled"),
        item("refreshment", "Refreshment", "snowflake"),
        item("aftertaste", "Aftertaste", "arrow.uturn.forward"),
        item("intensity", "Intensity", "dial.medium"),
        item("complexity", "Complexity", "circle.hexagongrid"),
        item("clarity", "Clarity", "sparkle.magnifyingglass"),
        item("temperature", "Temperature", "thermometer.medium"),
        item("value", "Value", "dollarsign"),
        item("novelty", "Novelty", "lightbulb"),
        item("comfort", "Comfort", "heart"),
        item("nostalgia", "Nostalgia", "clock.arrow.circlepath"),
        item("umami", "Umami", "leaf.fill"),
        item("astringency", "Astringency", "drop.degreesign"),
        item("whisk-texture", "Whisk texture", "tornado"),
        item("vegetal-character", "Vegetal character", "leaf.circle"),
        item("roast-character", "Roast character", "flame"),
        item("foam-quality", "Foam quality", "cloud"),
        item("dilution", "Dilution", "drop.circle"),
        item("sediment", "Sediment", "circle.grid.cross"),
        item("clean-cup", "Clean cup", "sparkles"),
        item("evenness", "Evenness", "equal.circle"),
        item("concentration", "Concentration", "scope"),
        item("ice-balance", "Ice balance", "snowflake"),
        item("dispersion", "Dispersion", "circle.grid.3x3"),
        item("color", "Color", "paintpalette"),
        item("creaminess", "Creaminess", "cloud.fill"),
        item("spice-balance", "Spice balance", "aqi.medium"),
        item("cocoa-depth", "Cocoa depth", "circle.hexagongrid.fill"),
        item("chocolate-richness", "Chocolate richness", "square.fill"),
        item("added-sweetness", "Added sweetness", "plus.circle"),
        item("ingredient-integration", "Ingredient integration", "link"),
        item("coating", "Coating", "water.waves"),
        item("infusion-strength", "Infusion strength", "timer"),
        item("floral-character", "Floral character", "camera.macro"),
        item("maltiness", "Maltiness", "leaf.arrow.triangle.circlepath"),
        item("roast-depth", "Roast depth", "flame.fill"),
        item("tea-presence", "Tea presence", "leaf.fill"),
        item("layer-balance", "Layer balance", "square.3.layers.3d"),
        item("juiciness", "Juiciness", "drop.fill")
    ]

    static let sip = sipCatalog

    static func sip(for draft: SipDraft) -> [Self] {
        let rawDrinkName = [draft.drinkName, draft.customDrinkType]
            .joined(separator: " ")
        let words = rawDrinkName
            .localizedLowercase
        let analysis = draft.drinkAnalysis ?? DrinkAnalysisParser.analyze(rawDrinkName)
        let preparation = analysis.preparation
        let isCold = [.iced, .frozen, .coldBrew].contains(analysis.temperature)
            || ["iced", "cold brew", "frozen"].contains(where: words.contains)
        let isMilkStyle = analysis.milk?.remoteTrimmedNonEmpty != nil
            || ["latte", "milk", "cappuccino", "cortado", "flat white", "mocha", "macchiato"]
                .contains(where: words.contains)
        var priority: [String]

        let isHome = draft.context == .home || draft.context == .recipe

        if isHome {
            switch HomeBrewMethod(storedValue: draft.brewMethod) {
            case .espresso:
                priority = [
                    "crema", "extraction", "aroma", "sweetness", "brightness", "acidity",
                    "bitterness", "body", "balance", "intensity", "clarity", "roast-character",
                    "consistency", "temperature", "finish", "aftertaste"
                ]
            case .pourOver:
                priority = [
                    "clarity", "clean-cup", "aroma", "brightness", "acidity", "sweetness",
                    "flavor", "complexity", "balance", "body", "evenness", "juiciness",
                    "temperature", "finish", "aftertaste", "presentation"
                ]
            case .aeroPress:
                priority = [
                    "balance", "body", "clarity", "acidity", "texture", "sweetness",
                    "intensity", "strength", "aroma", "extraction", "consistency",
                    "temperature", "finish", "aftertaste", "flavor"
                ]
            case .frenchPress, .immersion:
                priority = [
                    "body", "texture", "sediment", "aroma", "sweetness", "bitterness",
                    "balance", "intensity", "flavor", "complexity", "extraction",
                    "temperature", "finish", "aftertaste", "consistency"
                ]
            case .mokaPot, .siphon, .turkishIbrik, .vietnamesePhin, .percolator,
                 .cowboyBoiled, .instant:
                priority = [
                    "intensity", "strength", "extraction", "bitterness", "body", "balance",
                    "sweetness", "coffee-presence", "aroma", "roast-character", "consistency",
                    "temperature", "finish", "aftertaste", "value"
                ]
            case .coldBrew, .coldBrewTea:
                priority = [
                    "refreshment", "concentration", "strength", "sweetness", "clarity", "body",
                    "texture", "bitterness", "acidity", "dilution", "ice-balance", "balance",
                    "temperature", "finish", "aftertaste", "consistency"
                ]
            case .batch, .flashBrew:
                priority = [
                    "freshness", "aroma", "flavor", "sweetness", "brightness", "acidity",
                    "bitterness", "body", "balance", "clarity", "roast-character",
                    "temperature", "finish", "aftertaste", "consistency", "value"
                ]
            case .pod:
                priority = [
                    "consistency", "coffee-presence", "strength", "aroma", "flavor", "body",
                    "balance", "sweetness", "bitterness", "roast-character", "temperature",
                    "finish", "aftertaste", "value"
                ]
            case .traditionalMatcha, .shakenMatcha, .matchaLatte:
                priority = [
                    "umami", "whisk-texture", "sweetness", "bitterness", "astringency",
                    "vegetal-character", "aroma", "creaminess", "balance", "temperature",
                    "presentation", "finish", "aftertaste", "consistency"
                ]
            case .whiskedHojicha, .steepedHojicha, .hojichaLatte:
                priority = [
                    "roast-depth", "roast-character", "aroma", "sweetness", "bitterness",
                    "tea-presence", "body", "creaminess", "balance", "temperature",
                    "finish", "aftertaste", "comfort", "consistency"
                ]
            case .westernTea, .gongfuTea, .icedTea, .chaiConcentrate, .teaLatte:
                priority = [
                    "tea-presence", "infusion-strength", "aroma", "astringency", "sweetness",
                    "bitterness", "floral-character", "clarity", "body", "balance",
                    "temperature", "finish", "aftertaste", "complexity"
                ]
            case .milkFoam, .syrupSauce, .tonicSoda, .blendedFrozen, .completeDrink:
                priority = [
                    "ingredient-integration", "flavor-accuracy", "flavor-balance", "texture",
                    "sweetness", "creaminess", "body", "balance", "presentation", "temperature",
                    "finish", "aftertaste", "novelty", "consistency"
                ]
            case .other:
                priority = Self.generalPriority
            }
        } else {
            priority = priorityIDs(
                preparation: preparation,
                drinkType: draft.drinkType,
                isMilkStyle: isMilkStyle
            )
        }

        if isCold {
            if !priority.contains("refreshment") { priority.insert("refreshment", at: 0) }
            if !priority.contains("ice-balance") {
                priority.insert("ice-balance", at: min(1, priority.count))
            }
        }

        let catalogByID = Dictionary(uniqueKeysWithValues: sipCatalog.map { ($0.id, $0) })
        var seen = Set<String>()
        return priority
            .filter { seen.insert($0).inserted }
            .prefix(18)
            .compactMap { catalogByID[$0] }
    }

    private static let generalPriority = [
        "flavor", "aroma", "sweetness", "acidity", "bitterness", "body", "texture",
        "balance", "intensity", "complexity", "temperature", "presentation", "finish",
        "aftertaste", "novelty"
    ]

    private static func priorityIDs(
        preparation: DrinkPreparation,
        drinkType: DrinkType,
        isMilkStyle: Bool
    ) -> [String] {
        switch preparation {
        case .espresso:
            return [
                "crema", "extraction", "aroma", "sweetness", "brightness", "acidity",
                "bitterness", "body", "balance", "intensity", "clarity", "roast-character",
                "consistency", "temperature", "finish", "aftertaste"
            ]
        case .americano:
            return [
                "coffee-presence", "strength", "aroma", "brightness", "acidity", "bitterness",
                "body", "balance", "clarity", "dilution", "sweetness", "roast-character",
                "temperature", "finish", "aftertaste"
            ]
        case .latte:
            return [
                "milk-integration", "coffee-presence", "texture", "body", "creaminess",
                "temperature", "sweetness", "flavor-balance", "flavor", "flavor-accuracy",
                "aroma", "consistency", "presentation", "finish", "aftertaste"
            ]
        case .cappuccino:
            return [
                "milk-integration", "foam-quality", "coffee-presence", "texture", "body",
                "layer-balance", "sweetness", "aroma", "temperature", "flavor-balance",
                "flavor", "consistency", "presentation", "finish", "aftertaste"
            ]
        case .cortado:
            return [
                "milk-integration", "coffee-presence", "flavor-balance", "texture", "body",
                "strength", "sweetness", "acidity", "bitterness", "aroma", "temperature",
                "presentation", "finish", "aftertaste", "consistency"
            ]
        case .flatWhite:
            return [
                "milk-integration", "coffee-presence", "texture", "foam-quality", "body",
                "flavor-balance", "strength", "sweetness", "aroma", "temperature",
                "consistency", "presentation", "finish", "aftertaste", "creaminess"
            ]
        case .mocha:
            return [
                "cocoa-depth", "chocolate-richness", "milk-integration", "coffee-presence",
                "sweetness", "added-sweetness", "flavor-balance", "texture", "body",
                "creaminess", "temperature", "flavor-accuracy", "aroma", "presentation",
                "finish", "aftertaste"
            ]
        case .macchiato:
            return [
                "coffee-presence", "milk-integration", "foam-quality", "strength", "intensity",
                "body", "flavor-balance", "sweetness", "acidity", "bitterness", "aroma",
                "temperature", "presentation", "finish", "aftertaste"
            ]
        case .drip:
            return [
                "freshness", "aroma", "flavor", "sweetness", "brightness", "acidity",
                "bitterness", "body", "balance", "clarity", "roast-character", "temperature",
                "consistency", "value", "finish", "aftertaste"
            ]
        case .pourOver:
            return [
                "clarity", "clean-cup", "aroma", "brightness", "acidity", "sweetness",
                "flavor", "complexity", "balance", "body", "evenness", "juiciness",
                "temperature", "presentation", "finish", "aftertaste"
            ]
        case .chemex:
            return [
                "clarity", "clean-cup", "brightness", "sweetness", "aroma", "acidity",
                "balance", "body", "complexity", "flavor", "sediment", "evenness",
                "temperature", "presentation", "finish", "aftertaste"
            ]
        case .frenchPress:
            return [
                "body", "texture", "sediment", "aroma", "sweetness", "bitterness", "balance",
                "intensity", "flavor", "complexity", "temperature", "consistency",
                "presentation", "finish", "aftertaste"
            ]
        case .aeropress:
            return [
                "balance", "body", "clarity", "acidity", "texture", "sweetness", "intensity",
                "strength", "aroma", "extraction", "consistency", "temperature", "flavor",
                "finish", "aftertaste"
            ]
        case .coldBrew:
            return [
                "refreshment", "ice-balance", "concentration", "strength", "sweetness", "clarity",
                "body", "bitterness", "acidity", "dilution", "flavor", "balance",
                "temperature", "consistency", "finish", "aftertaste"
            ]
        case .matcha:
            if isMilkStyle {
                return [
                    "umami", "vegetal-character", "milk-integration", "whisk-texture", "dispersion",
                    "color", "texture", "creaminess", "sweetness", "astringency", "bitterness",
                    "flavor-balance", "temperature", "presentation", "finish", "aftertaste"
                ]
            }
            return [
                "umami", "astringency", "whisk-texture", "vegetal-character", "color", "dispersion",
                "foam-quality", "aroma", "sweetness", "bitterness", "body", "texture",
                "flavor-balance", "temperature", "finish", "aftertaste"
            ]
        case .hojicha:
            var values = [
                "roast-depth", "aroma", "sweetness", "bitterness", "astringency", "body",
                "texture", "flavor-balance", "maltiness", "temperature", "comfort",
                "presentation", "finish", "aftertaste"
            ]
            if isMilkStyle {
                values.insert(contentsOf: ["milk-integration", "creaminess"], at: 2)
            } else {
                values.insert(contentsOf: ["clarity", "infusion-strength"], at: 2)
            }
            return values
        case .tea:
            var values = [
                "aroma", "infusion-strength", "clarity", "brightness", "astringency", "bitterness",
                "sweetness", "body", "floral-character", "complexity", "flavor-balance",
                "temperature", "freshness", "presentation", "finish", "aftertaste"
            ]
            if isMilkStyle {
                values = ["milk-integration", "creaminess", "tea-presence"]
                    + values.filter { !["clarity", "brightness", "freshness"].contains($0) }
            }
            return values
        case .chai:
            return [
                "spice-balance", "aroma", "intensity", "sweetness", "added-sweetness",
                "milk-integration", "tea-presence", "texture", "body", "creaminess",
                "flavor-balance", "temperature", "comfort", "presentation", "finish", "aftertaste"
            ]
        case .hotChocolate:
            return [
                "cocoa-depth", "chocolate-richness", "sweetness", "added-sweetness",
                "milk-integration", "texture", "body", "creaminess", "temperature",
                "flavor-balance", "flavor", "flavor-accuracy", "aroma", "presentation",
                "finish", "aftertaste"
            ]
        case .unknown:
            switch drinkType {
            case .matcha: return priorityIDs(preparation: .matcha, drinkType: drinkType, isMilkStyle: isMilkStyle)
            case .hojicha: return priorityIDs(preparation: .hojicha, drinkType: drinkType, isMilkStyle: isMilkStyle)
            case .tea: return priorityIDs(preparation: .tea, drinkType: drinkType, isMilkStyle: isMilkStyle)
            case .chai: return priorityIDs(preparation: .chai, drinkType: drinkType, isMilkStyle: isMilkStyle)
            case .hotChocolate:
                return priorityIDs(preparation: .hotChocolate, drinkType: drinkType, isMilkStyle: isMilkStyle)
            case .coffee, .other: return generalPriority
            }
        }
    }

    static let cafe: [Self] = [
        item("atmosphere", "Atmosphere", "sun.max"),
        item("service", "Service", "person.crop.circle.badge.checkmark"),
        item("comfort", "Comfort", "chair.lounge"),
        item("value", "Value", "dollarsign"),
        item("menu-clarity", "Menu clarity", "menucard"),
        item("noise", "Noise level", "speaker.wave.2"),
        item("lighting", "Lighting", "lightbulb"),
        item("seating", "Seating", "chair"),
        item("cleanliness", "Cleanliness", "sparkles"),
        item("wait-time", "Wait time", "clock"),
        item("hospitality", "Hospitality", "hand.wave"),
        item("music", "Music", "music.note"),
        item("walkability", "Walkability", "figure.walk"),
        item("accessibility", "Accessibility", "accessibility"),
        item("wifi", "Wi-Fi", "wifi"),
        item("outlets", "Outlets", "powerplug"),
        item("workability", "Workability", "laptopcomputer"),
        item("presentation", "Presentation", "rectangle.3.group"),
        item("crowd-energy", "Crowd energy", "person.3"),
        item("to-go", "To-go readiness", "takeoutbag.and.cup.and.straw"),
        item("return-appeal", "Return appeal", "arrow.uturn.backward.circle")
    ]

    static let elsewhere: [Self] = [
        item("view", "View", "binoculars.fill"),
        item("comfort", "Comfort", "figure.seated.side"),
        item("company", "Company", "person.2.fill"),
        item("weather", "Weather", "cloud.sun.fill"),
        item("quiet", "Quiet", "speaker.slash.fill"),
        item("energy", "Energy", "bolt.fill"),
        item("timing", "Timing", "clock.fill"),
        item("convenience", "Convenience", "checkmark.circle.fill"),
        item("novelty", "Novelty", "sparkles"),
        item("scenery", "Scenery", "mountain.2.fill"),
        item("movement", "Movement", "tram.fill"),
        item("weather-fit", "Weather fit", "umbrella.fill"),
        item("occasion", "Occasion", "calendar"),
        item("pace", "Pace", "gauge.with.dots.needle.33percent"),
        item("memory", "Memorability", "bookmark.fill")
    ]

    private static func item(_ id: String, _ title: String, _ systemImage: String) -> Self {
        Self(id: id, title: title, systemImage: systemImage)
    }
}

private enum LogASipV3ScoreMath {
    static func mugshotScore(sipScore: Double, contextScore: Double?) -> Double {
        guard let contextScore, contextScore > 0 else {
            return (sipScore * 10).rounded() / 10
        }
        return (((sipScore + contextScore) / 2) * 10).rounded() / 10
    }
}

private extension String {
    var v3AccessibilitySlug: String {
        let pieces = lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        return pieces.isEmpty ? "custom" : pieces.joined(separator: "-")
    }
}

private struct LogASipV3FlavorNode: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let children: [Self]

    static let roots: [Self] = [
        branch("bright", "Bright & lively", "sun.max.fill", [
            branch("bright-citrus", "Citrus-like", "circle.fill", [
                leaf("bright-citrus-lemon", "Lemon-like", "circle.fill"),
                leaf("bright-citrus-orange", "Orange-like", "circle.fill"),
                leaf("bright-citrus-grapefruit", "Grapefruit-like", "circle.fill")
            ]),
            branch("bright-orchard", "Orchard fruit", "apple.logo", [
                leaf("bright-orchard-apple", "Apple-like", "apple.logo"),
                leaf("bright-orchard-pear", "Pear-like", "drop.fill")
            ]),
            branch("bright-berry", "Berry-like", "circle.grid.3x3.fill", [
                leaf("bright-berry-red", "Red berry", "circle.fill"),
                leaf("bright-berry-dark", "Dark berry", "circle.fill")
            ])
        ]),
        branch("sweet", "Sweet & comforting", "cube.fill", [
            branch("sweet-caramelized", "Caramelized", "flame.fill", [
                leaf("sweet-caramel", "Caramel-like", "drop.fill"),
                leaf("sweet-maple", "Maple-like", "leaf.fill"),
                leaf("sweet-brown-sugar", "Brown sugar-like", "cube.fill")
            ]),
            branch("sweet-cocoa", "Cocoa-like", "square.fill", [
                leaf("sweet-milk-cocoa", "Milk cocoa", "square.fill"),
                leaf("sweet-dark-cocoa", "Dark cocoa", "square.fill")
            ]),
            leaf("sweet-vanilla", "Vanilla-like", "sparkles")
        ]),
        branch("roasty", "Roasty & grounded", "flame.fill", [
            leaf("roasty-toast", "Toasted grain", "takeoutbag.and.cup.and.straw.fill"),
            leaf("roasty-nut", "Nut-like", "leaf.fill"),
            leaf("roasty-smoke", "Smoky", "smoke.fill"),
            leaf("roasty-spice", "Warm spice", "sparkles")
        ]),
        branch("green", "Green & floral", "leaf.fill", [
            leaf("green-blossom", "Blossom-like", "camera.macro"),
            leaf("green-herbal", "Herbal", "leaf.fill"),
            leaf("green-tea", "Tea leaf", "leaf.circle.fill"),
            leaf("green-grassy", "Fresh-cut green", "wind")
        ]),
        branch("texture", "Texture & finish", "water.waves", [
            branch("texture-body", "Body", "water.waves", [
                leaf("texture-silky", "Silky", "waveform.path"),
                leaf("texture-creamy", "Creamy", "cloud.fill"),
                leaf("texture-juicy", "Juicy", "drop.fill"),
                leaf("texture-light", "Light", "wind")
            ]),
            branch("texture-finish", "Finish", "hourglass.bottomhalf.filled", [
                leaf("texture-clean", "Clean", "sparkles"),
                leaf("texture-lingering", "Lingering", "ellipsis"),
                leaf("texture-dry", "Dry", "drop.triangle"),
                leaf("texture-quick", "Quick", "bolt.fill")
            ])
        ])
    ]

    private static func branch(
        _ id: String,
        _ title: String,
        _ systemImage: String,
        _ children: [Self]
    ) -> Self {
        Self(id: id, title: title, systemImage: systemImage, children: children)
    }

    private static func leaf(_ id: String, _ title: String, _ systemImage: String) -> Self {
        Self(id: id, title: title, systemImage: systemImage, children: [])
    }
}

private extension SipDraft {
    var flowNoteDisclosure: String {
        switch rawNoteVisibility {
        case .private: "Only you, unless you share it at review."
        case .friends: "Friends can read this note. Change at review."
        case .everyone: "Everyone can read this note. Change at review."
        }
    }

    var contextDisplayNameV3: String {
        switch context {
        case .cafe:
            return cafe?.consumerDisplayName ?? "Cafe"
        case .home, .recipe:
            return locationName.remoteTrimmedNonEmpty ?? "Home"
        case .elsewhere:
            return locationName.remoteTrimmedNonEmpty ?? "Elsewhere"
        }
    }
}
