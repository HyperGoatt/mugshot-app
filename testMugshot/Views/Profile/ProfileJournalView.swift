import MapKit
import SwiftUI

struct JournalTabView: View {
    @ObservedObject var dataManager: DataManager
    var reminderCard: MugsyReminderCard? = nil
    var scrollToTopRequest: Int = 0
    let onComposeDraft: (SipDraft) -> Void
    @EnvironmentObject private var authModel: AppAuthModel
    @EnvironmentObject private var tabCoordinator: TabCoordinator
    @Environment(\.dynamicTypeSize) private var textSize
    @StateObject private var passportRouter = JournalPassportRouter.shared
    @StateObject private var homeStore = HomeRecipeWorkspaceStore.shared

    @State private var selectedFilter: JournalFilter = .all
    @State private var browserMode: JournalBrowserMode?
    @State private var workspace: JournalFilter?
    @ScaledMetric(relativeTo: .title) private var headingSize: CGFloat = 27
    @AppStorage(RoadmapFeatureFlags.homeRecipes) private var homeRecipesEnabled = RoadmapFeatureFlags.homeRecipesEnabledByDefault
    @State private var showsEarlierHomeEntries = false
    @State private var earlierRecipeVersion: UUID?
    @State private var showJournalArchive = false
    @State private var selectedRemoteVisit: RemoteVisitSummary?
    @State private var selectedLocalVisit: Visit?
    @State private var selectedHomeAttemptID: UUID?
    @State private var selectedCafeRoute: CanonicalCafeRoute?
    @State private var journalEntries: [JournalEntryProjection] = []
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @State private var lastJournalLoad: Date?
    @State private var loadedJournalRevision: Int?
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var showOwnerProfile = false
    @State private var localDrafts: [SipDraft] = []
    @State private var cafeExperienceSummaries: [RemoteCafeExperienceSummary] = []
    @State private var selectedReflection: JournalReflectionSummary?
    @State private var weeklyPourPresentation: WeeklyPourPresentation?
    @State private var peopleByReflectionPeriod: [JournalReflectionPeriod: [JournalPeopleCount]] = [:]
    @AppStorage(RoadmapFeatureFlags.phase2CanonicalJournal) private var phase2CanonicalJournal = true
    @AppStorage(RoadmapFeatureFlags.phase5Reflections) private var phase5Reflections = true

    enum JournalFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case cafe = "Cafe"
        case home = "Home"
        case recipes = "Recipes"

        var id: String { rawValue }

