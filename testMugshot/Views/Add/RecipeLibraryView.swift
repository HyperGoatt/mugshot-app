import SwiftUI

struct RecipeLibraryRow: View {
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @ObservedObject private var inbox = RecipeInboxCoordinator.shared
    let owner: LocalAccountScope
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let recent = store.scope == owner ? store.workspace.libraryItems.first(where: { !$0.isComponent }) : nil
        let pending = inbox.pending.filter { $0.owner == owner.defaultsComponent }.count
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
                    Text(pending > 0 ? "\(pending) to review" : (recent?.displayName ?? "Save a drink or make your own"))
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
    let onClose: () -> Void
    let onCompose: (SipDraft) -> Void
    let onUse: (RecipeUse) -> Void

    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @ObservedObject private var inbox = RecipeInboxCoordinator.shared
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var path: [RecipeShelfRoute] = []
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @State private var opened = false
    @State private var section = "Drinks"
    @State private var query = ""
    @State private var index = RecipeIngredientIndex(HomeRecipeWorkspace())
    @State private var review: RecipeImport?
    @State private var conflict: RecipeImport?
    @State private var editing: HomeRecipeEditorDraft?
    @State private var problem: String?
    @State private var showArchived = false
    @State private var showingSetup = false
    #if DEBUG
    @State private var showingPostImports = false
    #endif
    @State private var saved: UUID?

