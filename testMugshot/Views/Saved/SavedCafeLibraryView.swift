import SwiftUI

struct SavedTabView: View {
    @ObservedObject var dataManager: DataManager
    var dockHeight: CGFloat = 0
    var onLogVisitRequested: ((Cafe) -> Void)? = nil
    var onAuthenticationRequired: ((_ title: String, _ message: String) -> Void)? = nil

    var onComposeRecipe: ((SipDraft) -> Void)?
    @State private var recipesOpen = false
    @State private var importedRecipe: RecipeShelfRoute?
    @EnvironmentObject private var authModel: AppAuthModel
    @EnvironmentObject private var tabCoordinator: TabCoordinator
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @StateObject private var mutationCoordinator = CafeStateMutationCoordinator()

    @State private var selectedSection: SavedLibrarySection = .cafes
    @Namespace private var categoryAnimation
    @State private var selectedCategory: SavedCafeCategory = .favorites
    @State private var searchText = ""
    @State private var filtersByCategory: [SavedCafeCategory: SavedCafeFilters] = [:]
    @FocusState private var searchFocused: Bool
    @State private var narrowControls = false
    @ScaledMetric(relativeTo: .subheadline) private var compactRowWidth: CGFloat = 348
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @Environment(\.horizontalSizeClass) private var widthClass
    private var reduceMotion: Bool { motionOverride ?? systemReduceMotion }
    @State private var activeSheet: SavedLibrarySheet?
    @State private var isLoading = false
    @State private var loadError: String?
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @State private var loadedRevision: Int?
    @State private var lastRefresh: Date?
    @State private var coverURLs: [UUID: String] = [:]
    @State private var pendingRows: [UUID: Cafe] = [:]
    @State private var feedback: SavedLibraryFeedback?
    @State private var feedbackTask: Task<Void, Never>?
#if DEBUG
    @State private var auditRetrySucceeded = false
    @State private var showingPostImports = false
#endif

    @AppStorage("saved.library.sort") private var sortRaw = SavedCafeSort.recentActivity.rawValue
    @AppStorage("saved.library.density") private var densityRaw = SavedCafeDensity.cards.rawValue
    @AppStorage(RoadmapFeatureFlags.phase4LightweightFriends) private var phase4LightweightFriends = true

    private var sort: SavedCafeSort {
        get { SavedCafeSort(rawValue: sortRaw) ?? .recentActivity }
        nonmutating set { sortRaw = newValue.rawValue }
    }

    private var density: SavedCafeDensity {
        get { SavedCafeDensity(rawValue: densityRaw) ?? .cards }
        nonmutating set { densityRaw = newValue.rawValue }
    }

    private var filters: SavedCafeFilters {
        filtersByCategory[selectedCategory] ?? .init()
    }

    private var query: SavedCafeLibraryQuery {
        .init(category: selectedCategory, searchText: searchText, sort: sort, filters: filters)
    }

    private func applyFilters(_ value: SavedCafeFilters) {
        searchFocused = false
        guard filters != value else { return }
        MugshotHaptic.selection.play()
        filtersByCategory[selectedCategory] = value
    }

    private var remotePins: [RemoteMapPin] {
        guard let userID = authModel.authenticatedUser?.id else { return [] }
        return dataManager.personalMapSnapshot(for: userID)?.pins ?? []
    }

    private var remoteCities: [UUID: String] {
        remotePins.reduce(into: [:]) { $0[$1.id] = $1.cafe.city }
    }

    /// Keep the original row during Undo, in the category it belonged to.
    /// Apply the same search and filters to the preview and the visible rows.
    private var libraryCafes: [Cafe] {
        let cafes = dataManager.personalLibraryCafes
        guard !pendingRows.isEmpty else { return cafes }
        return cafes.filter { pendingRows[$0.id] == nil } + pendingRows.values
    }