        func includes(_ context: JournalEntryContext) -> Bool {
            switch self {
            case .all: true
            case .cafe: context == .cafe
            case .home: context == .home
            case .recipes: context == .recipe
            }
        }
    }

    private var user: User? { dataManager.appData.currentUser }

    private var remoteVisits: [RemoteVisitSummary] {
        journalEntries.map(\.summary)
    }

    private var onThisSipEntries: [JournalEntryProjection] {
        let calendar = Calendar.current
        let now = Date()
        return journalEntries.filter {
            calendar.component(.month, from: $0.date) == calendar.component(.month, from: now)
                && calendar.component(.day, from: $0.date) == calendar.component(.day, from: now)
                && calendar.component(.year, from: $0.date) < calendar.component(.year, from: now)
        }
    }

    private var profileStats: RemoteProfileStats {
        RemoteProfileStats.calculate(from: remoteVisits)
    }

    private var sips: [JournalSip] {
        if let owner = authModel.authenticatedUser?.id {
            return journalEntries.filter { $0.summary.visit.userId == owner }.map(JournalSip.account)
        }
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting, !journalEntries.isEmpty {
            return journalEntries.map(JournalSip.account)
        }
#endif
        return localVisits.sorted { $0.createdAt > $1.createdAt }.map {
            .local($0, $0.context == .cafe ? dataManager.getCafe(id: $0.cafeId) : nil)
        }
    }

    private var localVisits: [Visit] {
        guard authModel.authenticatedUser == nil, let owner = user?.id else { return [] }
        return dataManager.appData.visits.filter { $0.userId == owner }
    }

    private var recentPrivateHomeAttempts: [HomeAttemptRecord] {
        guard homeStore.scope == localAccountScope, selectedFilter != .cafe else { return [] }
        if selectedFilter == .recipes && !RoadmapFeatureFlags.libraryEnabled { return [] }
        return Array(homeStore.workspace.attempts
            .filter { $0.savedAt != nil && $0.publicationStatus != .published &&
                (selectedFilter != .recipes || $0.recipe != nil) }
            .sorted { $0.createdAt > $1.createdAt }.prefix(selectedFilter == .all ? 3 : 7))
    }

    var body: some View {
        if let selectedHomeAttemptID, RoadmapFeatureFlags.libraryEnabled {
            RecipeMemoryView(store: homeStore, owner: localAccountScope, id: selectedHomeAttemptID,
                             onClose: { self.selectedHomeAttemptID = nil }, onCompose: onComposeDraft)
                .id(selectedHomeAttemptID).padding(.bottom, 91)
        } else if let selectedHomeAttemptID {
            // Home owns a navigation stack. Pushing it into Journal’s stack
            // immediately popped both the make and the Home screen.
            HomeRecipeExperienceView(
                ownerID: authModel.authenticatedUser?.id,
                initialSavedAttemptID: selectedHomeAttemptID,
                onExit: { self.selectedHomeAttemptID = nil },
                onShare: onComposeDraft
            )
            .id(authModel.authenticatedUser?.id)
            .padding(.bottom, 91)
        } else if homeRecipesEnabled, RoadmapFeatureFlags.libraryEnabled, workspace == .recipes {
            let owner = LocalAccountScope.forUserID(authModel.authenticatedUser?.id)
            RecipeLibraryView(owner: owner, origin: "Journal", onClose: { workspace = nil },
                              onCompose: onComposeDraft) { use in
                guard owner.userID == authModel.authenticatedUser?.id else { return }
                onComposeDraft(use.draft(ownerID: owner.userID))
            }.id(owner).padding(.bottom, 91)
        } else if homeRecipesEnabled, workspace == .home || workspace == .recipes {
            HomeRecipeExperienceView(ownerID: authModel.authenticatedUser?.id,
                initialCollection: workspace == .recipes ? "Recipes" : nil,
                onBackToJournal: { workspace = nil },
                onEarlierEntries: { showsEarlierHomeEntries = true }, onShare: onComposeDraft)
                .id(authModel.authenticatedUser?.id)
                .padding(.bottom, 91)
                .sheet(isPresented: $showsEarlierHomeEntries) { earlierHomeEntries }
        } else {
            journalBody
        }
    }

    private var earlierHomeEntries: some View {
        NavigationStack {
            List {
                let entries = remoteVisits.filter { [.home, .recipe].contains($0.visit.journalContext) }
                ForEach(entries) { summary in
                    Section {
                        NavigationLink(summary.visit.drinkDisplayName) {
                            RemoteVisitDetailView(visitId: summary.id, initialSummary: summary,
                                currentUserId: authModel.authenticatedUser?.id, dataManager: dataManager)
                        }
                        if let versionID = summary.visit.recipeVersionID {
                            Button("Open original recipe") { earlierRecipeVersion = versionID }
                        }
                    }
                }
                if authModel.authenticatedUser == nil {
                    ForEach(localVisits.filter { [.home, .recipe].contains($0.context) }) { visit in
                        NavigationLink(visit.customDrinkType ?? visit.drinkType.rawValue) {
                            VisitDetailView(visit: visit, dataManager: dataManager)
                        }
                    }
                }
                if entries.isEmpty, authModel.authenticatedUser != nil {
                    Text("No earlier Home entries.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Earlier Home entries").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { showsEarlierHomeEntries = false }
                }
            }
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .sheet(isPresented: Binding(get: { earlierRecipeVersion != nil }, set: { if !$0 { earlierRecipeVersion = nil } })) {
                if let earlierRecipeVersion {
                    HomeSharedRecipeScreen(versionID: earlierRecipeVersion,
                        ownerID: authModel.authenticatedUser?.id, onShare: onComposeDraft)
                }
            }
        }
    }

    private var journalScroll: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    JournalTitleBar(calendar: { browserMode = .calendar }, search: { browserMode = .search })
                        .id("journal.top")
                    compactProfileRow
                        .padding(.horizontal, 16)
                        .padding(.top, 5)
                    journalHeading
                    Section {
                        journalSection
                            .padding(.horizontal, 16)
                            .padding(.top, 6)
                    } header: {
                        JournalFilterBar(selection: $selectedFilter)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(Color.creamWhite)
                    }
                    secondarySections
                }
                .frame(maxWidth: 720)
                .accessibilityElement(children: tabIsActive ? .contain : .ignore)
                .accessibilityHidden(!tabIsActive || showJournalArchive || weeklyPourPresentation != nil || selectedReflection != nil)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 115)
            }
            .onChange(of: selectedFilter) { _, _ in
                proxy.scrollTo("journal.top", anchor: .top)
            }
            .onChange(of: scrollToTopRequest) { _, _ in
                browserMode = nil
                showOwnerProfile = false
                proxy.scrollTo("journal.top", anchor: .top)
            }
        }
    }

    @ViewBuilder private var secondarySections: some View {
        if phase2CanonicalJournal, !localDrafts.isEmpty {
            draftSection.padding(.top, 16)
        }
        if let reminderCard {
            reminderCard.padding(.top, 18)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("mugsy.journal.card")
        }
        if phase5Reflections, let ownerID = authModel.authenticatedUser?.id {
            WeeklyPourInvitation {
                weeklyPourPresentation = WeeklyPourPresentation(ownerID: ownerID)
            }
            .padding(.horizontal, 16).padding(.top, 18)
        }
        journalToolsSection
            .padding(.horizontal, 16)
            .padding(.top, 22)
    }

    private var journalBody: some View {
        NavigationStack {
            journalScroll
                .mugshotBottomNavHidden(showJournalArchive || weeklyPourPresentation != nil || selectedReflection != nil)
                .background(Color.creamWhite)
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(item: $browserMode) { mode in
                    JournalSipBrowser(
                        sips: sips, isLoading: isLoading, loadError: loadError,
                        mode: mode, selection: selectedFilter,
                        dataManager: dataManager, owner: authModel.authenticatedUser?.id,
                        onRepeat: launchComposer
                    )
                }
                .navigationDestination(isPresented: $showOwnerProfile) {
                    OwnerPassportProfileView(
                        dataManager: dataManager,
                        entries: journalEntries,
                        cafeExperienceSummaries: cafeExperienceSummaries
                    )
                    .environmentObject(authModel)
                }
                .navigationDestination(
                    isPresented: Binding(
                        get: { selectedRemoteVisit != nil },
                        set: { if !$0 { selectedRemoteVisit = nil } }
                    )
                ) {
                    if let visit = selectedRemoteVisit {
                        RemoteVisitDetailView(
                            visitId: visit.id,
                            initialSummary: visit,
                            currentUserId: authModel.authenticatedUser?.id,
                            dataManager: dataManager,
                            onRepeat: { detail in
                                launchComposer(from: detail)
                            }
                        )
                    }
                }
                .navigationDestination(
                    isPresented: Binding(
                        get: { selectedLocalVisit != nil },
                        set: { if !$0 { selectedLocalVisit = nil } }
                    )
                ) {
                    if let visit = selectedLocalVisit {
                        VisitDetailView(visit: visit, dataManager: dataManager)
                    }
                }
                .sheet(item: $selectedCafeRoute) { route in
                    if let cafe = route.cafe {
                        CafeDetailView(
                            cafe: cafe,
                            dataManager: dataManager,
                            initialDetent: .medium
                        )
                        .environmentObject(authModel)
                    } else {
                        CanonicalCafeUnavailableView(cafeID: route.cafeID)
                    }
                }
                .sheet(item: $selectedReflection) { reflection in
                    JournalReflectionDetailView(
                        reflection: reflection,
                        entries: journalEntries,
                        milestones: JournalReflectionEngine.milestones(entries: journalEntries)
                    )
                    .accessibilityAddTraits(.isModal)
                    .modifier(MugshotDebugDynamicTypeModifier())
                }
                .fullScreenCover(item: $weeklyPourPresentation) { presentation in
                    WeeklyPourFeatureView(ownerID: presentation.ownerID)
                        .id(presentation.ownerID)
                }
                .fullScreenCover(isPresented: $showJournalArchive) {
                    JournalArchiveView(
                        entries: journalEntries,
                        currentUserID: authModel.authenticatedUser?.id,
                        dataManager: dataManager,
                        onComposeDraft: onComposeDraft,
                        showsPhase2Tools: phase2CanonicalJournal
                    )
                    .accessibilityAddTraits(.isModal)
                    .modifier(MugshotDebugDynamicTypeModifier())
                }
        }
        .task(id: "\(authModel.authenticatedUser?.id.uuidString ?? "signed-out")-\(dataManager.journalRevision)-\(tabIsActive)") {
            guard tabIsActive else { return }
            homeStore.activate(localAccountScope)
            localDrafts = SipDraftStore.shared
                .allDrafts(in: localAccountScope)
                .sorted { $0.updatedAt > $1.updatedAt }
            if let lastJournalLoad, Date().timeIntervalSince(lastJournalLoad) < 60, loadedJournalRevision == dataManager.journalRevision { return }
            await loadJournal()
        }
        .onAppear {
            openRequestedPassport()
        }
        .onChange(of: passportRouter.requestID) { _, _ in
            openRequestedPassport()
        }
    }

    private func openRequestedPassport() {
        guard let requestID = passportRouter.requestID else { return }
        showOwnerProfile = true
        passportRouter.consume(requestID)
    }

    /// A force quit before Done can leave a draft and a saved sip with
    /// the same ID. Label just that copy using the active Journal's rows.
    static func hasSavedVersion(
        of draft: SipDraft,
        signedInID: UUID?,
        localUserID: UUID?,
        visits: [Visit],
        entries: [JournalEntryProjection]
    ) -> Bool {
        guard let owner = draft.ownerUserID, owner == (signedInID ?? localUserID) else { return false }
        if signedInID != nil {
            return entries.contains { $0.id == draft.id && $0.summary.visit.userId == owner }
        }
        return visits.contains { $0.id == draft.id && $0.userId == owner }
    }

    private var draftSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Drafts")
                    .font(.system(.title2, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                    .foregroundColor(.espressoBrown)
                Spacer()
                Text("\(localDrafts.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.mugshotSageText)
            }

            ForEach(localDrafts.prefix(3)) { draft in
                let hasSavedVersion = Self.hasSavedVersion(
                    of: draft, signedInID: authModel.authenticatedUser?.id, localUserID: user?.id,
                    visits: dataManager.appData.visits, entries: journalEntries
                )
                HStack(spacing: 12) {
                    Button {
                        onComposeDraft(draft)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: draft.context.systemImage)
                                .foregroundColor(.mugshotSageText)
                                .frame(width: 34, height: 34)
                                .background(Color.mugshotMint.opacity(0.55), in: Circle())
                            VStack(alignment: .leading, spacing: 3) {
                                Text(draft.drinkName.remoteTrimmedNonEmpty ?? "Untitled sip")
                                    .font(.headline)
                                    .foregroundColor(.espressoBrown)
                                    .fixedSize(horizontal: false, vertical: true)
                                if hasSavedVersion {
                                    Text("Also in Journal")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color.mugshotSageText)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Text("Draft saved \(draft.updatedAt.formatted(.relative(presentation: .named)))")
                                    .font(.footnote)
                                    .foregroundColor(.roastBrown)
                            }
                            Spacer(minLength: 0)
                        }
                        .multilineTextAlignment(.leading)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(hasSavedVersion ? "Resume the draft copy of this sip" : "Resume this draft")

                    Button(role: .destructive) {
                        SipDraftStore.shared.remove(draft, in: localAccountScope)
                        localDrafts.removeAll { $0.id == draft.id }
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Discard \(draft.drinkName.remoteTrimmedNonEmpty ?? "draft")")
                }
                .padding(.vertical, 4)
                Divider()
            }
        }
        .padding(.horizontal, 16)
    }

    private var compactProfileRow: some View {
        Button {
            showOwnerProfile = true
        } label: {
            HStack(spacing: 12) {
                if !textSize.isAccessibilitySize {
                    MugshotAvatar(
                        name: user?.displayNameOrUsername ?? authModel.profile?.displayName ?? "user",
                        size: 51,
                        imageURL: authModel.profile?.avatarURL ?? user?.avatarImageName
                    )
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(user?.displayNameOrUsername ?? authModel.profile?.displayName ?? "Your profile")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.espressoBrown)
                    Text("@\(user?.username ?? authModel.profile?.username ?? "user")\(profileLocationSuffix)")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                    Text(profileSummaryLine)
                        .font(.footnote)
                        .lineLimit(textSize <= .large ? 1 : nil)
                        .foregroundStyle(Color.roastBrown)
                        .minimumScaleFactor(0.78)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if textSize <= .xLarge {
                    MugsyCatalogView(pose: .journalKeeper, rendering: .artwork, fillsArtworkFrame: true)
                        .frame(width: 57, height: 58)
                        .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 87)
            .multilineTextAlignment(.leading)
            .background {
                LinearGradient(
                    stops: [
                        .init(color: .foamWhite, location: 0.05),
                        .init(color: Color.mugshotMint.opacity(0.12), location: 0.62),
                        .init(color: Color.mugshotMint.opacity(0.47), location: 1)
                    ],
                    startPoint: .leading, endPoint: .trailing
                ).background(Color.foamWhite)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.mugshotSage.opacity(0.23), lineWidth: 0.75) }
            .shadow(color: Color.espressoBrown.opacity(0.065), radius: 7, y: 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open your profile")
        .accessibilityValue(profileSummaryLine)
    }

    private var journalToolsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Keep exploring")
                .mugshotDisplay(size: 24)
                .foregroundColor(.espressoBrown)

            if phase2CanonicalJournal, let memory = onThisSipEntries.first {
                onThisSipCard(memory)
            }

            VStack(spacing: 0) {
                if homeRecipesEnabled {
                    if selectedFilter != .home { workspaceLink(.home) }
                    if selectedFilter != .recipes { workspaceLink(.recipes) }
                }
                if phase5Reflections, !journalEntries.isEmpty {
                    journalShortcut(
                        title: "Reflections",
                        subtitle: "This month in your Journal",
                        systemImage: "sparkles.rectangle.stack"
                    ) {
                        selectedReflection = JournalReflectionEngine.summary(
                            for: .month,
                            entries: journalEntries,
                            people: peopleByReflectionPeriod[.month] ?? []
                        )
                    }
                }

                journalShortcut(
                    title: "Archive",
                    subtitle: "Sips in your account",
                    systemImage: "archivebox"
                ) {
                    showJournalArchive = true
                }
            }
        }
    }

    private func journalShortcut(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if !textSize.isAccessibilitySize {
                    Image(systemName: systemImage)
                        .font(.headline)
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(Color.roastBrown)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Color.espressoBrown)
            .padding(.vertical, 14)
            .overlay(alignment: .top) { Color.mugshotLine.frame(height: 1).allowsHitTesting(false) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }

    private var localAccountScope: LocalAccountScope {
        .forUserID(
            authModel.authenticatedUser?.id
                ?? dataManager.appData.currentUser?.id
        )
    }

    private func onThisSipCard(_ entry: JournalEntryProjection) -> some View {
        Button { selectedRemoteVisit = entry.summary } label: {
            VStack(alignment: .leading, spacing: 7) {
                Label("On This Sip", systemImage: "clock.arrow.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                Text(entry.date.formatted(date: .long, time: .omitted))
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                Text(entry.summary.visit.drinkDisplayName)
                    .mugshotDisplay(size: 23)
                    .foregroundStyle(Color.espressoBrown)
                HStack(spacing: 12) {
                    Text(entry.summary.locationTitle)
                        .font(.body.weight(.medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Color.roastBrown)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens this memory")
    }

    private func launchComposer(from detail: RemoteVisitDetail) {
        selectedRemoteVisit = nil
        let userID = authModel.authenticatedUser?.id
        let draft = detail.summary.visit.journalContext == .recipe
            ? SipDraft.brewAgain(from: detail, ownerUserID: userID)
            : SipDraft.repeatSip(from: detail.summary, ownerUserID: userID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            onComposeDraft(draft)
        }
    }

    private var journalHeading: some View {
        let header = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return header {
            Text("Recent sips")
                .font(.system(size: headingSize, design: .serif))
                .tracking(-0.32)
                .accessibilityAddTraits(.isHeader)
                .foregroundStyle(Color.espressoBrown)
            if !textSize.isAccessibilitySize { Spacer() }
            Button {
                browserMode = .calendar
            } label: {
                Text("See all")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Color.mugshotSageText)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 17)
        .padding(.top, 9)
        .frame(minHeight: 53)
    }

    private var journalSection: some View {
        let recent = sips.filter { selectedFilter.includes($0.context) }.prefix(7)
        let attempts = recentPrivateHomeAttempts
        return VStack(alignment: .leading, spacing: 10) {
            if homeRecipesEnabled, selectedFilter == .home || selectedFilter == .recipes {
                workspaceLink(selectedFilter)
            }
            if isLoading && recent.isEmpty && attempts.isEmpty {
                MugshotLoadingState(layout: .journal, count: 3, label: "Loading recent sips")
            } else if !recent.isEmpty || !attempts.isEmpty {
                ForEach(recent) { sip in
                    JournalSipCard(sip: sip, onCafeTap: cafeAction(for: sip)) {
                        switch sip {
                        case .account(let entry): selectedRemoteVisit = entry.summary
                        case .local(let visit, _): selectedLocalVisit = visit
                        }
                    }
                }
                ForEach(attempts) { attempt in privateMakeRow(attempt) }
            } else if loadError == nil {
                JournalEmptyState(filter: selectedFilter.rawValue) {
                    tabCoordinator.selectedTab = .add
                }
            }

            if let loadError {
                Label(loadError, systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func cafeAction(for sip: JournalSip) -> (() -> Void)? {
        guard sip.context == .cafe else { return nil }
        switch sip {
        case .account(let entry):
            guard let route = entry.summary.canonicalCafeRoute else { return nil }
            return { selectedCafeRoute = route }
        case .local(let visit, let cafe):
            return { selectedCafeRoute = CanonicalCafeRoute(cafeID: visit.cafeId, cafe: cafe) }
        }
    }

    private func workspaceLink(_ filter: JournalFilter) -> some View {
        journalShortcut(
            title: filter == .home ? "Home history" : "Saved recipes",
            subtitle: filter == .home ? "All your homemade drinks" : "Find a drink or make it again",
            systemImage: filter == .home ? "house" : "book.pages"
        ) {
            workspace = filter
        }
    }

    private func privateMakeRow(_ attempt: HomeAttemptRecord) -> some View {
        let rating = attempt.rating.map { HomeRecipeContent.number($0) + " / 5" } ?? "Unrated"
        let metadata = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return Button { selectedHomeAttemptID = attempt.id } label: {
            VStack(alignment: .leading, spacing: 8) {
                metadata {
                    Label("Home · Private", systemImage: "lock.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                    if textSize < .xxLarge { Spacer(minLength: 0) }
                    Text(attempt.createdAt.formatted(date: .abbreviated, time: .omitted))
                        .font(.footnote)
                        .foregroundStyle(Color.roastBrown)
                }
                HStack(spacing: 12) {
                    if let name = attempt.coverPhoto ?? attempt.photoNames.first, let image = homeStore.photo(name) {
                        Image(uiImage: image).resizable().scaledToFill().frame(width: 62, height: 62)
                            .clipShape(RoundedRectangle(cornerRadius: 14)).accessibilityHidden(true)
                    } else if !textSize.isAccessibilitySize {
                        Image(systemName: attempt.preparation?.template.symbol ?? "mug")
                            .font(.title2)
                            .foregroundStyle(Color.mugshotSageText)
                            .accessibilityHidden(true)
                    }
                    Text(attempt.name)
                        .font(.system(.title2, design: .serif))
                        .foregroundStyle(Color.espressoBrown)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.roastBrown)
                        .accessibilityHidden(true)
                }
                Text(rating)
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                switch attempt.publicationStatus {
                case .posting: Text("Posting…")
                case .draft: Text("Post draft")
                case .failed: Text("Post needs attention")
                case .published, nil: EmptyView()
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.roastBrown)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { Color.mugshotLine.frame(height: 1).allowsHitTesting(false) }
        }
        .buttonStyle(.plain)
        .accessibilityHint("Open My make")
    }

    private var profileLocationSuffix: String {
        guard let location = user?.location.remoteTrimmedNonEmpty else { return "" }
        return " · \(location)"
    }

    private var profileSummaryLine: String {
        let count: Int
        let cafes: Int
        let average: Double
        if authModel.authenticatedUser == nil && journalEntries.isEmpty {
            let visits = localVisits
            count = visits.count
            cafes = Set(visits.filter { $0.context == .cafe }.map(\.cafeId)).count
            average = visits.isEmpty ? 0 : visits.reduce(0.0) { $0 + $1.overallScore } / Double(visits.count)
        } else {
            count = profileStats.totalVisits
            cafes = profileStats.totalCafes
            average = profileStats.averageScore
        }
        // Private makes live in the Home workspace, outside the visit totals.
        let entries: String
        if homeStore.scope == localAccountScope, !homeStore.workspace.attempts.isEmpty {
            entries = count == 1 ? "1 sip post" : "\(count) sip posts"
        } else {
            entries = MugshotCount.sips(count)
        }
        let places = MugshotCount.cafes(cafes)
        let score = average > 0 ? String(format: "  ·  %.1f average", average) : ""
        return "\(entries)  ·  \(places)\(score)"
    }

    @MainActor
    private func loadJournal() async {
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-journal-history") {
            journalEntries = JournalHistoryFixture.entries()
            isLoading = false
            return
        }
#endif
        guard let userID = authModel.authenticatedUser?.id else {
            journalEntries = []
            cafeExperienceSummaries = []
            peopleByReflectionPeriod = [:]
            isLoading = false
            loadError = nil
            return
        }

        isLoading = journalEntries.isEmpty
        defer { isLoading = false }
        loadError = nil
        do {
            let client = try SupabaseClientProvider.shared.client()
            let journalService = JournalService(client: client)
            let monthlyInterval = JournalReflectionEngine.dateInterval(for: .month)
            let yearlyInterval = JournalReflectionEngine.dateInterval(for: .year)
            async let entriesRequest = journalService.fetchEntries(userID: userID)
            async let monthlyPeopleRequest = journalService.fetchPeopleCounts(
                startAt: monthlyInterval.start,
                endAt: monthlyInterval.end
            )
            async let yearlyPeopleRequest = journalService.fetchPeopleCounts(
                startAt: yearlyInterval.start,
                endAt: yearlyInterval.end
            )
            let loadedEntries = try await entriesRequest.filter { $0.summary.visit.userId == userID }
            guard !Task.isCancelled, authModel.authenticatedUser?.id == userID else { return }
            let cafeIDs: [UUID] = Array(Set(loadedEntries.compactMap { entry -> UUID? in
                guard entry.summary.visit.journalContext == .cafe else {
                    return nil
                }
                return entry.summary.cafe?.id
            }))
            async let summariesRequest = CafeSessionService(client: client).fetchCafeSummaries(
                cafeIDs: cafeIDs,
                scope: .personal
            )
            let loadedCafeSummaries = (try? await summariesRequest) ?? []
            let loadedMonthlyPeople = (try? await monthlyPeopleRequest) ?? []
            let loadedYearlyPeople = (try? await yearlyPeopleRequest) ?? []
            guard !Task.isCancelled, authModel.authenticatedUser?.id == userID else { return }
            lastJournalLoad = Date()
            loadedJournalRevision = dataManager.journalRevision
            journalEntries = loadedEntries
            cafeExperienceSummaries = loadedCafeSummaries
            peopleByReflectionPeriod = [
                .month: loadedMonthlyPeople,
                .year: loadedYearlyPeople
            ]
            isLoading = false
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, authModel.authenticatedUser?.id == userID else { return }
            loadError = MugshotUserFacingError.message(for: error, context: .loading)
            isLoading = false
        }
    }

}

private struct OwnerPassportProfileView: View {
    @ObservedObject var dataManager: DataManager
    let entries: [JournalEntryProjection]
    let cafeExperienceSummaries: [RemoteCafeExperienceSummary]
    @EnvironmentObject private var authModel: AppAuthModel
    @State private var showEditProfile = false
    @State private var showSettings = false
    @State private var selectedVisit: RemoteVisitSummary?
    @State private var passportState: TastePassportLoadState = .loading

    private var profile: SupabaseUserProfile? { authModel.profile }
    private var visits: [RemoteVisitSummary] { entries.map(\.summary) }
    private var cafeRanking: RemoteProfileCafeRanking {
        RemoteProfileCafeRanking.calculate(
            from: visits,
            cafeExperienceSummaries: cafeExperienceSummaries
        )
    }

    var body: some View {
        Group {
            if let userID = authModel.authenticatedUser?.id {
                SharedProfileView(
                    source: .user(userID, asEveryone: false),
                    dataManager: dataManager,
                    showsOwnerControls: true,
                    onEditProfile: {
                        authModel.clearProfileUpdateError()
                        showEditProfile = true
                    },
                    onOpenSettings: { showSettings = true }
                )
            } else {
                LocalOwnerProfileView(dataManager: dataManager)
                    .environmentObject(authModel)
            }
        }
        .background(Color.creamWhite)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: authModel.authenticatedUser?.id) {
            await loadPassport()
        }
        .onChange(of: showSettings) { _, isPresented in
            guard !isPresented else { return }
            Task { await loadPassport() }
        }
        .sheet(isPresented: $showEditProfile) {
            if let profile {
                EditProfileView(profile: profile, dataManager: dataManager)
                    .environmentObject(authModel)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(dataManager: dataManager)
                .environmentObject(authModel)
        }
        .navigationDestination(
            isPresented: Binding(
                get: { selectedVisit != nil },
                set: { if !$0 { selectedVisit = nil } }
            )
        ) {
            if let visit = selectedVisit {
                RemoteVisitDetailView(
                    visitId: visit.id,
                    initialSummary: visit,
                    currentUserId: authModel.authenticatedUser?.id,
                    dataManager: dataManager
                )
            }
        }
    }

    @MainActor
    private func loadPassport() async {
        guard let userID = authModel.authenticatedUser?.id else {
            passportState = .failed("Sign in to view your Taste Passport.")
            return
        }
        passportState = .loading
        do {
            let client = try SupabaseClientProvider.shared.client()
            let access = try await TastePassportService(client: client)
                .fetchPassport(userID: userID)
            guard authModel.authenticatedUser?.id == userID,
                  !Task.isCancelled else { return }
            passportState = .loaded(access)
        } catch is CancellationError {
            return
        } catch {
            guard authModel.authenticatedUser?.id == userID else { return }
            passportState = .failed(
                MugshotUserFacingError.message(for: error, context: .loading)
            )
        }
    }

    private var topCafesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            MugshotSectionTitle(
                title: "Top cafes",
                subtitle: topCafesSubtitle
            )

            ForEach(cafeRanking.entries.prefix(5)) { entry in
                ProfileTopCafeCard(
                    entry: entry,
                    basis: cafeRanking.basis
                )
            }
        }
        .padding(.horizontal, 16)
    }

    private var topCafesSubtitle: String {
        switch cafeRanking.basis {
        case .cafeExperience:
            return "Ranked by your independent Cafe Pulse ratings."
        case .sipAverageLegacy:
            return "Sip average fallback · drink enjoyment, not a cafe rating."
        }
    }
}

private struct ProfileTopCafeCard: View {
    let entry: RemoteProfileCafeRanking.Entry
    let basis: RemoteProfileCafeRanking.Basis

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let photoURL = entry.posterPhotoURL?.remoteTrimmedNonEmpty {
                    RemotePhotoImageView(
                        urlString: photoURL,
                        placeholderSystemName: "cup.and.saucer.fill"
                    )
                } else {
                    MugsyPhotoPlaceholderView(
                        scene: MugsySceneResolver.cafePhoto(
                            stableID: entry.id.uuidString,
                            origin: .library,
                            isFavorite: false,
                            wantToTry: false,
                            hasVisited: entry.sipCount > 0
                        ),
                        style: .identity,
                        photoDescription: "No cafe photo yet"
                    )
                }
            }
            .frame(width: 68, height: 68)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: DesignSystem.Radius.control,
                    style: .continuous
                )
            )

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.cafe.consumerDisplayName)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.espressoBrown)
                    .lineLimit(2)

                if !entry.cafe.displayLocation.isEmpty {
                    Text(entry.cafe.displayLocation)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondaryText)
                        .lineLimit(1)
                }

                HStack(spacing: 9) {
                    Label(scoreLabel, systemImage: "star.fill")
                    Label(evidenceLabel, systemImage: "cup.and.saucer.fill")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.mugshotSage)
            }

            Spacer(minLength: 0)
        }
        .padding(12)
        .cardStyle()
        .accessibilityElement(children: .combine)
    }

    private var scoreLabel: String {
        let value = String(format: "%.1f", entry.score)
        switch basis {
        case .cafeExperience:
            return "Cafe average \(value)"
        case .sipAverageLegacy:
            return "Sip average \(value)"
        }
    }

    private var evidenceLabel: String {
        switch basis {
        case .cafeExperience:
            let count = entry.ratedCafeSessionCount
            return "\(count) cafe rating\(count == 1 ? "" : "s")"
        case .sipAverageLegacy:
            return "\(entry.sipCount) sip\(entry.sipCount == 1 ? "" : "s")"
        }
    }
}