    private var collection: HomeRecipeWorkspace { store.workspace }
    private var entries: [RecipeInboxEntry] { inbox.pending.filter { $0.owner == owner.defaultsComponent } }
    private var recipes: [HomeRecipeRecord] {
        let needle = query.recipeTrim
        return collection.libraryItems.filter { item in
            if needle.isEmpty { return item.isComponent == (section == "Components") }
            return item.current?.content.searchText.localizedStandardContains(needle) == true || index.matches(needle, in: item.id)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Recipes").mugshotDisplay(size: 32)
                        .accessibilityAddTraits(.isHeader)
                    #if DEBUG
                    if RoadmapFeatureFlags.shareEnabled {
                        SocialImportsRow(owner: owner, includeLinks: false) { showingPostImports = true }
                    }
                    #endif
                    if !entries.isEmpty || inbox.issue != nil { reviewRow }
                    ForEach(collection.library.pendingDefaults, id: \.self) { id in
                        if let sip = collection.attempts.first(where: { $0.id == id }) {
                            RecipeDefaultRetry(store: store, attempt: sip)
                        }
                    }
                    search
                    if query.recipeTrim.isEmpty {
                        MugshotSegmentedControl(options: ["Drinks", "Components"], selection: $section, title: { $0 },
                                                stacksAtAccessibilitySizes: true)
                    }
                    results
                    if let error = store.errorMessage {
                        Text(error).font(.footnote)
                        if store.hasRemoteConflict {
                            Button("Review sync conflict") {
                                if store.canResolveRemoteConflict { showArchived = true }
                                else { Task { await store.refreshRemoteConflict() } }
                            }
                        } else { Button("Retry sync") { Task { await store.synchronize() } } }
                    }
                    if !collection.recipeDrafts.isEmpty || collection.recipes.contains(where: { $0.isArchived }) ||
                        !(collection.savedReferences ?? []).isEmpty {
                        Button("Drafts, saved links & archive") { showArchived = true }.frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
                .padding(.horizontal, 20).padding(.bottom, 36)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.creamWhite.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .navigationDestination(for: RecipeShelfRoute.self) { route in destination(route) }
        }
        .tint(.mugshotSageText).foregroundStyle(Color.espressoBrown)
        .preferredColorScheme(.light)
        .accessibilityElement(children: tabIsActive ? .contain : .ignore)
        .accessibilityHidden(!tabIsActive)
        .sheet(item: $review) { item in reviewSheet(item) }
        .onChange(of: entries.isEmpty) { _, empty in
            if empty && path.last == .review { path.removeLast() }
        }
        .sheet(item: $editing) { item in
            NavigationStack {
                HomeRecipeEditorView(store: store, draft: item) { id in
                    editing = nil
                    saved = id
                    if let latest = collection.record(id)?.reference { path = [.detail(latest)] }
                }
            }
        }
        #if DEBUG
        .sheet(isPresented: $showingPostImports) {
            SocialImportsView(owner: owner, openRecipe: { id in
                guard let ref = collection.record(id)?.reference else { return }
                showingPostImports = false
                path.append(.detail(ref))
            })
        }
        #endif
        .sheet(isPresented: $showingSetup) { RecipeSetupPreferences(store: store) }
        .sheet(isPresented: $showArchived) {
            HomeRecipeExperienceView(ownerID: owner.userID, initialCollection: "Recipes",
                                     onExit: { showArchived = false }) { draft in
                showArchived = false
                onCompose(draft)
            }
        }
        .onAppear {
            guard !opened else { return }
            opened = true
            store.activate(owner)
            inbox.activate(owner)
            if let initialRoute { path = [initialRoute] }
        }
        .onChange(of: store.scope) { _, scope in if scope != owner { onClose() } }
        .task(id: collection.recipes) {
            let snapshot = collection
            let next = await Task.detached(priority: .userInitiated) { RecipeIngredientIndex(snapshot) }.value
            if !Task.isCancelled, store.scope == owner { index = next }
        }
        .alert("Couldn’t finish", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK") { problem = nil }
        } message: { Text(problem ?? "") }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(action: onClose) {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                    Text(origin)
                }
            }
                .accessibilityIdentifier("recipes.back")
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                #if DEBUG
                if RoadmapFeatureFlags.shareEnabled {
                    Button("Import a post", systemImage: "link") { showingPostImports = true }
                }
                #endif
                Button("Save a recipe", systemImage: "square.and.arrow.down") { review = RecipeImport() }
                Button("New drink", systemImage: "cup.and.saucer") { path.append(.create(component: false)) }
                    .accessibilityIdentifier("recipes.newDrink")
                Button("New component", systemImage: "drop") { path.append(.create(component: true)) }
                Divider()
                Button("My usual setup", systemImage: "slider.horizontal.3") { showingSetup = true }
                Button("Brew recipe", systemImage: "timer") { editing = .init(content: .starting(.preparation)) }
                Button("Drafts, saved links & archive", systemImage: "archivebox") { showArchived = true }
            } label: { Image(systemName: "plus").font(.headline) }
                .accessibilityLabel("Add a recipe").accessibilityIdentifier("recipes.add")
        }
    }

    private var search: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            RecipeSearchField(text: $query, prompt: "Search recipes")
            NavigationLink(value: RecipeShelfRoute.ingredients) {
                Label("Ingredients", systemImage: "leaf")
                    .font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 48)
                    .background(Color.mugshotMint.opacity(0.3), in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain).accessibilityLabel("Explore by ingredient").accessibilityIdentifier("recipes.ingredients")
        }
    }

    @ViewBuilder private var results: some View {
        let items = recipes
        if items.isEmpty {
            VStack(spacing: 14) {
                Image("MugsyPoseGuide").resizable().scaledToFit().frame(height: 142).accessibilityHidden(true)
                if !query.isEmpty {
                    Text("No recipes found").font(.title3.bold())
                    Button("Clear search") { query = "" }
                } else {
                    Text(section == "Drinks" ? "Your first drink" : "Make something to mix in")
                        .font(.system(.title2, design: .serif, weight: .bold))
                    Text(section == "Drinks" ? "Save a recipe you found or start with your own." :
                            "Save syrups and foams here to use in any drink.").multilineTextAlignment(.center)
                    Button("Save a recipe you found") { review = RecipeImport() }
                        .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipes.import")
                    Button(section == "Drinks" ? "New drink" : "New component") {
                        path.append(.create(component: section == "Components"))
                    }.buttonStyle(RecipeActionStyle(primary: false))
                }
            }.frame(maxWidth: .infinity).padding(.top, 10)
        } else if items.count == 1, section == "Drinks", query.recipeTrim.isEmpty, let item = items.first {
            tile(item, wide: true)
            let parts = item.current?.content.ingredients.compactMap(\.recipe) ?? []
            if !parts.isEmpty {
                HStack {
                    Text("Also in Components").font(.headline)
                    Spacer()
                    Button("See all") { section = "Components" }.frame(minHeight: 44)
                }
                RecipeGrid {
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, ref in
                        if let part = collection.version(ref) {
                            NavigationLink(value: RecipeShelfRoute.detail(ref)) {
                                RecipeTile(store: store, id: ref.recipeID, name: part.content.name)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        } else {
            RecipeGrid { ForEach(items) { item in tile(item) } }
        }
    }

    @ViewBuilder private func tile(_ item: HomeRecipeRecord, wide: Bool = false, ingredient: String? = nil) -> some View {
        if let ref = item.reference, let content = item.current?.content {
            let via = index.via(ingredient ?? query, in: item.id)
            let today = item.lastUsedAt.map(Calendar.current.isDateInToday) == true
            let recent = (saved ?? inbox.lastSaved) == item.id && item.lastUsedAt == nil
            let caption = via.map { "Via \($0)" } ?? (today ? "Made today" : recent ? "Just saved" :
                (content.creatorCredit.recipeTrim.isEmpty ? (content.sourceURL.isEmpty ? "My recipe" : "Saved recipe") : content.creatorCredit))
            Button {
                if origin == "Home" && !item.isComponent {
                    onUse(RecipeUse(content: collection.setup(for: content), reference: ref, action: .setup, reminder: item.nextTimeNote))
                } else {
                    path.append(.detail(ref))
                }
            } label: {
                RecipeTile(store: store, id: item.id, name: content.name, caption: caption,
                           highlighted: via != nil || today || recent, ratio: wide ? 1.72 : 1.15)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recipes.tile.\(item.id)")
        }
    }

    private var reviewRow: some View {
        Button {
            if entries.count == 1 { review = entries[0].draft }
            else if entries.isEmpty { inbox.refresh() }
            else { path.append(.review) }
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

    @ViewBuilder private func destination(_ route: RecipeShelfRoute) -> some View {
        switch route {
        case .detail(let ref, let serving):
            RecipeDrinkView(store: store, reference: ref, serving: serving, onEdit: { editing = $0 }, onUse: onUse)
        case .create(let component, let part):
            RecipeBuilderView(store: store, asComponent: component, including: part, onUse: onUse) { id in
                saved = id
                path = []
                section = component ? "Components" : "Drinks"
                query = ""
            }
        case .ingredients:
            List {
                if index.ingredients.isEmpty {
                    Text("Ingredients appear here as you save recipes.")
                }
                ForEach(index.ingredients, id: \.self) { ingredient in
                    NavigationLink(value: RecipeShelfRoute.ingredient(ingredient)) {
                        Label(ingredient.capitalized, systemImage: "leaf")
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .navigationTitle("Explore by ingredient")
        case .ingredient(let ingredient):
            ScrollView {
                RecipeGrid {
                    ForEach(collection.libraryItems.filter { index.uses(ingredient, in: $0.id) }) { item in
                        tile(item, ingredient: ingredient)
                    }
                }.padding(20)
            }.background(Color.creamWhite).navigationTitle(ingredient.capitalized)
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
            if confirmed { didSave(draft) }
        }, onClose: { review = nil }, onDiscard: discard)
        .confirmationDialog("This recipe is already saved", isPresented: Binding(get: { conflict != nil },
            set: { if !$0 { conflict = nil } }), titleVisibility: .visible, presenting: conflict) { duplicate in
            if let prior = collection.savedSource(duplicate)?.reference {
                Button("Open saved recipe") {
                    review = nil
                    if let row = entries.first(where: { $0.id == duplicate.id }) {
                        do { try inbox.discard(row) } catch { problem = error.localizedDescription }
                    }
                    path = [.detail(prior)]
                }
                Button("Add missing components") {
                    do {
                        try inbox.complete(duplicate, confirmed: true, owner: owner, updating: prior)
                        review = nil
                        didSave(duplicate)
                    } catch { problem = error.localizedDescription }
                }
            }
            Button("Review changes", role: .cancel) {}
        } message: { _ in
            Text("Keep your amounts and steps. You can add any new homemade parts from this post.")
        }
    }

    private func didSave(_ draft: RecipeImport) {
        saved = inbox.lastSaved
        query = ""
        section = draft.asComponent ? "Components" : "Drinks"
        path = []
    }
}