    private var projectedCafes: [Cafe] {
        SavedCafeLibraryProjector.project(
            cafes: libraryCafes,
            visits: dataManager.appData.visits,
            query: query,
            remoteActivityDates: remotePins.reduce(into: [:]) { $0[$1.id] = $1.lastActivityAt },
            remoteCities: remoteCities
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if selectedSection == .cafes {
                    cafeLibrary
                } else if let currentUserID = authModel.authenticatedUser?.id {
                    savedHeader(count: nil)
                    recipesRow

                    if showsSectionPicker {
                        savedSectionPicker
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                    }

                    ScrollView {
                        SharedCafeListsView(dataManager: dataManager, currentUserID: currentUserID)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, DesignSystem.Space.xl)
                    }
                }
            }
            .frame(maxWidth: 712)
            .frame(maxWidth: .infinity)
            .background(Color.creamWhite)
            .accessibilityHidden(recipesOpen)
            .onChange(of: selectedCategory) { _, _ in searchFocused = false }
            .onChange(of: sortRaw) { _, _ in searchFocused = false }
            .onChange(of: densityRaw) { _, _ in searchFocused = false }
            .onChange(of: selectedSection) { _, _ in searchFocused = false }
            .onChange(of: tabIsActive) { _, active in
                if !active { searchFocused = false }
            }
            .toolbar(.hidden, for: .navigationBar)
            .task(id: "\(authModel.authenticatedUser?.id.uuidString ?? "guest")-\(dataManager.journalRevision)-\(tabIsActive)") {
                guard tabIsActive else { return }
                if let lastRefresh, Date().timeIntervalSince(lastRefresh) < 60, loadedRevision == dataManager.journalRevision { return }
                if authModel.authenticatedUser == nil { selectedSection = .cafes }
                await refreshLibrary()
            }
        }
        .allowsHitTesting(!recipesOpen)
        .opacity(recipesOpen ? 0 : 1)
        .overlay {
            // Stay inside Saved so the tab bar, cafe filters and return position
            // survive a visit to Recipes or a round trip to the sip composer.
            if recipesOpen {
                let owner = LocalAccountScope.forUserID(authModel.authenticatedUser?.id)
                RecipeLibraryView(owner: owner, origin: "Saved", initialRoute: importedRecipe,
                                  onClose: { importedRecipe = nil; recipesOpen = false },
                                  onCompose: openRecipeDraft) { use in
                    openRecipeDraft(use.draft(ownerID: owner.userID))
                }.id(owner)
            }
        }
        .onChange(of: authModel.authenticatedUser?.id) { _, _ in
            recipesOpen = false
            importedRecipe = nil
            activeSheet = nil
            searchText = ""
            filtersByCategory = [:]
            feedbackTask?.cancel()
            feedback = nil
            pendingRows = [:]
        }
        #if DEBUG
        .sheet(isPresented: $showingPostImports) {
            SocialImportsView(owner: .forUserID(authModel.authenticatedUser?.id), openRecipe: { id in
                let store = HomeRecipeWorkspaceStore.shared
                guard store.scope == .forUserID(authModel.authenticatedUser?.id),
                      let ref = store.workspace.record(id)?.reference else { return }
                importedRecipe = .detail(ref)
                showingPostImports = false
                recipesOpen = true
            })
        }
        #endif
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .filters:
                SavedCafeFiltersView(
                    query: query,
                    entries: SavedCafeLibraryProjector.entries(cafes: libraryCafes, visits: dataManager.appData.visits,
                                                               query: query, remoteCities: remoteCities),
                    apply: applyFilters
                )
                .environment(\.dynamicTypeSize, dynamicTypeSize)
            case .detail(let cafe):
                CafeDetailView(
                    cafe: cafe,
                    dataManager: dataManager,
                    initialDetent: dynamicTypeSize.isAccessibilitySize ? .large : .medium,
                    onLogVisitRequested: onLogVisitRequested,
                    onAuthenticationRequired: onAuthenticationRequired
                )
                .environment(\.dynamicTypeSize, dynamicTypeSize)
            case .lists(let cafe):
                CafeListMembershipSheet(
                    cafe: cafe,
                    dataManager: dataManager,
                    onAuthenticationRequired: onAuthenticationRequired
                )
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let feedback {
                SavedLibraryFeedbackBar(
                    feedback: feedback,
                    isSyncing: feedback.cafe.map { mutationCoordinator.isSyncing($0.id) } ?? false,
                    onUndo: undoFeedback
                )
                .frame(maxWidth: 600)
                .padding(.horizontal, 16)
                .padding(.bottom, DesignSystem.Space.sm)
                .transition(.opacity)
                .zIndex(3)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: dockHeight).allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var savedSectionPicker: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                accessibilitySelectionMenu(
                    selection: sectionSelection,
                    options: SavedLibrarySection.allCases,
                    title: "Saved section",
                    label: { $0.rawValue }
                )
            } else {
                HStack(spacing: 24) {
                    ForEach(SavedLibrarySection.allCases, id: \.self) { section in
                        let selected = selectedSection == section
                        Button {
                            withAnimation(reduceMotion ? nil : DesignSystem.Motion.fast) {
                                sectionSelection.wrappedValue = section
                            }
                        } label: {
                            Text(section.rawValue)
                                .font(.body.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.mugshotSageText : Color.roastBrown)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    if selected {
                                        Capsule().fill(Color.mugshotSageText).frame(height: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .bottom) { Divider() }
                .accessibilityElement(children: .contain)
            }
        }
        .accessibilityIdentifier("saved.section")
    }

    private var showsSectionPicker: Bool {
        guard phase4LightweightFriends else { return false }
        if authModel.authenticatedUser != nil { return true }
#if DEBUG
        return MugshotLaunchEnvironment.savedAuditScenario != nil
#else
        return false
#endif
    }

    private var sectionSelection: Binding<SavedLibrarySection> {
        Binding(
            get: { selectedSection },
            set: { section in
#if DEBUG
                if MugshotLaunchEnvironment.savedAuditScenario != nil,
                   authModel.authenticatedUser == nil,
                   section == .lists {
                    return
                }
#endif
                selectedSection = section
            }
        )
    }

    private func openRecipeDraft(_ draft: SipDraft) {
        onComposeRecipe?(draft)
    }

    @ViewBuilder private var recipesRow: some View {
        #if DEBUG
        if RoadmapFeatureFlags.shareEnabled {
            SocialImportsRow(owner: .forUserID(authModel.authenticatedUser?.id)) { showingPostImports = true }
                .padding(.horizontal, 16)
        }
        #endif
        if RoadmapFeatureFlags.libraryEnabled, onComposeRecipe != nil {
            RecipeLibraryRow(owner: .forUserID(authModel.authenticatedUser?.id)) {
                searchFocused = false
                recipesOpen = true
            }
        }
    }

    @ViewBuilder private func cafeCount(_ count: Int) -> some View {
        if count > 0 || (!displayedIsLoading && displayedLoadError == nil) {
            Text(MugshotCount.cafes(count))
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .accessibilityValue("Shown")
        }
    }

    private func savedHeader(count: Int?) -> some View {
        MugshotScreenHeader("Saved") {
            #if DEBUG
            if RoadmapFeatureFlags.shareEnabled {
                Button {
                    searchFocused = false
                    showingPostImports = true
                } label: {
                    Label("Import", systemImage: "square.and.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.mugshotSageText)
                .accessibilityLabel("Import a post")
                .accessibilityIdentifier("saved.import")
            } else if let count {
                cafeCount(count)
            }
            #else
            if let count { cafeCount(count) }
            #endif
        }
    }

    private func cafeHeading(_ projected: [Cafe]) -> some View {
        // A removed row stays visible while Undo is offered. It should not
        // become a pin, even during that short window.
        let cafes = projected.filter { pendingRows[$0.id] == nil }
        let mappedCount = cafes.count(where: SavedMapSelection.canPlot)
        let ownerID = authModel.authenticatedUser?.id ?? dataManager.appData.currentUser?.id
        let stack = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return stack {
            Text("My cafes")
                .mugshotDisplay(size: 24)
                .foregroundStyle(Color.espressoBrown)
                .accessibilityAddTraits(.isHeader)
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 4) }
            Button {
                searchFocused = false
                tabCoordinator.showSavedCafesOnMap(cafes: cafes, category: selectedCategory, ownerID: ownerID)
            } label: {
                Label(mappedCount < cafes.count ? "Map · \(mappedCount)" : "Map", systemImage: "map")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 34)
                    .background(mappedCount == 0 ? Color.sandBeige : Color.mugshotMint.opacity(0.32), in: Capsule())
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(mappedCount == 0 ? Color.secondaryText : Color.mugshotSageText)
            .disabled(mappedCount == 0)
            .accessibilityLabel("Show cafes on Map")
            .accessibilityValue(MugshotCount.cafes(mappedCount))
            .accessibilityHint(mappedCount == 0 ? "No matching cafes have a map location." : "Shows matching cafes with a map location.")
            .accessibilityIdentifier("saved.showMap")
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 5)
    }

    private var cafeLibrary: some View {
        let projectedCafes = self.projectedCafes
        return ScrollView {
            LazyVStack(spacing: 0, pinnedViews: dynamicTypeSize.isAccessibilitySize ? [] : [.sectionHeaders]) {
                savedHeader(count: projectedCafes.count)
                recipesRow
                Section {
                    cafeHeading(projectedCafes)
                    cafeLibraryControls(count: projectedCafes.count)

                    if let displayedLoadError {
                        InlineSavedLibraryStatus(
                            systemImage: "wifi.exclamationmark",
                            message: cachedStatusMessage(error: displayedLoadError),
                            actionTitle: "Retry"
                        ) {
                            retryRefresh()
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    } else if displayedIsLoading, !projectedCafes.isEmpty {
                        InlineSavedLibraryStatus(
                            systemImage: "arrow.triangle.2.circlepath",
                            message: "Refreshing your cafe library…"
                        )
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    }

                    if displayedIsLoading, projectedCafes.isEmpty {
                        VStack(spacing: 12) {
                            ForEach(0..<3, id: \.self) { _ in
                                SavedCafeCardPlaceholder(density: density)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Loading saved cafes")
                    } else if projectedCafes.isEmpty {
                        if displayedLoadError == nil || !filters.selected.isEmpty || !searchText.isEmpty {
                            emptyState.padding(.horizontal, 16)
                        }
                    } else {
                        ForEach(projectedCafes) { cafe in
                            cafeLibraryRow(cafe)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 12)
                        }
                    }
                } header: {
                    if showsSectionPicker {
                        savedSectionPicker
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color.creamWhite)
                            .zIndex(2)
                    }
                }
            }
            .padding(.bottom, DesignSystem.Space.sm)
            .accessibilityElement(children: tabIsActive ? .contain : .ignore)
            .accessibilityHidden(!tabIsActive)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await refreshLibrary() }
        .accessibilityIdentifier("saved.cafeLibrary.scroll")
    }

    private func cafeLibraryControls(count: Int) -> some View {
        VStack(spacing: 0) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    accessibilitySelectionMenu(
                        selection: $selectedCategory,
                        options: SavedCafeCategory.allCases,
                        title: "Cafe category",
                        label: { $0.rawValue }
                    )
                    .accessibilityIdentifier("saved.category.menu")
                } else if dynamicTypeSize >= .xLarge {
                    ScrollViewReader { reader in
                        ScrollView(.horizontal, showsIndicators: false) {
                            categoryPills
                        }
                        .onChange(of: selectedCategory, initial: true) { _, category in
                            reader.scrollTo(category, anchor: .center)
                        }
                    }
                } else {
                    categoryPills
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            VStack(spacing: 0) {
                // Keep a single search field alive while the query changes.
                // Its text and clear button must never determine the layout.
                let accessible = dynamicTypeSize.isAccessibilitySize
                let stack = narrowControls || accessible || searchFocused || !searchText.isEmpty
                let row = stack ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                row {
                    searchAndFilter
                    if accessible {
                        filterButton(count: count)
                        libraryControls
                    } else {
                        HStack(spacing: 8) {
                            filterButton(count: count)
                            if stack { Spacer(minLength: 0) }
                            libraryControls
                        }
                        .fixedSize(horizontal: !stack, vertical: true)
                    }
                }
                .onGeometryChange(for: Bool.self) { proxy in
                    proxy.size.width < compactRowWidth + (widthClass == .regular ? 180 : 0)
                } action: { narrowControls = $0 }
                if !filters.selected.isEmpty {
                    SavedCafeAppliedFilters(filters: filters, resultCount: count, change: applyFilters)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    private var categoryPills: some View {
        HStack(spacing: 0) {
            ForEach(SavedCafeCategory.allCases) { category in
                let selected = category == selectedCategory
                Button {
                    selectedCategory = category
                } label: {
                    Text(category.rawValue)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.espressoBrown : Color.roastBrown)
                        .padding(.horizontal, dynamicTypeSize >= .xLarge ? 14 : 2)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selected {
                                Capsule().fill(Color.mugshotMint)
                                    .matchedGeometryEffect(id: "savedCategory", in: categoryAnimation)
                            }
                        }
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("saved.category.\(category.id)")
                .id(category)
            }
        }
        .animation(reduceMotion ? nil : DesignSystem.Motion.base, value: selectedCategory)
        .padding(.horizontal, 3)
        .background { Capsule().fill(Color.sandBeige.opacity(0.86)).padding(.vertical, 1) }
    }

    private func filterButton(count: Int) -> some View {
        SavedCafeFilterButton(count: filters.selected.count) {
            searchFocused = false
            MugshotHaptic.selection.play()
            activeSheet = .filters
        }
        .disabled(count == 0 && filters.selected.isEmpty)
        .accessibilityHint("Narrow this category")
    }

    @ViewBuilder
    private func cafeLibraryRow(_ cafe: Cafe) -> some View {
        if density == .cards || dynamicTypeSize.isAccessibilitySize {
            SavedCafeComfortableCard(
                cafe: currentCafe(cafe),
                dataManager: dataManager,
                communityImageURL: coverURLs[cafe.remoteCafeId ?? cafe.id],
                isSyncing: mutationCoordinator.isSyncing(cafe.id),
                onOpen: { activeSheet = .detail(cafe) },
                onFavorite: { toggleFavorite(cafe) },
                onWantToTry: { toggleWantToTry(cafe) },
                onLogSip: { onLogVisitRequested?(cafe) },
                onLists: { presentLists(for: cafe) },
                onShowMap: { showOnMap(cafe) },
                fullWidthActions: narrowControls
            )
        } else {
            SavedCafeCompactRow(
                cafe: currentCafe(cafe),
                dataManager: dataManager,
                communityImageURL: coverURLs[cafe.remoteCafeId ?? cafe.id],
                isSyncing: mutationCoordinator.isSyncing(cafe.id),
                onOpen: { activeSheet = .detail(cafe) },
                onFavorite: { toggleFavorite(cafe) },
                onWantToTry: { toggleWantToTry(cafe) },
                onLogSip: { onLogVisitRequested?(cafe) },
                onLists: { presentLists(for: cafe) },
                onShowMap: { showOnMap(cafe) }
            )
        }
    }

    private var searchAndFilter: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.roastBrown)
                .accessibilityHidden(true)
            TextField("Search your cafes", text: $searchText, prompt: Text("Search").foregroundColor(.roastBrown))
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 46)
                .foregroundColor(.inputText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
                .accessibilityIdentifier("saved.search")
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.roastBrown)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, searchText.isEmpty ? 8 : 4)
        .frame(minHeight: 48)
        .background(Color.foamWhite)
        .clipShape(RoundedRectangle(cornerRadius: DesignSystem.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DesignSystem.Radius.control).stroke(Color.mugshotLine))
    }

    private var libraryControls: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 4) {
                    sortMenu(accessibilityLayout: true)
                    densityMenu(accessibilityLayout: true)
                }
            } else if widthClass == .regular {
                HStack(spacing: 12) {
                    sortMenu(accessibilityLayout: false)
                    densityMenu(accessibilityLayout: false)
                }
            } else {
                HStack(spacing: 4) {
                    sortMenu(accessibilityLayout: false)
                    densityMenu(accessibilityLayout: false)
                }
                .labelStyle(.iconOnly)
            }
        }
        .foregroundStyle(Color.mugshotSageText)
    }

    private func sortMenu(accessibilityLayout: Bool) -> some View {
        Menu {
            Picker("Sort cafes", selection: Binding(get: { sort }, set: { sort = $0 })) {
                ForEach(SavedCafeSort.allCases) { option in
                    Label(option.rawValue, systemImage: option.systemImage).tag(option)
                }
            }
        } label: {
            Label(sort.rawValue, systemImage: sort.systemImage)
                .font(accessibilityLayout ? .subheadline.weight(.semibold) : .body.weight(.medium))
                .frame(minWidth: 44, minHeight: 48)
                .contentShape(Rectangle())
                .foregroundColor(.mugshotSageText)
                .frame(maxWidth: accessibilityLayout ? .infinity : nil, minHeight: accessibilityLayout ? 52 : 44, alignment: .leading)
        }
        .accessibilityLabel("Sort cafes")
        .accessibilityValue(sort.rawValue)
    }

    private func densityMenu(accessibilityLayout: Bool) -> some View {
        Menu {
            Picker("Cafe density", selection: Binding(get: { density }, set: { density = $0 })) {
                ForEach(SavedCafeDensity.allCases) { option in
                    Label(option.rawValue, systemImage: option.systemImage).tag(option)
                }
            }
        } label: {
            Label(density.rawValue, systemImage: density.systemImage)
                .font(accessibilityLayout ? .subheadline.weight(.semibold) : .body.weight(.medium))
                .frame(minWidth: 44, minHeight: 48)
                .contentShape(Rectangle())
                .foregroundColor(.mugshotSageText)
                .frame(maxWidth: accessibilityLayout ? .infinity : nil, minHeight: accessibilityLayout ? 52 : 44, alignment: .leading)
        }
        .accessibilityLabel(density.rawValue)
        .accessibilityHint("Choose cards or compact rows")
    }

    private func accessibilitySelectionMenu<Option: Hashable>(
        selection: Binding<Option>,
        options: [Option],
        title: String,
        label: @escaping (Option) -> String
    ) -> some View {
        Menu {
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(label(option)).tag(option)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Text(label(selection.wrappedValue))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 14, weight: .bold))
            }
            .foregroundColor(.espressoBrown)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(Color.sandBeige.opacity(0.78), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityLabel(title)
        .accessibilityValue(label(selection.wrappedValue))
    }

    private var emptyState: some View {
        let hasSearch = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasFilters = !filters.selected.isEmpty
        let hasQuery = hasSearch || hasFilters
        return VStack(spacing: 14) {
            if !hasQuery {
                MugsyModelView(configuration: emptyScene.configuration)
                    .frame(width: 132, height: 132)
            }

            Text(hasQuery ? "No cafes match" : emptyTitle)
                .mugshotDisplay(size: 24)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .foregroundColor(.espressoBrown)
            Text(hasFilters ? "Try removing a filter to see more cafes." :
                    hasSearch ? "Try another cafe name or clear the search above." : emptyMessage)
                .font(.body)
                .foregroundColor(.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if hasFilters {
                Button("Clear filters") { applyFilters(.init()) }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityIdentifier("saved.filters.recover")
            } else if !hasQuery {
                VStack(spacing: 10) {
                    Button {
                        withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) {
                            tabCoordinator.selectedTab = .map
                        }
                    } label: {
                        Label("Explore Map", systemImage: "map.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityHint("Switches to Map to discover cafes")

                    Button {
                        withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) {
                            tabCoordinator.selectedTab = .add
                        }
                    } label: {
                        Label("Log a Sip", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .accessibilityHint("Opens the guided sip composer")
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 42)
    }

    private var emptyScene: MugsyScene {
        let family: MugsySceneFamily
        if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            family = .cheerfulCafeScout
        } else {
            switch selectedCategory {
            case .favorites: family = .happyHeartKeeper
            case .wantToTry: family = .delightedWishlistHolder
            case .all: family = .playfulWavingMugsy
            }
        }
        return MugsyScene(family: family, variant: selectedCategory.hashVariant)
    }

    private var emptyTitle: String {
        switch selectedCategory {
        case .favorites: "No favorites yet"
        case .wantToTry: "Nothing waiting to be tried"
        case .all: "Your cafe library is ready"
        }
    }

    private var emptyMessage: String {
        switch selectedCategory {
        case .favorites: "Favorite a cafe from Saved, Map, or cafe details and it will stay close."
        case .wantToTry: "Save a cafe you want to try and it will wait here until your first completed sip."
        case .all: "Favorite a cafe, mark it Want to Try, or log a sip to add it here."
        }
    }

    private var displayedIsLoading: Bool {
#if DEBUG
        if let scenario = MugshotLaunchEnvironment.savedAuditScenario,
           !auditRetrySucceeded,
           scenario.isForcedLoading {
            return true
        }
#endif
        return isLoading
    }

    private var displayedLoadError: String? {
#if DEBUG
        if let scenario = MugshotLaunchEnvironment.savedAuditScenario,
           !auditRetrySucceeded,
           let message = scenario.forcedSavedErrorMessage {
            return message
        }
#endif
        return loadError
    }

    private func retryRefresh() {
#if DEBUG
        if MugshotLaunchEnvironment.savedAuditScenario != nil {
            auditRetrySucceeded = true
            return
        }
#endif
        Task { await refreshLibrary() }
    }

    private func currentCafe(_ cafe: Cafe) -> Cafe {
        dataManager.getCafe(id: cafe.id) ?? cafe
    }

    private func toggleFavorite(_ cafe: Cafe) {
        let current = currentCafe(cafe)
        updateCafeState(current, isFavorite: !current.isFavorite, wantToTry: current.wantToTry, changedState: .favorite)
    }

    private func toggleWantToTry(_ cafe: Cafe) {
        let current = currentCafe(cafe)
        updateCafeState(current, isFavorite: current.isFavorite, wantToTry: !current.wantToTry, changedState: .wantToTry)
    }

    private func updateCafeState(
        _ cafe: Cafe,
        isFavorite: Bool,
        wantToTry: Bool,
        changedState: SavedCafeChangedState
    ) {
        let isRemovingFromActiveCategory =
            (selectedCategory == .favorites && changedState == .favorite && !isFavorite)
            || (selectedCategory == .wantToTry && changedState == .wantToTry && !wantToTry)

        if isRemovingFromActiveCategory {
            pendingRows[cafe.id] = cafe
            showFeedback(SavedLibraryFeedback(
                message: changedState == .favorite ? "Removed from Favorites" : "Removed from Want to Try",
                cafe: cafe,
                restoresFavorite: cafe.isFavorite,
                restoresWantToTry: cafe.wantToTry
            ))
        } else {
            showFeedback(SavedLibraryFeedback(
                message: changedState == .favorite
                    ? (isFavorite ? "Added to Favorites" : "Removed from Favorites")
                    : (wantToTry ? "Added to Want to Try" : "Removed from Want to Try"),
                cafe: cafe,
                restoresFavorite: cafe.isFavorite,
                restoresWantToTry: cafe.wantToTry
            ))
        }

        mutationCoordinator.setCafeState(
            cafe: cafe,
            isFavorite: isFavorite,
            wantToTry: wantToTry,
            dataManager: dataManager,
            userID: authModel.authenticatedUser?.id,
            analyticsSurface: .saved
        ) { error in
            guard let error else { return }
            pendingRows.removeValue(forKey: cafe.id)
            showFeedback(SavedLibraryFeedback(message: error, cafe: nil, restoresFavorite: nil, restoresWantToTry: nil))
        }
    }

    private func showFeedback(_ value: SavedLibraryFeedback) {
        // Keep Undo above the keyboard even when a row is selected mid-search.
        searchFocused = false
        feedbackTask?.cancel()
        withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) {
            // Only the active Undo owns a temporary row. A replaced timer never fires.
            if let previous = feedback?.cafe?.id, previous != value.cafe?.id {
                pendingRows.removeValue(forKey: previous)
            }
            feedback = value
        }
        feedbackTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) {
                feedback = nil
                if let cafeID = value.cafe?.id { pendingRows.removeValue(forKey: cafeID) }
            }
        }
    }

    private func undoFeedback() {
        guard let feedback,
              let cafe = feedback.cafe,
              let favorite = feedback.restoresFavorite,
              let wantToTry = feedback.restoresWantToTry else { return }
        feedbackTask?.cancel()
        pendingRows.removeValue(forKey: cafe.id)
        mutationCoordinator.setCafeState(
            cafe: currentCafe(cafe),
            isFavorite: favorite,
            wantToTry: wantToTry,
            dataManager: dataManager,
            userID: authModel.authenticatedUser?.id,
            analyticsSurface: .saved
        ) { _ in }
        withAnimation(reduceMotion ? nil : DesignSystem.Motion.base) { self.feedback = nil }
    }

    private func presentLists(for cafe: Cafe) {
        guard authModel.authenticatedUser != nil else {
            onAuthenticationRequired?(
                "Keep cafe lists in sync",
                "Sign in to add this cafe to a private or shared list."
            )
            return
        }
        activeSheet = .lists(cafe)
    }

    private func showOnMap(_ cafe: Cafe) {
        let current = currentCafe(cafe)
        guard SavedMapSelection.canPlot(current) else {
            showFeedback(SavedLibraryFeedback(
                message: "This cafe does not have a map location yet.",
                cafe: nil,
                restoresFavorite: nil,
                restoresWantToTry: nil
            ))
            return
        }
        tabCoordinator.showCafeOnMap(current)
    }

    private func cachedStatusMessage(error: String) -> String {
        guard let lastRefresh else { return error }
        return "Showing saved data from \(lastRefresh.formatted(.relative(presentation: .named))). \(error)"
    }

    @MainActor
    private func refreshLibrary() async {
#if DEBUG
        if MugshotLaunchEnvironment.savedAuditScenario != nil {
            isLoading = false
            loadError = nil
            return
        }
#endif
        guard let userID = authModel.authenticatedUser?.id else {
            isLoading = false
            loadError = nil
            return
        }
        isLoading = lastRefresh == nil
        defer { isLoading = false }
        do {
            let client = try SupabaseClientProvider.shared.client()
            async let snapshotRequest = MapPinService(
                visitService: VisitService(client: client),
                cafeStateService: CafeStateService(client: client),
                cafeSessionService: CafeSessionService(client: client)
            ).fetchSnapshot(userId: userID)
            async let coversRequest = try? SocialDiscoveryService(client: client).discovery(
                section: .saved,
                location: nil,
                radiusKM: 100,
                limit: 100
            )
            let (snapshot, coverRows) = try await (snapshotRequest, coversRequest)
            guard !Task.isCancelled else { return }
            dataManager.applyPersonalMapSnapshot(snapshot, for: userID)
            var resolvedCovers: [UUID: String] = Dictionary(uniqueKeysWithValues: (coverRows ?? []).compactMap { row in
                guard let url = row.recentCover?.remoteTrimmedNonEmpty else { return nil }
                return (row.id, url)
            })
            for pin in snapshot.pins {
                if let url = pin.coverPhotoURL?.remoteTrimmedNonEmpty {
                    resolvedCovers[pin.id] = url
                }
            }
            coverURLs = resolvedCovers
            loadedRevision = dataManager.journalRevision
            lastRefresh = .now
            loadError = nil
        } catch is CancellationError {
            return
        } catch {
            loadError = MugshotUserFacingError.message(for: error, context: .loading)
        }
    }
}