private struct JournalArchiveView: View {
    let entries: [JournalEntryProjection]
    let currentUserID: UUID?
    @ObservedObject var dataManager: DataManager
    let onComposeDraft: (SipDraft) -> Void
    let showsPhase2Tools: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var selection: JournalTabView.JournalFilter = .all
    @State private var query = ""
    @State private var selectedVisit: RemoteVisitSummary?
    @State private var selectedCafeRoute: CanonicalCafeRoute?
    @State private var showsBookmarksOnly = false
    @State private var mode: JournalArchiveMode = .timeline
    @State private var selectedCoffeeBagID: UUID?
    @State private var bookmarks: JournalBookmarkDisplay

    init(
        entries: [JournalEntryProjection],
        currentUserID: UUID?,
        dataManager: DataManager,
        onComposeDraft: @escaping (SipDraft) -> Void,
        showsPhase2Tools: Bool
    ) {
        self.entries = entries
        self.currentUserID = currentUserID
        self.dataManager = dataManager
        self.onComposeDraft = onComposeDraft
        self.showsPhase2Tools = showsPhase2Tools
        var initial = JournalBookmarkDisplay(confirmed: Set(entries.filter(\.isBookmarked).map(\.id)))
#if DEBUG
        if MugshotLaunchEnvironment.isUITesting, currentUserID == nil,
           ProcessInfo.processInfo.arguments.contains("--journal-bookmark-states"),
           let first = entries.first, let second = entries.dropFirst().first {
            _ = initial.begin(first.id)
            _ = initial.begin(second.id)
            initial.finish(second.id, succeeded: false)
        }
#endif
        _bookmarks = State(initialValue: initial)
    }

