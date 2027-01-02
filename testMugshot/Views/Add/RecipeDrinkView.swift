import SwiftUI

struct RecipeDrinkView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let reference: HomeRecipeReference
    let serving: String?
    let onEdit: (HomeRecipeEditorDraft) -> Void
    let onUse: (RecipeUse) -> Void
    var initialBatch: BatchDrinkChoice?
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var owner: LocalAccountScope?
    @State private var selected: HomeRecipeReference?
    @State private var basis = Basis.recipe
    @State private var adjustment: HomeRecipeContent?
    @State private var batchIDs: [UUID: UUID]?
    @State private var scale = 1
    @State private var sheet: Sheet?
    @State private var batch: HomeBatch?
    @State private var batchStartedFromShown = false
    @State private var pendingDrink: BatchDrinkChoice?
    @State private var drink: BatchDrinkChoice?
    @State private var pendingUse: RecipeUse?
    @State private var issue: String?
    @State private var archiveConfirm = false
    #if DEBUG
    @State private var correction: HomeRecipeEditorDraft?
    #endif

    private enum Basis: String {
        case recipe = "Recipe", original = "Original", usual = "My usual", last = "Last cup", favorite = "Favorite cup"
    }
    private enum Sheet: String, Identifiable {
        case photo, adjust, advanced, history, batches, collection
        var id: String { rawValue }
    }

    private var recipe: HomeRecipeRecord? { store.workspace.record(reference.recipeID) }
    private var shown: HomeRecipeReference { selected ?? reference }
    private var isPart: Bool { recipe?.isComponent == true }
    private var pinned: Bool { store.workspace.library.pin?.recipe == reference.recipeID }
    private var favorite: Bool { store.workspace.library.favorites.contains(reference.recipeID) }
    private var nextUp: Bool { store.workspace.library.nextUp == reference.recipeID }
    private var cups: [HomeAttemptRecord] { store.workspace.cups(for: reference.recipeID) }
    private var planned: HomeBatch? { store.workspace.batchDraft(for: reference.recipeID) }
    private var usual: HomeAttemptRecord? {
        guard let id = store.workspace.library.pin?.attempt else { return nil }
        return cups.first { $0.id == id }
    }
    private var best: HomeAttemptRecord? { cups.first { $0.id == recipe?.favoriteAttemptID } }
    private var adjustable: Binding<HomeRecipeContent> {
        Binding(get: { cup }, set: { result in
            adjustment = result
            batchIDs = RecipeGuideLogic.checked(batchIDs, in: result, workspace: store.workspace)
        })
    }
    private var cup: HomeRecipeContent {
        if let adjustment { return adjustment }
        if isPart, let planned, planned.recipe == shown { return planned.content }
        guard let base = store.workspace.version(shown)?.content else { return .init() }
        return store.workspace.setup(for: base)
    }

    var body: some View {
        Group {
            if let record = recipe, let version = store.workspace.version(shown), owner == nil || owner == store.scope {
                page(record, version: version)
            } else {
                ContentUnavailableView("Recipe unavailable", systemImage: "book.closed")
            }
        }
        .accessibilityHidden(!tabIsActive)
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.creamWhite.ignoresSafeArea())
        .foregroundStyle(Color.espressoBrown).tint(.mugshotSageText)
        .onAppear {
            if owner == nil {
                owner = store.scope
                if let initialBatch, initialBatch.drink == reference {
                    batchIDs = RecipeGuideLogic.checked([initialBatch.component: initialBatch.batchID],
                                                        in: cup, workspace: store.workspace)
                }
            }
        }
        .onChange(of: store.scope) { _, scope in if scope != owner { dismiss() } }
        .sheet(item: $sheet, onDismiss: followUp) { detailSheet($0) }
        .fullScreenCover(item: $batch, onDismiss: {
            // The guide can outlive edits on the detail screen. Return to the
            // durable draft or a clean recipe, never an old pre-guide selection.
            if batchStartedFromShown { adjustment = nil }
            batchStartedFromShown = false
            followUp()
        }) { draft in
            if let owner, owner == store.scope {
                RecipeBatchFlow(store: store, owner: owner, draft: draft) { pendingDrink = $0 }
            }
        }
        .navigationDestination(item: $drink) { choice in
            RecipeDrinkView(store: store, reference: choice.drink, serving: nil,
                            onEdit: onEdit, onUse: onUse, initialBatch: choice)
        }
        .alert("Couldn’t change this recipe", isPresented: Binding(get: { issue != nil },
            set: { if !$0 { issue = nil } })) {
            Button("OK") { issue = nil }
        } message: { Text(issue ?? "") }
        .confirmationDialog("Move to archive?", isPresented: $archiveConfirm, titleVisibility: .visible) {
            Button("Archive recipe", role: .destructive) { archive() }
        } message: { Text("Past sips and drinks using this recipe will stay intact.") }
        #if DEBUG
        .task(id: shown) {
            correction = nil
            guard let record = recipe, record.versions.count == 1, !record.isArchived,
                  let version = record.current, version.id == shown.versionID,
                  let inbox = RecipeInbox.shared else { return }
            let scope = store.scope
            let proposed = await Task.detached(priority: .utility) {
                record.correction(in: inbox, owner: scope.defaultsComponent)
            }.value
            guard !Task.isCancelled, store.scope == scope, recipe?.reference == shown else { return }
            correction = proposed
        }
        #endif
    }

    @ViewBuilder private func detailSheet(_ mode: Sheet) -> some View {
        if let owner, owner == store.scope {
            switch mode {
            case .photo:
                PrivateCoverPicker(store: store, recipeID: reference.recipeID)
            case .adjust, .advanced:
                RecipeCupEditor(cup: cup, owner: owner, store: store, recipeID: reference.recipeID,
                                advanced: mode == .advanced) { result in
                    guard owner == store.scope else { return }
                    adjustable.wrappedValue = result
                }
            case .history:
                RecipeCupHistory(store: store, recipeID: reference.recipeID) { pendingUse = $0 }
            case .batches:
                RecipeBatchHistory(store: store, recipeID: reference.recipeID) { pendingDrink = $0 }
            case .collection:
                RecipeFolderPicker(store: store, owner: owner, recipe: reference.recipeID)
            }
        }
    }

    private func followUp() {
        guard owner == store.scope else { return }
        if let pendingUse {
            self.pendingUse = nil
            onUse(pendingUse)
        } else if let pendingDrink {
            self.pendingDrink = nil
            drink = pendingDrink
        }
    }

    private func page(_ record: HomeRecipeRecord, version: HomeRecipeVersion) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: -24) {
                artwork(record)
                VStack(alignment: .leading, spacing: 14) {
                    Text(cup.name).mugshotDisplay(size: 32)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    source(cup)
                    if let serving, !serving.isEmpty {
                        Text("Use \(serving) in the drink").font(.headline).foregroundStyle(Color.mugshotSageText)
                    }
                    if isPart { batches }
                    else if let last = cups.first { lastCup(last) }
                    else if let note = record.nextTimeNote.remoteTrimmedNonEmpty {
                        Label(note, systemImage: "bookmark").font(.subheadline)
                    }
                    #if DEBUG
                    if let correction, record.reference == shown, adjustment == nil,
                       correction.baseVersionID == shown.versionID, owner == store.scope {
                        Text("We found the measurements in the original post. Review them before saving a new version.")
                            .font(.callout).foregroundStyle(Color.roastBrown)
                        Button("Review corrected recipe", systemImage: "text.badge.checkmark") { onEdit(correction) }
                            .buttonStyle(RecipePrimaryStyle(filled: false))
                            .accessibilityIdentifier("recipe.reviewCorrection")
                    }
                    #endif
                    if !cup.notes.recipeTrim.isEmpty { Text(cup.notes).font(.callout).foregroundStyle(Color.roastBrown) }
                    ingredients(record)
                    prep
                    RecipeDirections(cup: cup, jump: { begin(.make, step: $0) })
                    additional(record, version: version)
                    if tabIsActive && type.isAccessibilitySize { actions }
                }
                .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 26))
            }.frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .ignoresSafeArea(edges: .top)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar { toolbar(record: record, version: version) }
        .safeAreaInset(edge: .bottom) {
            if tabIsActive && !type.isAccessibilitySize {
                actions.padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial).background(Color.creamWhite.opacity(0.85))
            }
        }
    }

    private func artwork(_ record: HomeRecipeRecord) -> some View {
        let hasPhoto = store.workspace.library.covers[record.id.uuidString]?.current != nil
        return RecipeArtwork(store: store, id: record.id, name: cup.name, ratio: 1.3, radius: 0)
            .overlay(alignment: .bottomTrailing) {
                Button { sheet = .photo } label: {
                    Label(hasPhoto ? "Cover" : "Add cover", systemImage: "camera")
                        .font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Color.creamWhite.opacity(0.94), in: Capsule())
                }.accessibilityLabel("Change recipe cover").accessibilityIdentifier("recipe.cover")
                    .padding(.bottom, 36).padding(.trailing, 14)
            }
    }

    private func source(_ value: HomeRecipeContent) -> some View {
        let minutes = value.shelfMinutes.map { "\(HomeRecipeContent.number($0)) min" }
        let yield = value.yieldDescription.remoteTrimmedNonEmpty ??
            (isPart ? nil : "\(HomeRecipeContent.number(value.servings)) \(value.servings == 1 ? "drink" : "drinks")")
        return HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let url = URL(string: value.sourceURL), url.scheme == "https", url.host != nil, url.user == nil {
                Link(value.shelfCredit, destination: url)
                    .accessibilityLabel("Original recipe from \(value.shelfCredit)")
            } else { Text(value.shelfCredit) }
            if let minutes { Text("· \(minutes)") }
            if let yield { Text("· \(yield)") }
        }.font(.subheadline.bold()).foregroundStyle(Color.mugshotSageText)
    }

    private var batches: some View {
        let items = store.workspace.batches(for: reference.recipeID)
        return VStack(alignment: .leading, spacing: 12) {
            if let draft = planned {
                Button {
                    guard owner == store.scope else { return }
                    if draft.recipe == shown { begin(draft.logging == true ? .capture : .make) }
                    else { batch = draft }
                } label: {
                    let same = draft.recipe == shown
                    Label(same ? (draft.logging == true ? "Finish logging this batch" : "Resume making") :
                            "Resume earlier batch · \(draft.content.name)", systemImage: "play.circle")
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("recipe.batch.resume")
            }
            if let last = items.first {
                Button { sheet = .batches } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("My batches · \(items.count)").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        RecipeBatchRow(store: store, batch: last)
                    }.padding(14).cardStyle()
                }.buttonStyle(.plain).accessibilityIdentifier("recipe.batches")
            }
        }
    }

    private func lastCup(_ last: HomeAttemptRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { sheet = .history } label: {
                HStack(spacing: 10) {
                    RecipeArtwork(store: store, id: reference.recipeID, name: last.name,
                                  personalPhoto: last.coverPhoto ?? last.photoNames.first, ratio: 0.93, radius: 12).frame(width: 46)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Last time · \(last.cupDate)").font(.subheadline.bold())
                        Text(last.cupDescription).font(.caption).foregroundStyle(Color.roastBrown)
                    }
                    Spacer(minLength: 0)
                    Text(last.cupRating).font(.subheadline.bold()).foregroundStyle(Color.mugshotSageText)
                    Image(systemName: "chevron.right").font(.caption)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("recipe.last")
            if let note = last.nextTimeNote.remoteTrimmedNonEmpty ?? recipe?.nextTimeNote.remoteTrimmedNonEmpty {
                Label(note, systemImage: "bookmark").font(.body).fixedSize(horizontal: false, vertical: true)
            }
            if let suggestion = last.suggestionLabel, let value = last.suggestedCup {
                Divider()
                let applied = basis == .last && cup == value
                Button {
                    select(.last, from: last)
                    if !applied { adjustment = value }
                } label: {
                    Label(applied ? "Use last cup instead" : suggestion, systemImage: applied ? "arrow.uturn.backward" : "arrow.right")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 44)
                }.foregroundStyle(Color.mugshotSageText).accessibilityIdentifier("recipe.try")
            }
        }
        .padding(14).cardStyle(radius: 18)
    }

    @ViewBuilder private func ingredients(_ record: HomeRecipeRecord) -> some View {
        HStack {
            Text("Ingredients").mugshotDisplay(size: 26)
            Spacer()
            if !isPart && cup.method != .pourOver && !cup.ingredients.isEmpty {
                Button {
                    adjustable.wrappedValue = cup.scaled(by: scale == 1 ? 2 : 0.5)
                    scale = scale == 1 ? 2 : 1
                } label: {
                    Label("× \(scale)", systemImage: "person.2").font(.subheadline.bold()).frame(minHeight: 44)
                }.accessibilityLabel("Recipe multiplier \(scale)").accessibilityIdentifier("recipe.scale")
            }
        }
        if record.versions.count > 1 || !cups.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(.recipe) { select(.recipe) }
                    if record.original?.id != reference.versionID {
                        chip(.original) { select(.original) }.accessibilityIdentifier("recipe.version")
                    }
                    if let usual { chip(.usual) { select(.usual, from: usual) } }
                    if let last = cups.first { chip(.last) { select(.last, from: last) } }
                    if let best, best.id != cups.first?.id { chip(.favorite) { select(.favorite, from: best) } }
                }
            }
            if reference.versionID != record.current?.id, let latest = record.reference {
                NavigationLink("See current recipe", value: RecipeShelfRoute.detail(latest)).frame(minHeight: 44)
            }
        }
        if !cup.ingredients.isEmpty {
            RecipePortionRows(store: store, cup: adjustable, batches: $batchIDs, allowBatches: !isPart)
                .id("\(basis.rawValue)-\(scale)")
            Text(isPart ? "Adjustments are just for this batch." : "Adjustments are just for this cup.")
                .font(.subheadline).foregroundStyle(Color.roastBrown)
        }
        Button("Add or swap ingredients", systemImage: "plus") { sheet = .adjust }
            .font(.subheadline.bold()).frame(minHeight: 44).accessibilityIdentifier("recipe.adjust")
    }

    private func chip(_ value: Basis, action: @escaping () -> Void) -> some View {
        Button(value.rawValue, action: action)
            .font(.subheadline.bold()).foregroundStyle(Color.espressoBrown)
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(basis == value ? Color.mugshotMint : Color.foamWhite, in: Capsule())
            .overlay(Capsule().stroke(Color.mugshotLine))
            .accessibilityAddTraits(basis == value ? [.isSelected] : [])
    }

    private var prep: some View {
        var names = cup.equipment.map(\.displayName)
        if let coffee = cup.coffee?.displayName { names.insert(coffee, at: 0) }
        if names.isEmpty && cup.method != .other { names.append(cup.methodDisplayName) }
        return Button { sheet = .advanced } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Prep details").font(.headline)
                    Text(names.isEmpty ? "Add a method or equipment" : names.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                }
                Spacer()
                Image(systemName: "slider.horizontal.3")
            }.frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("recipe.prep")
    }

    @ViewBuilder private func additional(_ record: HomeRecipeRecord, version: HomeRecipeVersion) -> some View {
        if cup.visibleSteps.isEmpty && record.reference == shown { Button("Add steps") { edit(version) }.frame(minHeight: 44) }
        let variations = cup.fields.filter { $0.stableKey?.hasPrefix("creator-variation-") == true && $0.isVisible }
        if !variations.isEmpty {
            Text("Variations").font(.headline)
            ForEach(variations) { field in Text(field.value) }
        }
        if isPart {
            usedIn
            NavigationLink(value: RecipeShelfRoute.create(component: false, using: shown)) {
                Text("Use in a drink")
            }.buttonStyle(RecipePrimaryStyle(filled: false)).accessibilityIdentifier("recipe.usePart")
        }
        if cups.count > 1 {
            Button("All \(cups.count) cups · Compare", systemImage: "clock.arrow.circlepath") { sheet = .history }
                .font(.headline).frame(minHeight: 44)
        }
        if record.reference == shown {
            option("Edit recipe", "Keep your original and past sips", "pencil") { edit(version) }
        }
        if !record.isArchived {
            option("Add to a collection", "Only you", "folder") { sheet = .collection }
            if !isPart {
                option(nextUp ? "Remove from Next up" : "Set as Next up", "Keep in sight in Add", "bookmark", toggleNext)
                    .accessibilityIdentifier("recipe.nextUp")
            }
        }
    }

    private func option(_ title: String, _ hint: String, _ image: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.bold())
                    Text(hint).font(.footnote).foregroundStyle(Color.roastBrown)
                }
                Spacer()
                Image(systemName: image)
            }.frame(minHeight: 48).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ToolbarContentBuilder private func toolbar(record: HomeRecipeRecord, version: HomeRecipeVersion) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if !record.isArchived {
                Button {
                    change { owner in try store.toggleFavorite(record.id, owner: owner) }
                } label: { Image(systemName: favorite ? "heart.fill" : "heart") }
                    .accessibilityLabel(favorite ? "Remove favorite" : "Favorite")
                    .accessibilityIdentifier("recipe.favorite")
            }
            Menu {
                if record.reference == shown {
                    Button("Edit recipe", systemImage: "pencil") { edit(version) }
                }
                if !record.isArchived {
                    Button("Add to a collection", systemImage: "folder") { sheet = .collection }
                    if !isPart {
                        Button(pinned ? "Unpin from Home" : "Pin to Home", systemImage: pinned ? "pin.slash" : "pin") {
                            change { _ in try store.setHomePin(recipe: reference.recipeID) }
                        }
                        Button(nextUp ? "Remove from Next up" : "Set as Next up", systemImage: "bookmark", action: toggleNext)
                    }
                }
                Button(isPart ? "My batches" : "My history", systemImage: "clock") { sheet = isPart ? .batches : .history }
                if !record.isArchived {
                    Button("Archive recipe", systemImage: "archivebox", role: .destructive) { archiveConfirm = true }
                }
            } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Recipe options")
        }
    }

    private var makeLabel: String {
        if isPart { return planned?.recipe == shown ? "Resume making" : "Make this" }
        switch basis {
        case .original: return "Make original"
        case .usual: return "Make my usual"
        case .favorite: return "Make favorite"
        case .last:
            if let last = cups.first, let label = last.suggestionLabel, last.suggestedCup == cup {
                return "Make with " + label.replacingOccurrences(of: "Try ", with: "").replacingOccurrences(of: " today", with: "")
            }
            return "Repeat last cup"
        case .recipe: return cups.isEmpty ? "Make this" : "Make recipe"
        }
    }

    private var actions: some View {
        let layout = type >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if !cup.visibleSteps.isEmpty {
                Button(makeLabel) { begin(.make) }.buttonStyle(RecipePrimaryStyle())
                    .accessibilityIdentifier("recipe.make")
            }
            Button(isPart ? "Log batch" : "Log this sip") { begin(.capture) }
                .buttonStyle(RecipePrimaryStyle(filled: cup.visibleSteps.isEmpty))
                .accessibilityIdentifier(isPart ? "recipe.batch" : "recipe.made")
        }.frame(maxWidth: 720)
    }

    @ViewBuilder private var usedIn: some View {
        let parents = store.workspace.drinksUsing(shown)
        if !parents.isEmpty {
            Text("Used in").mugshotDisplay(size: 24)
            RecipeGrid {
                ForEach(parents) { drink in
                    if let ref = drink.reference {
                        NavigationLink(value: RecipeShelfRoute.detail(ref)) {
                            RecipeTile(store: store, id: drink.id, name: drink.displayName)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func select(_ value: Basis, from attempt: HomeAttemptRecord? = nil) {
        scale = 1
        basis = value
        batchIDs = nil
        if let attempt {
            let repeatCup = store.workspace.repeatDrink(attempt)
            selected = repeatCup.recipe
            adjustment = repeatCup.preparation
        } else {
            selected = value == .original ? recipe?.original.map {
                HomeRecipeReference(recipeID: reference.recipeID, versionID: $0.id)
            } : nil
            adjustment = nil
        }
    }

    private func begin(_ action: RecipeUse.Action, step: Int? = nil) {
        guard owner == store.scope, store.workspace.version(shown) != nil else { return }
        if isPart {
            guard let draft = RecipeGuideLogic.batchDraft(planned, for: shown, content: cup,
                                                           step: step, logging: action == .capture) else {
                issue = "A batch from another recipe version is paused. Resume and finish that batch before starting this one. Your changes here will stay in place."
                return
            }
            batchStartedFromShown = true
            batch = draft
        } else {
            let valid = RecipeGuideLogic.checked(batchIDs, in: cup, workspace: store.workspace)
            guard valid == batchIDs else {
                batchIDs = valid
                issue = "That batch is no longer available for these ingredients. Check your selection and try again."
                return
            }
            let note = cups.first?.nextTimeNote.remoteTrimmedNonEmpty ?? recipe?.nextTimeNote ?? ""
            onUse(.init(content: cup, reference: shown, action: action, reminder: note,
                        startStep: step ?? 0, componentBatches: valid))
        }
    }

    private func edit(_ version: HomeRecipeVersion) {
        guard owner == store.scope else { return }
        onEdit(.init(recipeID: reference.recipeID, baseVersionID: version.id, content: version.content))
    }

    private func toggleNext() {
        change { owner in try store.setNextUp(nextUp ? nil : reference.recipeID, owner: owner) }
    }

    private func change(_ operation: (LocalAccountScope) throws -> Void) {
        guard let owner, owner == store.scope else { return }
        do {
            try operation(owner)
            Task { await store.synchronize() }
        } catch { issue = error.localizedDescription }
    }

    private func archive() {
        guard owner == store.scope else { return }
        do {
            try store.mutate { state in
                guard let idx = state.recipes.firstIndex(where: { $0.id == reference.recipeID }) else {
                    throw HomeRecipeWorkspaceError.unavailableReference
                }
                state.recipes[idx].isArchived = true
                if state.library.pin?.recipe == reference.recipeID { state.library.pin = nil }
                if state.library.nextUp == reference.recipeID { state.library.nextUp = nil }
            }
            Task { await store.synchronize() }
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}