private enum SavedLibrarySection: String, CaseIterable {
    case cafes = "Cafes"
    case lists = "Lists"
}

private enum SavedLibrarySheet: Identifiable {
    case filters
    case detail(Cafe)
    case lists(Cafe)

    var id: String {
        switch self {
        case .filters: "filters"
        case .detail(let cafe): "detail-\(cafe.id)"
        case .lists(let cafe): "lists-\(cafe.id)"
        }
    }
}

private enum SavedCafeChangedState { case favorite, wantToTry }

private struct SavedLibraryFeedback: Identifiable {
    let id = UUID()
    let message: String
    let cafe: Cafe?
    let restoresFavorite: Bool?
    let restoresWantToTry: Bool?
}

private struct SavedLibraryFeedbackBar: View {
    let feedback: SavedLibraryFeedback
    let isSyncing: Bool
    let onUndo: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 10) {
                if isSyncing {
                    ProgressView()
                } else {
                    Image(systemName: feedback.cafe == nil ? "exclamationmark.circle" : "checkmark.circle")
                        .foregroundStyle(Color.mugshotSageText)
                        .accessibilityHidden(true)
                }
                Text(isSyncing ? "Updating saved cafe…" : feedback.message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.espressoBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if feedback.cafe != nil {
                Button(action: onUndo) {
                    Text("Undo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minWidth: 44, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, feedback.cafe == nil ? 14 : 4)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
        .overlay { RoundedRectangle(cornerRadius: DesignSystem.Radius.control).stroke(Color.mugshotLine) }
        .shadow(color: DesignSystem.cardShadow.color, radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }
}

private struct InlineSavedLibraryStatus: View {
    let systemImage: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label(message, systemImage: systemImage)
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.mugshotSageText)
                        .frame(minWidth: 44, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.sandBeige.opacity(0.5), in: RoundedRectangle(cornerRadius: DesignSystem.Radius.control))
    }
}

@MainActor
final class CafeStateMutationCoordinator: ObservableObject {
    @Published private var syncingCafeIDs: Set<UUID> = []
    private var generationByCafeID: [UUID: Int] = [:]
    private var tailTasks: [UUID: Task<Void, Never>] = [:]

    func isSyncing(_ cafeID: UUID) -> Bool { syncingCafeIDs.contains(cafeID) }

    func setCafeState(
        cafe: Cafe,
        isFavorite: Bool,
        wantToTry: Bool,
        dataManager: DataManager,
        userID: UUID?,
        analyticsSurface: MugshotAnalyticsSurface,
        completion: @escaping (String?) -> Void
    ) {
        let priorFavorite = cafe.isFavorite
        let priorWantToTry = cafe.wantToTry
        let generation = (generationByCafeID[cafe.id] ?? 0) + 1
        generationByCafeID[cafe.id] = generation
        let priorTask = tailTasks[cafe.id]

        dataManager.setCafeState(cafeId: cafe.id, isFavorite: isFavorite, wantToTry: wantToTry)
        syncingCafeIDs.insert(cafe.id)

        if priorFavorite != isFavorite {
            MugshotAnalytics.shared.capture(.cafeStateChanged(
                state: .favorite,
                action: isFavorite ? .added : .removed,
                surface: analyticsSurface
            ))
        }
        if priorWantToTry != wantToTry {
            MugshotAnalytics.shared.capture(.cafeStateChanged(
                state: .wantToTry,
                action: wantToTry ? .added : .removed,
                surface: analyticsSurface
            ))
        }

#if DEBUG
        if MugshotLaunchEnvironment.savedAuditScenario == .saveFailure {
            let task = Task { @MainActor in
                await priorTask?.value
                try? await Task.sleep(for: .milliseconds(450))
                guard generationByCafeID[cafe.id] == generation else { return }
                dataManager.setCafeState(
                    cafeId: cafe.id,
                    isFavorite: priorFavorite,
                    wantToTry: priorWantToTry
                )
                syncingCafeIDs.remove(cafe.id)
                tailTasks[cafe.id] = nil
                completion("Could not update this cafe. Your confirmed state was restored.")
            }
            tailTasks[cafe.id] = task
            return
        }
#endif

        guard let userID else {
            syncingCafeIDs.remove(cafe.id)
            completion(nil)
            return
        }

        let task = Task { @MainActor in
            await priorTask?.value
            do {
                let client = try SupabaseClientProvider.shared.client()
                let summary = try await CafeStateService(client: client).setCafeState(
                    userId: userID,
                    cafe: cafe,
                    isFavorite: isFavorite,
                    wantToTry: wantToTry
                )
                guard generationByCafeID[cafe.id] == generation else { return }
                dataManager.applyRemoteCafeState(summary)
                syncingCafeIDs.remove(cafe.id)
                tailTasks[cafe.id] = nil
                completion(nil)
            } catch is CancellationError {
                return
            } catch {
                guard generationByCafeID[cafe.id] == generation else { return }
                dataManager.setCafeState(
                    cafeId: cafe.id,
                    isFavorite: priorFavorite,
                    wantToTry: priorWantToTry
                )
                syncingCafeIDs.remove(cafe.id)
                tailTasks[cafe.id] = nil
                completion("Could not update this cafe. Your confirmed state was restored.")
            }
        }
        tailTasks[cafe.id] = task
    }
}