    private var filteredEntries: [JournalEntryProjection] {
        entries
            .filter { entry in
                switch selection {
                case .all: return true
                case .cafe: return entry.context == .cafe
                case .home: return entry.context == .home
                case .recipes: return entry.context == .recipe
                }
            }
            .filter { entry in
                guard let selectedCoffeeBagID else { return true }
                return entry.summary.visit.homeCoffeeBagID == selectedCoffeeBagID
            }
            .filter { !showsBookmarksOnly || bookmarks.confirmed.contains($0.id) }
            .filter { $0.matches(query) }
            .sorted { $0.date > $1.date }
    }

    private var coffeeBagOptions: [JournalCoffeeBagOption] {
        var labels: [UUID: String] = [:]
        for entry in entries {
            guard let id = entry.summary.visit.homeCoffeeBagID else { continue }
            let details = entry.summary.visit.structuredBrewDetails
            labels[id] = details.coffeeBag?.displayName
                ?? details.beans?.remoteTrimmedNonEmpty
                ?? entry.summary.visit.drinkDisplayName
        }
        return labels.map(JournalCoffeeBagOption.init(id:label:))
            .sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    private var timelineGroups: [JournalArchiveMonthGroup] {
        let calendar = Calendar.current
        return Dictionary(grouping: filteredEntries) { entry in
            calendar.date(from: calendar.dateComponents([.year, .month], from: entry.date)) ?? entry.date
        }
        .map { JournalArchiveMonthGroup(month: $0.key, entries: $0.value.sorted { $0.date > $1.date }) }
        .sorted { $0.month > $1.month }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    JournalFilterBar(selection: $selection)

                    if !coffeeBagOptions.isEmpty,
                       selection == .all || selection == .home || selection == .recipes {
                        JournalCoffeeBagFilterBar(
                            options: coffeeBagOptions,
                            selection: $selectedCoffeeBagID
                        )
                    }

                    if showsPhase2Tools {
                        JournalArchiveModePicker(selection: $mode)
                    }

                    if filteredEntries.isEmpty {
                        archiveEmptyState
                    } else {
                        switch mode {
                        case .timeline:
                            ForEach(timelineGroups) { group in
                                JournalTimelineMonthSection(
                                    group: group,
                                    bookmarks: bookmarks,
                                    onSelect: { selectedVisit = $0.summary },
                                    onCafeTap: { selectedCafeRoute = $0.summary.canonicalCafeRoute },
                                    onToggleBookmark: toggleBookmark
                                )
                                if group.id != timelineGroups.last?.id {
                                    Divider()
                                        .overlay(Color.mugshotLine)
                                        .padding(.vertical, 4)
                                }
                            }
                        case .calendar:
                            JournalPhotoCalendar(
                                sips: filteredEntries.map(JournalSip.account),
                                open: { sip in
                                    if case .account(let entry) = sip { selectedVisit = entry.summary }
                                },
                                showList: { mode = .timeline }
                            )
                        case .map:
                            JournalMapSummaryView(
                                entries: filteredEntries,
                                onSelect: { selectedVisit = $0.summary }
                            )
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 30)
            }
            .background(Color.creamWhite)
            .navigationTitle("Your Journal")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Drinks, cafes, notes, equipment")
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: selection) { _, selection in
                if selection == .cafe {
                    selectedCoffeeBagID = nil
                }
            }
            .toolbar {
                MugshotToolbarAction(placement: .topBarLeading) {
                    Button {
                        showsBookmarksOnly.toggle()
                    } label: {
                        Image(systemName: showsBookmarksOnly ? "bookmark.fill" : "bookmark")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .foregroundColor(.mugshotSageText)
                    .accessibilityLabel(showsBookmarksOnly ? "Show all journal entries" : "Show bookmarked entries")
                }
                MugshotToolbarAction(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.mugshotSageText)
                }
            }
            .navigationDestination(
                isPresented: Binding(
                    get: { selectedVisit != nil },
                    set: { if !$0 { selectedVisit = nil } }
                )
            ) {
                if let visit = selectedVisit {
                    RemoteVisitDetailView(
                        visitId: visit.id,
                        initialSummary: visit,
                        currentUserId: currentUserID,
                        dataManager: dataManager,
                        onRepeat: { detail in
                            selectedVisit = nil
                            let draft = detail.summary.visit.journalContext == .recipe
                                ? SipDraft.brewAgain(from: detail, ownerUserID: currentUserID)
                                : SipDraft.repeatSip(from: detail.summary, ownerUserID: currentUserID)
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                onComposeDraft(draft)
                            }
                        }
                    )
                }
            }
            .sheet(item: $selectedCafeRoute) { route in
                if let cafe = route.cafe {
                    CafeDetailView(
                        cafe: cafe,
                        dataManager: dataManager,
                        initialDetent: .medium
                    )
                } else {
                    CanonicalCafeUnavailableView(cafeID: route.cafeID)
                }
            }
        }
    }

    @ViewBuilder
    private var archiveEmptyState: some View {
        if query.remoteTrimmedNonEmpty != nil {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        searchMessage.fixedSize()
                        Spacer(minLength: 0)
                        clearSearch.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        searchMessage
                        clearSearch
                    }
                }
                Text("Try a drink, cafe, note or piece of equipment. Your other filters still apply.")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if showsBookmarksOnly {
            ContentUnavailableView {
                Label("No bookmarks here", systemImage: "bookmark")
            } description: {
                Text("A bookmark keeps a sip easy to find in this view.")
            } actions: {
                Button("Show all journal entries") { showsBookmarksOnly = false }
                    .buttonStyle(SecondaryButtonStyle())
            }
        } else if selectedCoffeeBagID != nil {
            ContentUnavailableView {
                Label("No sips with this coffee", systemImage: "cup.and.saucer")
            } actions: {
                Button("Show all coffee") { selectedCoffeeBagID = nil }
                    .buttonStyle(SecondaryButtonStyle())
            }
        } else if entries.isEmpty, currentUserID == nil {
            ContentUnavailableView(
                "Your account archive",
                systemImage: "archivebox",
                description: Text("Sign in to browse sips saved to your account. Local entries stay in your Journal.")
            )
        } else {
            JournalEmptyState(filter: selection.rawValue)
        }
    }

    private var searchMessage: some View {
        Text("No matching sips")
            .font(.headline)
            .foregroundStyle(Color.espressoBrown)
            .accessibilityAddTraits(.isHeader)
    }

    private var clearSearch: some View {
        Button("Clear search") { query = "" }
            .buttonStyle(SecondaryButtonStyle())
    }

    private func toggleBookmark(_ entry: JournalEntryProjection) {
        guard let currentUserID, let value = bookmarks.begin(entry.id) else { return }
        Task { @MainActor in
            do {
                let client = try SupabaseClientProvider.shared.client()
                try await JournalService(client: client).setBookmarked(
                    value,
                    visitID: entry.id,
                    userID: currentUserID
                )
                bookmarks.finish(entry.id, succeeded: true)
            } catch {
                bookmarks.finish(entry.id, succeeded: false)
            }
        }
    }
}

