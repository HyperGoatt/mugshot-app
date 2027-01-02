import SwiftUI

struct RecipeLibraryRow: View {
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    let owner: LocalAccountScope
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let recent = store.scope == owner ? store.workspace.libraryItems.first : nil
        Button(action: open) {
            HStack(spacing: 12) {
                if !textSize.isAccessibilitySize {
                    if let recent {
                        RecipeArtwork(store: store, id: recent.id, name: recent.displayName, ratio: 1, radius: 12)
                            .frame(width: 50, height: 50)
                            .accessibilityHidden(true)
                    } else {
                        Image(MugsyCatalogPose.journalKeeper.assetName)
                            .resizable().scaledToFit()
                            .frame(width: 50, height: 50)
                            .accessibilityHidden(true)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Recipes").mugshotDisplay(size: 21)
                    Text(recent?.displayName ?? "Save a drink or make your own")
                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                        .lineLimit(textSize.isAccessibilitySize ? nil : 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.mugshotSageText)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.espressoBrown)
            .padding(12)
            .contentShape(Rectangle())
            .sipReviewCard(radius: 20)
        }
        .buttonStyle(.plain).accessibilityIdentifier("saved.recipes")
        .padding(.horizontal, 16).padding(.bottom, 10)
    }
}

struct RecipeLibraryView: View {
    let owner: LocalAccountScope
    let origin: String
    var initialRoute: RecipeShelfRoute?
    var initialBrowse: RecipeBrowseRoute?
    let onClose: () -> Void
    let onCompose: (SipDraft) -> Void
    let onUse: (RecipeUse) -> Void

    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @ObservedObject private var inbox = RecipeInboxCoordinator.shared
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @State private var path = NavigationPath()
    @State private var opened = false
    @State private var review: RecipeImport?
    @State private var conflict: RecipeImport?
    @State private var editing: HomeRecipeEditorDraft?
    @State private var problem: String?
    @State private var showArchived = false
    @State private var showingSetup = false
    @State private var recentDraft: SipDraft?
    @State private var reviewDepth: Int?
    #if DEBUG
    @State private var showingPostImports = false
    #endif