/// Per-presentation state. An in-flight removal stays visible in the bookmarked
/// filter. Only a confirmed result changes the icon and filter membership.
struct JournalBookmarkDisplay {
    private(set) var confirmed: Set<UUID>
    private(set) var pending: Set<UUID> = []
    private(set) var failed: Set<UUID> = []

    init(confirmed: Set<UUID>) { self.confirmed = confirmed }

    mutating func begin(_ id: UUID) -> Bool? {
        guard pending.insert(id).inserted else { return nil }
        failed.remove(id)
        return !confirmed.contains(id)
    }

    mutating func finish(_ id: UUID, succeeded: Bool) {
        guard pending.remove(id) != nil else { return }
        if succeeded {
            if confirmed.contains(id) { confirmed.remove(id) } else { confirmed.insert(id) }
        } else {
            failed.insert(id)
        }
    }
}

private struct JournalCoffeeBagOption: Identifiable, Equatable {
    let id: UUID
    let label: String
}

private struct JournalCoffeeBagFilterBar: View {
    let options: [JournalCoffeeBagOption]
    @Binding var selection: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Coffee shelf")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("All coffee", id: nil)
                    ForEach(options) { option in
                        chip(option.label, id: option.id)
                    }
                }
            }
        }
        .accessibilityIdentifier("journal.coffeeBagFilter")
    }

    private func chip(_ title: String, id: UUID?) -> some View {
        Button {
            selection = id
        } label: {
            HStack(spacing: 5) {
                if selection == id {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(.subheadline.weight(selection == id ? .semibold : .regular))
            }
            .foregroundStyle(selection == id ? Color.foamWhite : Color.espressoBrown)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(selection == id ? Color.mugshotSageText : Color.sandBeige.opacity(0.56),
                        in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == id ? .isSelected : [])
    }
}

private struct JournalArchiveMonthGroup: Identifiable {
    let month: Date
    let entries: [JournalEntryProjection]

    var id: Date { month }
    var photoEntries: [JournalEntryProjection] {
        Array(entries.filter { $0.summary.visit.posterPhotoURL?.remoteTrimmedNonEmpty != nil }.prefix(8))
    }
}

private struct JournalTimelineMonthSection: View {
    let group: JournalArchiveMonthGroup
    let bookmarks: JournalBookmarkDisplay
    @Environment(\.dynamicTypeSize) private var textSize
    let onSelect: (JournalEntryProjection) -> Void
    let onCafeTap: (JournalEntryProjection) -> Void
    let onToggleBookmark: (JournalEntryProjection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            let layout = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            layout {
                Text(group.month.formatted(.dateTime.month(.wide).year()))
                    .mugshotDisplay(size: 23)
                    .foregroundColor(.espressoBrown)
                    .accessibilityAddTraits(.isHeader)
                if !textSize.isAccessibilitySize { Spacer() }
                Text("\(group.entries.count) \(group.entries.count == 1 ? "memory" : "memories")")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
            }

            if !group.photoEntries.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(group.photoEntries) { entry in
                            Button { onSelect(entry) } label: {
                                JournalPhotoCaption(entry: entry)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Open \(entry.summary.visit.drinkDisplayName) from \(entry.date.formatted(date: .abbreviated, time: .omitted))")
                        }
                    }
                }
            }

            ForEach(group.entries) { entry in
                RemoteJournalRow(
                    visit: entry.summary,
                    ownerRatings: SipCardRatings(entry: entry),
                    onOpen: { onSelect(entry) },
                    onCafeTap: { onCafeTap(entry) },
                    bookmarks: bookmarks,
                    onToggleBookmark: { onToggleBookmark(entry) }
                )
                .contextMenu {
                    Button { onToggleBookmark(entry) } label: {
                        Label(
                            bookmarks.confirmed.contains(entry.id) ? "Remove Bookmark" : "Bookmark Sip",
                            systemImage: bookmarks.confirmed.contains(entry.id) ? "bookmark.slash" : "bookmark"
                        )
                    }
                    .disabled(bookmarks.pending.contains(entry.id))
                }
            }
        }
    }
}

private enum JournalArchiveMode: String, CaseIterable, Identifiable {
    case timeline = "Timeline"
    case calendar = "Calendar"
    case map = "Map"

    var id: String { rawValue }
}

private struct JournalArchiveModePicker: View {
    @Binding var selection: JournalArchiveMode

    var body: some View {
        MugshotSegmentedControl(
            options: JournalArchiveMode.allCases,
            selection: $selection,
            title: { $0.rawValue }
        )
        .accessibilityHint("Choose timeline, calendar, or map")
    }
}

private struct JournalMapSummaryView: View {
    let entries: [JournalEntryProjection]
    let onSelect: (JournalEntryProjection) -> Void

    private var mappedEntries: [JournalEntryProjection] {
        entries.filter { $0.summary.cafe?.latitude != nil && $0.summary.cafe?.longitude != nil }
    }

    var body: some View {
        VStack(spacing: 14) {
            if mappedEntries.isEmpty {
                Text("Cafe sips with saved locations will appear here.")
                    .font(.body)
                    .foregroundColor(.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .cardStyle()
            } else {
                Map {
                    ForEach(mappedEntries) { entry in
                        if let latitude = entry.summary.cafe?.latitude,
                           let longitude = entry.summary.cafe?.longitude {
                            Annotation(
                                entry.summary.locationTitle,
                                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                            ) {
                                Button { onSelect(entry) } label: {
                                    Image(systemName: "cup.and.saucer.fill")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(.foamWhite)
                                        .frame(width: 36, height: 36)
                                        .background(Color.mugshotSageText, in: Circle())
                                        .overlay(Circle().stroke(Color.foamWhite, lineWidth: 2))
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("Open \(entry.summary.visit.drinkDisplayName) at \(entry.summary.locationTitle)")
                            }
                        }
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .frame(height: 360)
                .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.heroCard, style: .continuous))

                Text("\(mappedEntries.count) located cafe sip\(mappedEntries.count == 1 ? "" : "s")")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.secondaryText)
            }
        }
    }
}

struct JournalFilterBar: View {
    @Binding var selection: JournalTabView.JournalFilter
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize >= .xxLarge {
                ScrollViewReader { reader in
                    ScrollView(.horizontal, showsIndicators: false) {
                        filters
                    }
                    .onChange(of: selection, initial: true) { _, selected in
                        reader.scrollTo(selected, anchor: .center)
                    }
                }
            } else {
                filters
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ScaledMetric(relativeTo: .subheadline) private var filterSize: CGFloat = 14

    private var filters: some View {
        HStack(spacing: 0) {
            ForEach(JournalTabView.JournalFilter.allCases) { filter in
                Button {
                    selection = filter
                } label: {
                    Text(filter.rawValue)
                        .font(.system(size: filterSize, weight: selection == filter ? .semibold : .medium))
                        .foregroundStyle(selection == filter ? Color.espressoBrown : Color.roastBrown)
                        .padding(.horizontal, textSize >= .xxLarge ? 12 : 3)
                        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 36)
                        .padding(.vertical, textSize.isAccessibilitySize ? 6 : 0)
                        .background(selection == filter ? Color.mugshotMint : Color.clear, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == filter ? .isSelected : [])
                .id(filter)
            }
        }
        .padding(.horizontal, 3)
        .background(Color.sandBeige.opacity(0.86), in: Capsule().inset(by: 1))
    }
}

private struct RemoteJournalFeatureCard: View {
    let visit: RemoteVisitSummary