    private var collection: HomeRecipeWorkspace { store.workspace }
    private var entries: [RecipeInboxEntry] { inbox.pending.filter { $0.owner == owner.defaultsComponent } }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: RecipeShelfRoute.self) { destination($0) }
                .navigationDestination(for: RecipeBrowseRoute.self) { browser($0) }
        }
        .tint(.mugshotSageText).foregroundStyle(Color.espressoBrown)
        .preferredColorScheme(.light)
        .accessibilityElement(children: tabIsActive ? .contain : .ignore)
        .accessibilityHidden(!tabIsActive)
        // Keep the glass dock on the library. Pushed recipes and editors own
        // the bottom action area, including after a return from the composer.
        .mugshotBottomNavHidden(tabIsActive && !path.isEmpty)
        .sheet(item: $review, onDismiss: closeAddSheet) { item in reviewSheet(item) }
        .onChange(of: entries.isEmpty) { _, empty in
            if empty && path.count == reviewDepth && !path.isEmpty { path.removeLast() }
        }
        .onChange(of: path.count) { previous, count in
            if let depth = reviewDepth, count < depth { reviewDepth = nil }
            if previous > 0 && count == 0 && origin == "Home" { onClose() }
        }
        .sheet(item: $editing) { item in
            NavigationStack {
                if [.drink, .component, .custom].contains(item.content.template) {
                    RecipeBuilderView(store: store, editing: item, onUse: { use in
                        editing = nil
                        if owner == store.scope { onUse(use) }
                    }, onSaved: finishEdit)
                } else {
                    HomeRecipeEditorView(store: store, draft: item) { id in finishEdit(id) }
                }
            }
        }
        #if DEBUG
        .sheet(isPresented: $showingPostImports, onDismiss: closeAddSheet) {
            SocialImportsView(owner: owner, openRecipe: { id in
                guard store.scope == owner, let ref = collection.record(id)?.reference else { return }
                showingPostImports = false
                route(.detail(ref))
            })
        }
        #endif
        .sheet(isPresented: $showingSetup) { RecipeSetupPreferences(store: store) }
        .sheet(isPresented: $showArchived) {
            HomeRecipeExperienceView(ownerID: owner.userID, initialCollection: "Recipes",
                                     onExit: { showArchived = false }) { draft in
                showArchived = false
                if store.scope == owner { onCompose(draft) }
            }
        }
        .onAppear {
            guard !opened else { return }
            opened = true
            store.activate(owner)
            inbox.activate(owner)
            if let initialRoute { route(initialRoute) }
            else if let initialBrowse { explore(initialBrowse) }
        }
        .onChange(of: store.scope) { _, scope in if scope != owner { recentDraft = nil; onClose() } }
        .alert("Couldn’t finish", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    private var root: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.scope == owner {
                    if let draft = recentDraft, draft.ownerUserID == owner.userID {
                        RecipeContinueRow(name: draft.drinkName, hint: draft.recipeGuideStep.map { "Step \($0 + 1)" } ?? "Continue your sip") {
                            resume(draft.id)
                        }
                    }
                    ForEach(collection.library.pendingDefaults, id: \.self) { id in
                        if let sip = collection.attempts.first(where: { $0.id == id }) {
                            RecipeDefaultRetry(store: store, attempt: sip)
                        }
                    }
                    RecipeFrontView(store: store, owner: owner, fromAdd: false, route: route, explore: explore, onUse: onUse)
                    #if DEBUG
                    if RoadmapFeatureFlags.shareEnabled {
                        SocialImportsRow(owner: owner, includeLinks: false) { showingPostImports = true }
                    }
                    #endif
                    if !entries.isEmpty || inbox.issue != nil { reviewRow }
                    HStack {
                        Button("Save a recipe you found", systemImage: "square.and.arrow.down") { review = RecipeImport() }
                            .accessibilityIdentifier("recipes.import")
                        #if DEBUG
                        if RoadmapFeatureFlags.shareEnabled {
                            Spacer()
                            Button("Imports", systemImage: "link") { showingPostImports = true }
                        }
                        #endif
                        Spacer()
                        Menu {
                            Button("New component", systemImage: "drop") { route(.create(component: true)) }
                            Button("My usual setup", systemImage: "slider.horizontal.3") { showingSetup = true }
                            Button("Brew recipe", systemImage: "timer") { editing = .init(content: .starting(.preparation)) }
                            Button("Drafts, saved links & archive", systemImage: "archivebox") { showArchived = true }
                        } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }
                        .accessibilityLabel("More recipe options")
                    }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    recovery
                }
            }
            .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 18).padding(.bottom, 36)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(Color.creamWhite.ignoresSafeArea())
        .task(id: tabIsActive) {
            guard tabIsActive, origin != "Home" else { return }
            let scope = owner
            let completed = Set(store.workspace.attempts.compactMap { attempt in
                attempt.savedAt != nil && attempt.publicationDraftID == nil ? attempt.id : nil
            })
            let candidate = await Task.detached(priority: .utility) {
                SipDraftStore.shared.allDrafts(in: scope)
                    .filter {
                        $0.ownerUserID == scope.userID && $0.isLibraryHome && $0.hasMeaningfulContent &&
                            !($0.visibility == .private && completed.contains($0.id))
                    }
                    .max { $0.updatedAt < $1.updatedAt }
            }.value
            guard !Task.isCancelled, owner == store.scope else { return }
            recentDraft = candidate
        }
    }

    private func resume(_ id: UUID) {
        guard store.scope == owner, let draft = SipDraftStore.shared.allDrafts(in: owner).first(where: { $0.id == id }),
              draft.ownerUserID == owner.userID, draft.isLibraryHome else {
            recentDraft = nil
            return
        }
        onCompose(draft)
    }

    private var header: some View {
        HStack(spacing: 9) {
            Button(action: onClose) { circle("chevron.left") }
                .accessibilityLabel("Back to \(origin)").accessibilityIdentifier("recipes.back")
            Text("Saved recipes").mugshotDisplay(size: 32)
                .minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { explore(.search(.all, expanded: false)) } label: { circle("magnifyingglass") }
                .accessibilityLabel("Search and filter recipes").accessibilityIdentifier("recipes.find")
            Button { route(.create(component: false)) } label: { circle("plus") }
                .accessibilityLabel("New recipe").accessibilityIdentifier("recipes.add")
        }
        .buttonStyle(.plain).frame(maxWidth: 720).padding(.horizontal, 18)
        .padding(.vertical, 10).frame(maxWidth: .infinity)
        .background(Color.creamWhite.opacity(0.95))
    }

    private func circle(_ icon: String) -> some View {
        Image(systemName: icon).font(.body.weight(.medium)).foregroundStyle(Color.espressoBrown)
            .frame(width: 44, height: 44).background(Color.foamWhite, in: Circle())
            .shadow(color: Color.espressoBrown.opacity(0.08), radius: 6, y: 3)
    }

    @ViewBuilder private var recovery: some View {
        if let error = store.errorMessage {
            Text(error).font(.footnote)
            if store.hasRemoteConflict {
                Button("Review sync conflict") {
                    if store.canResolveRemoteConflict { showArchived = true }
                    else { Task { await store.refreshRemoteConflict() } }
                }
            } else { Button("Retry sync") { Task { await store.synchronize() } } }
        }
        if !collection.recipeDrafts.isEmpty || collection.recipes.contains(where: { $0.isArchived && $0.isPostEdition != true }) ||
            !(collection.savedReferences ?? []).isEmpty {
            Button("Drafts, saved links & archive") { showArchived = true }.frame(minHeight: 44)
        }
    }

    private func finishEdit(_ id: UUID) {
        editing = nil
        guard owner == store.scope, let latest = collection.record(id)?.reference else { return }
        path = NavigationPath([RecipeShelfRoute.detail(latest)])
    }

    private func closeAddSheet() {
        if origin == "Home", path.isEmpty { onClose() }
    }

    private func route(_ destination: RecipeShelfRoute) {
        guard store.scope == owner else { return }
        path.append(destination)
        if destination == .review { reviewDepth = path.count }
    }

    private func explore(_ destination: RecipeBrowseRoute) {
        guard store.scope == owner else { return }
        switch destination {
        case .imports:
            #if DEBUG
            if RoadmapFeatureFlags.shareEnabled { showingPostImports = true; return }
            #endif
            review = RecipeImport()
        case .pending:
            if let single = entries.first, entries.count == 1 { review = single.draft }
            else { route(.review) }
        default: path.append(destination)
        }
    }

    private func open(_ item: HomeRecipeRecord) {
        guard store.scope == owner, let current = collection.record(item.id), !current.isArchived, current.isPostEdition != true,
              let ref = current.reference else { return }
        route(.detail(ref))
    }

    @ViewBuilder private func browser(_ destination: RecipeBrowseRoute) -> some View {
        switch destination {
        case .all:
            RecipeShelfBrowser(store: store, owner: owner, allRecipes: true, explore: explore,
                               ingredients: { route(.ingredients) }, share: onCompose,
                               create: { route(.create(component: false)) }, open: open)
        case .search(let filter, let expanded):
            RecipeShelfBrowser(store: store, owner: owner, ingredients: { route(.ingredients) },
                               share: onCompose, open: open, filter: filter, expanded: expanded)
        case .collections:
            RecipeCollectionsView(store: store, owner: owner, explore: explore)
        case .folder(let id):
            RecipeFolderView(store: store, owner: owner, folderID: id, open: open)
        case .chooseNext:
            RecipeNextPicker(store: store, owner: owner)
        case .imports, .pending:
            EmptyView()
        }
    }

    private var reviewRow: some View {
        Button {
            if entries.count == 1 { review = entries[0].draft }
            else if entries.isEmpty { inbox.refresh() }
            else { route(.review) }
        } label: {
            HStack {
                Image(systemName: "tray")
                VStack(alignment: .leading) {
                    Text(entries.isEmpty ? "Retry imports" : "To review · \(entries.count)").font(.headline)
                    if let issue = inbox.issue { Text(issue).font(.footnote) }
                }
                Spacer()
                Image(systemName: "chevron.right")
            }.padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain).accessibilityIdentifier("recipes.pending")
    }

    @ViewBuilder private func destination(_ value: RecipeShelfRoute) -> some View {
        switch value {
        case .detail(let reference, let serving):
            RecipeDrinkView(store: store, reference: reference, serving: serving, onEdit: { editing = $0 }, onUse: onUse)
        case .create(let component, let part):
            RecipeBuilderView(store: store, asComponent: component, including: part, onUse: onUse) { _ in path = NavigationPath() }
        case .ingredients:
            RecipeInspirationView(store: store, owner: owner, open: open)
        case .ingredient(let ingredient):
            RecipeShelfBrowser(store: store, owner: owner, share: onCompose, open: open, query: ingredient)
        case .review:
            List {
                ForEach(entries) { entry in
                    Button { review = entry.draft } label: {
                        HStack {
                            if let data = entry.draft.cover, let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFill().frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                            VStack(alignment: .leading) {
                                Text(entry.draft.reviewTitle).font(.headline).lineLimit(2)
                                Text([entry.draft.creator, entry.createdAt.formatted(date: .abbreviated, time: .omitted)]
                                    .filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline)
                            }
                        }
                    }
                    .swipeActions {
                        Button("Remove", role: .destructive) {
                            do { try inbox.discard(entry) } catch { problem = error.localizedDescription }
                        }
                    }
                }
            }.navigationTitle("To review").scrollContentBackground(.hidden).background(Color.creamWhite)
        }
    }

    private func reviewSheet(_ item: RecipeImport) -> some View {
        let discard: (() throws -> Void)? = entries.first(where: { $0.id == item.id }).map { entry in
            { try inbox.discard(entry) }
        }
        return RecipeImportReview(item, components: collection.availableComponents, onSave: { draft, confirmed in
            if confirmed, let existing = collection.savedSource(draft), existing.id != draft.drink.id {
                conflict = draft
                throw RecipeImportError.duplicate
            }
            try inbox.complete(draft, confirmed: confirmed, owner: owner)
            if confirmed { path = NavigationPath() }
        }, onClose: { review = nil }, onDiscard: discard)
        .confirmationDialog("This recipe is already saved", isPresented: Binding(get: { conflict != nil },
            set: { if !$0 { conflict = nil } }), titleVisibility: .visible, presenting: conflict) { duplicate in
            if let prior = collection.savedSource(duplicate)?.reference {
                Button("Open saved recipe") {
                    review = nil
                    if let row = entries.first(where: { $0.id == duplicate.id }) {
                        do { try inbox.discard(row) } catch { problem = error.localizedDescription }
                    }
                    path = NavigationPath([RecipeShelfRoute.detail(prior)])
                }
                Button("Add missing components") {
                    do {
                        try inbox.complete(duplicate, confirmed: true, owner: owner, updating: prior)
                        review = nil
                        path = NavigationPath()
                    } catch { problem = error.localizedDescription }
                }
            }
            Button("Review changes", role: .cancel) {}
        } message: { _ in
            Text("Keep your amounts and steps. You can add any new homemade parts from this post.")
        }
    }
}