    private var details: BrewDetails { visit.visit.structuredBrewDetails }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Group {
                if visit.visit.posterPhotoURL != nil {
                    RemotePhotoImageView(
                        urlString: visit.visit.posterPhotoURL,
                        placeholderSystemName: "cup.and.saucer.fill",
                        contentMode: .fill
                    )
                } else {
                    RemoteVisitNoPhotoThumbnail(
                        usesMugsyFallback: visit.usesMugsyPhotoFallback,
                        stableID: visit.id.uuidString
                    )
                }
            }
            .frame(width: 118, height: 205)
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))

            VStack(alignment: .leading, spacing: 8) {
                Label(contextLabel, systemImage: visit.visit.journalContext.systemImage)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.mugshotSage)

                Text(details.recipeDisplayName ?? visit.visit.drinkDisplayName)
                    .mugshotDisplay(size: 22)
                    .foregroundColor(.espressoBrown)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                if let extraction = details.extractionSummary {
                    Label(extraction, systemImage: "timer")
                        .journalFactStyle()
                }

                if let origin = journalOriginLine {
                    Label(origin, systemImage: "globe.americas.fill")
                        .journalFactStyle()
                }

                if let method = visit.visit.brewMethod?.remoteTrimmedNonEmpty {
                    Label(method, systemImage: "drop.fill")
                        .journalFactStyle()
                }

                if let equipment = visit.visit.equipment?.remoteTrimmedNonEmpty {
                    Label(equipment, systemImage: "dial.high.fill")
                        .journalFactStyle()
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                if let note = visit.visit.trimmedNotes ?? visit.visit.caption.remoteTrimmedNonEmpty {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundColor(.secondaryText)
                        .lineLimit(3)
                }

                Label(visit.visit.backendVisibilityLabel, systemImage: visibilityIcon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.tertiaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 205, alignment: .topLeading)
        }
        .padding(12)
        .background(Color.sandBeige.opacity(0.38))
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var contextLabel: String {
        switch visit.visit.journalContext {
        case .cafe: return "Cafe Sip · \(visit.locationTitle)"
        case .home: return "Home Brew"
        case .elsewhere: return visit.locationTitle
        case .recipe: return "Recipe"
        }
    }

    private var journalOriginLine: String? {
        [details.roastLevel?.remoteTrimmedNonEmpty, details.beanOrigin?.remoteTrimmedNonEmpty]
            .compactMap { $0 }
            .joined(separator: " · ")
            .remoteTrimmedNonEmpty
    }

    private var visibilityIcon: String {
        switch visit.visit.visibility.lowercased() {
        case "private": return "lock.fill"
        case "friends": return "person.2.fill"
        default: return "globe.americas.fill"
        }
    }
}

struct RemoteJournalRow: View {
    let visit: RemoteVisitSummary
    var ownerRatings: SipCardRatings?
    var onOpen: (() -> Void)? = nil
    var onCafeTap: (() -> Void)? = nil
    var bookmarks: JournalBookmarkDisplay?
    var onToggleBookmark: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            JournalMemory(
                date: visit.visit.createdAtDate,
                context: visit.visit.journalContext,
                audience: ownerRatings != nil ? VisitVisibility(v3DatabaseValue: visit.visit.visibility) : nil,
                score: visit.displayedMugshotScore,
                ownerRatings: ownerRatings,
                drink: visit.visit.drinkDisplayName,
                place: visit.locationTitle,
                locality: ownerRatings != nil ? visit.locationSubtitle : nil,
                caption: ownerRatings != nil ? consumerPreviewCaption(visit.visit.caption) : nil,
                onOpen: onOpen,
                onCafeTap: onCafeTap,
                cafeIdentifier: "journal.cafe.\(visit.canonicalCafeRoute?.cafeID.uuidString ?? visit.id.uuidString)"
            ) {
                if let poster = visit.photoURLs.first {
                    RemotePhotoImageView(urlString: poster, placeholderSystemName: "photo.on.rectangle")
                } else {
                    RemoteVisitNoPhotoThumbnail(
                        usesMugsyFallback: visit.usesMugsyPhotoFallback,
                        stableID: visit.id.uuidString
                    )
                }
            }
            .onTapGesture { onOpen?() }

            HStack(spacing: 14) {
                if let bookmarks, let onToggleBookmark {
                    let marked = bookmarks.confirmed.contains(visit.id)
                    let pending = bookmarks.pending.contains(visit.id)
                    Button(action: onToggleBookmark) {
                        Group {
                            if pending {
                                ProgressView()
                            } else {
                                Image(systemName: marked ? "bookmark.fill" : "bookmark")
                                    .font(.body.weight(.semibold))
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.mugshotSageText)
                    .buttonStyle(.plain)
                    .disabled(pending)
                    .accessibilityLabel(pending ? "Updating bookmark" : (marked ? "Remove bookmark" : "Bookmark sip"))
                    .accessibilityAddTraits(marked ? .isSelected : [])
                }

                Spacer(minLength: 0)
                if let onOpen {
                    Button(action: onOpen) {
                        Label("Open", systemImage: "arrow.up.right")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.mugshotSageText)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(visit.visit.drinkDisplayName)")
                    .accessibilityHint("Opens this Mugshot")
                }
            }
            if bookmarks?.failed.contains(visit.id) == true {
                Label("Couldn’t update this bookmark. Tap the bookmark to try again.", systemImage: "exclamationmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
    }
}

private extension RemoteVisitSummary {
    var canonicalCafeRoute: CanonicalCafeRoute? {
        guard visit.journalContext == .cafe,
              let cafeID = visit.cafeId ?? cafe?.id else { return nil }
        return CanonicalCafeRoute(cafeID: cafeID, cafe: cafe?.localCafe())
    }
}

struct JournalEmptyState: View {
    let filter: String
    var onAdd: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            MugsyModelView(configuration: MugsyPlacement.journalEmpty.configuration)
                .frame(width: 104, height: 104)
                .accessibilityHidden(true)
            Text(filter == "All" ? "Your journal starts with a sip" : "No \(filter.lowercased()) entries yet")
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundColor(.espressoBrown)
            Text("Capture the drink, the moment, and the details you want to remember.")
                .font(.body)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
            if let onAdd {
                Button("New journal entry", action: onAdd)
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
    }
}

private struct TasteIdentityJournalSection: View {
    let summary: TasteIdentitySummary
    let signals: [RemoteTasteSignal]
    let entries: [JournalEntryProjection]
    let onChange: (RemoteTasteSignal, TasteSignalOwnerState, String?) async -> Bool
    @State private var selectedSignal: RemoteTasteSignal?

    private var recentEntries: [JournalEntryProjection] {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) else { return entries }
        return entries.filter { $0.date >= cutoff }
    }

    private var locatedEntries: [JournalEntryProjection] {
        entries.filter { $0.summary.cafe?.latitude != nil && $0.summary.cafe?.longitude != nil }
    }

    private var uniqueLocatedCafeCount: Int {
        Set(locatedEntries.compactMap { $0.summary.cafe?.id }).count
    }

    private var bloomSamples: [TasteBloomSample] {
        let durable = signals.filter(\.isDurableClaim)
        if !durable.isEmpty {
            return durable.map {
                TasteBloomSample(
                    label: $0.displayAttribute,
                    value: MugshotMotion.normalized($0.confidence),
                    support: $0.supportCount
                )
            }
        }

        let confidence = min(0.72, 0.24 + Double(recentEntries.count) * 0.06)
        return summary.descriptors.enumerated().map { index, descriptor in
            TasteBloomSample(
                label: descriptor,
                value: max(0.22, confidence - Double(index) * 0.07),
                support: recentEntries.count
            )
        }
    }

    private var bloomConfidence: Double {
        let durable = signals.filter(\.isDurableClaim)
        if !durable.isEmpty {
            return durable.map(\.confidence).reduce(0, +) / Double(durable.count)
        }
        return min(0.68, Double(recentEntries.count) / 10)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Taste Passport")
                    .mugshotDisplay(size: 28)
                    .foregroundColor(.espressoBrown)
                Spacer()
                Text(summary.isForming ? "Still forming" : "One of 512 title combinations")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.mugshotSage)
            }

            HStack(alignment: .top, spacing: 14) {
                MugshotTasteBloom(
                    samples: bloomSamples,
                    confidence: bloomConfidence,
                    size: 104
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(summary.title)
                        .font(.system(size: 22, weight: .bold, design: .serif))
                        .foregroundColor(.espressoBrown)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(summary.descriptors, id: \.self) { descriptor in
                                Text(descriptor)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.mugshotSage)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(Color.mugshotMint.opacity(0.34), in: Capsule())
                            }
                        }
                    }
                    Text(summary.description)
                        .font(.system(size: 13))
                        .foregroundColor(.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text("Your passport grows from your journal history. The last 90 days keep the picture current without turning taste into a score.")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                identityFact(
                    value: "\(recentEntries.count)",
                    label: "sips · 90 days",
                    icon: "clock.fill"
                )
                identityFact(
                    value: "\(uniqueLocatedCafeCount)",
                    label: uniqueLocatedCafeCount == 1 ? "cafe on your map" : "cafes on your map",
                    icon: "map.fill"
                )
            }

            if !locatedEntries.isEmpty {
                TasteIdentityFootprint(entries: locatedEntries)
            }

            if signals.filter(\.isDurableClaim).isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(summary.patterns) { pattern in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: pattern.systemImage)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(.mugshotSage)
                                .frame(width: 18)
                            Text(pattern.text)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.secondaryText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 8)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(signals.filter(\.isDurableClaim).prefix(5)) { signal in
                        Button {
                            selectedSignal = signal
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: signal.systemImage)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.mugshotSage)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(signal.claimText)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.espressoBrown)
                                    Text(signal.evidenceSummary)
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondaryText)
                                }
                                Spacer(minLength: 6)
                                Image(systemName: "info.circle")
                                    .foregroundColor(.mugshotSage)
                            }
                            .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .sheet(item: $selectedSignal) { signal in
            TasteSignalEvidenceView(
                signal: signal,
                entries: entries.filter { signal.evidenceVisitIDs.contains($0.id) },
                onChange: onChange
            )
        }
    }

    private func identityFact(value: String, label: String, icon: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.mugshotSage)
                .frame(width: 30, height: 30)
                .background(Color.mugshotMint.opacity(0.44), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 16, weight: .bold, design: .serif))
                    .foregroundColor(.espressoBrown)
                Text(label)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color.sandBeige.opacity(0.38), in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct TasteIdentityFootprint: View {
    let entries: [JournalEntryProjection]

    private var mapEntries: [JournalEntryProjection] {
        var seen: Set<UUID> = []
        return entries.filter { entry in
            guard let cafeID = entry.summary.cafe?.id else { return false }
            return seen.insert(cafeID).inserted
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Your coffee footprint")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(.espressoBrown)
                Spacer()
                Text("Personal, not ranked")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.mugshotSage)
            }

            Map {
                ForEach(mapEntries) { entry in
                    if let latitude = entry.summary.cafe?.latitude,
                       let longitude = entry.summary.cafe?.longitude {
                        Marker(
                            entry.summary.locationTitle,
                            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                        )
                        .tint(Color.mugshotSage)
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .frame(height: 156)
            .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.card, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityLabel("Map of \(MugshotCount.cafes(mapEntries.count)) in your journal")
        }
    }
}

private struct TasteSignalEvidenceView: View {
    let signal: RemoteTasteSignal
    let entries: [JournalEntryProjection]
    let onChange: (RemoteTasteSignal, TasteSignalOwnerState, String?) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var correctedLabel = ""
    @State private var isSaving = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(signal.signalType.title, systemImage: signal.systemImage)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.mugshotSage)
                        Text(signal.claimText)
                            .mugshotDisplay(size: 28)
                            .foregroundColor(.espressoBrown)
                        Text(signal.evidenceSummary + ". Mugshot requires at least three before showing this pattern.")
                            .font(.system(size: 14))
                            .foregroundColor(.secondaryText)
                    }

                    if signal.signalType == .orderPreference {
                        Text("This describes what you tend to order. It does not claim that a specific drink tasted sweet, bitter, acidic, or clear.")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.espressoBrown.opacity(0.76))
                            .padding(14)
                            .background(Color.mugshotMint.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Journal evidence")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.espressoBrown)
                        ForEach(entries) { entry in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.summary.visit.drinkDisplayName)
                                        .font(.system(size: 14, weight: .semibold))
                                    Text("\(entry.summary.locationTitle) · \(entry.date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.system(size: 11))
                                        .foregroundColor(.secondaryText)
                                }
                                Spacer()
                                if signal.signalType == .sensoryEvaluation,
                                   let score = entry.summary.visit.orderedRatingScores.first(where: {
                                       $0.name.lowercased().replacingOccurrences(of: " ", with: "_") == signal.attribute
                                   })?.score {
                                    Text(String(format: "%.1f", score))
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(.mugshotSage)
                                }
                            }
                            .padding(12)
                            .cardStyle()
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Make it yours")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(.espressoBrown)
                        TextField("A label that feels right", text: $correctedLabel)
                            .textFieldStyle(.roundedBorder)
                        Button("Use my wording") {
                            Task { await save(.corrected, label: correctedLabel) }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(correctedLabel.remoteTrimmedNonEmpty == nil || isSaving)

                        Button("This is not me", role: .destructive) {
                            Task { await save(.dismissed, label: nil) }
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .disabled(isSaving)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12))
                            .foregroundColor(.red)
                    }
                }
                .padding(20)
            }
            .background(Color.creamWhite)
            .navigationTitle("Why Mugshot thinks this")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @MainActor
    private func save(_ state: TasteSignalOwnerState, label: String?) async {
        isSaving = true
        errorMessage = nil
        let succeeded = await onChange(signal, state, label)
        isSaving = false
        if succeeded {
            dismiss()
        } else {
            errorMessage = "That change did not save. Please try again."
        }
    }
}

private extension View {
    func journalFactStyle() -> some View {
        font(.system(size: 11, weight: .medium))
            .foregroundColor(.secondaryText)
            .lineLimit(1)
    }
}
