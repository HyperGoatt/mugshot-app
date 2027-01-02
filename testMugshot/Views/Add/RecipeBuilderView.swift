import SwiftUI
import PhotosUI

/// New recipes, resumed drafts and edits all write through the same versioned
/// workspace. A linked ingredient always refers to the version the owner chose.
struct RecipeBuilderView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    private let onUse: (RecipeUse) -> Void
    private let onSaved: (UUID) -> Void
    private let isSheet: Bool
    private let including: HomeRecipeReference?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.scenePhase) private var phase
    @State private var owner: LocalAccountScope
    @State private var draft: HomeRecipeEditorDraft
    @State private var original: HomeRecipeEditorDraft
    @State private var savedPhoto: String?
    @State private var photoItem: PhotosPickerItem?
    @State private var photo: Data?
    @State private var busy = false
    @State private var finished = false
    @State private var editingPhoto = false
    @State private var showingDrafts = false
    @State private var showingLinks = false
    @State private var discard = false
    @State private var error: String?
    @State private var autosave: Task<Void, Never>?
    @State private var undo: RecipeBuilderUndo?
    @FocusState private var focus: RecipeBuilderFocus?

    init(store: HomeRecipeWorkspaceStore, asComponent: Bool, including: HomeRecipeReference?,
         onUse: @escaping (RecipeUse) -> Void, onSaved: @escaping (UUID) -> Void) {
        var item = HomeRecipeEditorDraft(content: .starting(asComponent ? .component : .drink))
        if let including, let saved = store.workspace.version(including) {
            item.content.ingredients = [.init(name: saved.content.name, unit: "ml", recipe: including)]
        }
        self.init(store: store, editing: item, onUse: onUse, onSaved: onSaved, isSheet: false, including: including)
    }

    init(store: HomeRecipeWorkspaceStore, editing: HomeRecipeEditorDraft,
         onUse: @escaping (RecipeUse) -> Void, onSaved: @escaping (UUID) -> Void) {
        self.init(store: store, editing: editing, onUse: onUse, onSaved: onSaved, isSheet: true, including: nil)
    }

    private init(store: HomeRecipeWorkspaceStore, editing: HomeRecipeEditorDraft,
                 onUse: @escaping (RecipeUse) -> Void, onSaved: @escaping (UUID) -> Void,
                 isSheet: Bool, including: HomeRecipeReference?) {
        self.store = store
        self.onUse = onUse
        self.onSaved = onSaved
        self.isSheet = isSheet
        self.including = including
        _owner = State(initialValue: store.scope)
        _draft = State(initialValue: editing)
        _original = State(initialValue: editing)
        _savedPhoto = State(initialValue: editing.recipeID.flatMap { store.workspace.library.covers[$0.uuidString]?.personal })
    }

    private var component: Bool { draft.content.template == .component }
    private var editing: Bool { draft.recipeID != nil }
    private var files: PrivateCoverFiles { PrivateCoverFiles(root: store.directory(owner)) }
    private var canSave: Bool { !draft.content.name.recipeTrim.isEmpty && !busy && !editingPhoto && !finished }
    private var changed: Bool { draft != original || photo != nil }
    private var isDraft: Bool { store.workspace.recipeDrafts.contains { $0.id == draft.id } }
    private var resumable: [HomeRecipeEditorDraft] {
        store.workspace.recipeDrafts.reversed().filter {
            $0.id != draft.id && $0.recipeID == draft.recipeID &&
            $0.content.template != .coffee && $0.content.template != .preparation
        }
    }

    var body: some View {
        Group {
            if owner == store.scope {
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {
                        if !changed, !isDraft, let previous = resumable.first {
                            Button { resume(previous) } label: {
                                Label("Continue draft · " + title(previous), systemImage: "arrow.uturn.right")
                                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                            }
                        }
                        header
                        ingredients
                        steps
                        details
                        extraActions
                        if textSize.isAccessibilitySize { saveAction }
                    }
                    .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
                    .padding(.horizontal, 20).padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom) {
                    if !textSize.isAccessibilitySize { saveAction }
                }
            }
        }
        .background(Color.creamWhite)
        .foregroundStyle(Color.espressoBrown)
        .tint(Color.mugshotSageText)
        .navigationTitle(editing ? "Edit recipe" : "New recipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheet {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Recipe drafts", systemImage: "doc.on.doc") { showingDrafts = true }
                    .accessibilityIdentifier("builder.drafts")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus = nil }
            }
        }
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .navigationBarBackButtonHidden(busy)
        .sheet(isPresented: $showingDrafts) { drafts }
        .sheet(isPresented: $showingLinks) {
            RecipeBuilderLinks(store: store, draft: $draft, owner: owner)
        }
        .confirmationDialog("Discard these edits?", isPresented: $discard) {
            Button("Discard draft", role: .destructive, action: discardDraft)
        } message: { Text("Earlier recipes and sips stay as they were.") }
        .alert("Recipe", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .task(id: draft.id) {
            if owner == store.scope, isDraft, photo == nil { photo = files.draftPhoto(draft.id) }
        }
        .task(id: photoItem) { await readPhoto() }
        .onChange(of: draft) { _, _ in scheduleSave() }
        .onChange(of: phase) { _, state in if state != .active { _ = preserve() } }
        .onChange(of: store.scope) { _, next in if next != owner { dismiss() } }
        .onDisappear { _ = preserve() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 16))
            layout {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        if let photo, let image = UIImage(data: photo) {
                            Color.sandBeige.frame(width: 98, height: 116)
                                .overlay { Image(uiImage: image).resizable().scaledToFill() }
                                .clipShape(RoundedRectangle(cornerRadius: 17))
                        } else {
                            RecipeArtwork(store: store, id: draft.recipeID, name: draft.content.name, ratio: 98.0 / 116)
                                .frame(width: 98)
                        }
                        Group {
                            if editingPhoto { ProgressView() }
                            else { Image(systemName: "camera.fill").font(.subheadline) }
                        }
                        .frame(width: 34, height: 34).background(Color.foamWhite, in: Circle()).padding(6)
                    }
                }
                .buttonStyle(.plain).accessibilityLabel("Choose a cover photo")
                VStack(alignment: .leading, spacing: 5) {
                    Text("Recipe name").font(.subheadline.weight(.semibold)).foregroundStyle(Color.roastBrown)
                    TextField(component ? "Vanilla cream" : "Maple oat latte", text: $draft.content.name, axis: .vertical)
                        .mugshotDisplay(size: 27).lineLimit(1...5).frame(minHeight: 44)
                        .focused($focus, equals: .name)
                        .accessibilityLabel("Recipe name").accessibilityIdentifier("builder.name")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if hasSource {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(original.content.shelfCredit).font(.subheadline.bold())
                        Text("Your edits keep the original credit.").font(.caption)
                    }
                } icon: { Image(systemName: "link") }
            } else if !editing {
                MugshotSegmentedControl(options: [HomeRecipeTemplate.drink, .component],
                                        selection: $draft.content.template,
                                        title: { $0 == .drink ? "Drink" : "Syrup, foam & more" },
                                        stacksAtAccessibilitySizes: true)
            }
            if component { typePicker }
        }
    }

    private var hasSource: Bool {
        let item = original.content
        return item.sourceVersionID != nil || !item.sourceURL.isEmpty || !item.creatorCredit.isEmpty
    }

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 7) {
            let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Text("Ingredients").mugshotDisplay(size: 23).frame(maxWidth: .infinity, alignment: .leading)
                if !store.workspace.availableComponents.isEmpty {
                    Button("From recipes", systemImage: "book") { showingLinks = true }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                        .accessibilityIdentifier("builder.links")
                }
            }
            VStack(spacing: 0) {
                let shortcuts = DrinkIngredientShortcuts(draft.content)
                ForEach($draft.content.ingredients) { $row in
                    RecipeBuilderIngredient(row: $row, focus: $focus, shortcuts: shortcuts) { removeIngredient(row.id) }
                    Divider()
                }
                if shortcuts.needsMilk || shortcuts.needsBase {
                    DrinkIngredientButtons(shortcuts: shortcuts) { choices in
                        guard owner == store.scope, !busy, !finished else { return }
                        focus = nil
                        DrinkIngredientShortcuts.add(choices, to: &draft.content)
                    }
                    Divider()
                }
                Button("Add ingredient", systemImage: "plus") {
                    let row = HomeRecipeIngredient(unit: "")
                    draft.content.ingredients.append(row)
                    focus = .ingredient(row.id)
                }.builderRowAction().accessibilityIdentifier("builder.ingredient")
            }
            .padding(.horizontal, 14).sipReviewCard()
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Steps").mugshotDisplay(size: 23)
            VStack(spacing: 0) {
                ForEach($draft.content.steps) { $step in
                    let index = draft.content.steps.firstIndex { $0.id == step.id } ?? 0
                    RecipeBuilderStep(step: $step, index: index, ingredients: draft.content.ingredients, focus: $focus) {
                        removeStep(step.id)
                    } move: {
                        if index > 0 && index < draft.content.steps.count { draft.content.steps.swapAt(index, index - 1) }
                    }
                    Divider()
                }
                Button("Add step", systemImage: "plus") {
                    let step = HomePreparationStep()
                    draft.content.steps.append(step)
                    focus = .step(step.id)
                }.builderRowAction().accessibilityIdentifier("builder.step")
            }
            .padding(.horizontal, 14).sipReviewCard()
        }
    }

    private var details: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                if !component { typePicker }
                HStack {
                    Text("Prep time")
                    TextField("5", text: detailField("Prep time (min)", key: "mugshot.prep.minutes"))
                        .multilineTextAlignment(.trailing).keyboardType(.decimalPad)
                        .focused($focus, equals: .detail("minutes")).accessibilityLabel("Minutes")
                    Text("min").foregroundStyle(Color.roastBrown)
                }.frame(minHeight: 44)
                detailLine("Makes", component ? "150 ml" : "1 drink", $draft.content.yieldDescription)
                Stepper(value: $draft.content.servings, in: 0.25...500, step: 0.25) {
                    Text("Servings · \(HomeRecipeContent.number(draft.content.servings))")
                }
                if !component {
                    Picker("Serve", selection: tagSelection(["Hot", "Iced"])) {
                        Text("Either").tag("")
                        Text("Hot").tag("Hot")
                        Text("Iced").tag("Iced")
                    }.pickerStyle(.segmented)
                }
                detailLine("Equipment", component ? "Hand frother" : "Whisk",
                           detailField("Equipment", key: "mugshot.equipment"))
                Text("Description").font(.subheadline.bold())
                TextField("What makes this one special?", text: $draft.content.notes, axis: .vertical)
                    .lineLimit(2...8).focused($focus, equals: .detail("notes")).accessibilityLabel("Description")
                if hasSource {
                    if !original.content.sourceURL.isEmpty {
                        Text(original.content.sourceURL).font(.footnote).foregroundStyle(Color.roastBrown).textSelection(.enabled)
                    }
                } else {
                    detailLine("Inspiration", "Source link", $draft.content.sourceURL)
                        .textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                    detailLine("Credit", "Original creator", $draft.content.creatorCredit)
                }
            }
            .padding(16).sipReviewCard().padding(.top, 12)
        } label: {
            Label("More details", systemImage: "slider.horizontal.3").font(.headline).frame(minHeight: 44)
        }
    }

    private var typePicker: some View {
        let options = component ? ["Syrup", "Foam", "Other"] : ["Coffee", "Matcha", "Tea", "Chocolate", "Other"]
        return Picker(component ? "Ingredient type" : "Type", selection: tagSelection(options)) {
            Text("Automatic").tag("")
            ForEach(options, id: \.self) { Text($0).tag($0) }
        }
        .pickerStyle(.menu).frame(minHeight: 44)
    }

    private func tagSelection(_ options: [String]) -> Binding<String> {
        Binding {
            options.first { label in draft.content.tags.contains { $0.ingredientKey == label.ingredientKey } } ?? ""
        } set: { choice in
            let keys = options.map(\.ingredientKey)
            draft.content.tags.removeAll { keys.contains($0.ingredientKey) }
            if !choice.isEmpty { draft.content.tags.append(choice) }
        }
    }

    private func detailLine(_ title: String, _ prompt: String, _ value: Binding<String>) -> some View {
        HStack {
            Text(title)
            TextField(prompt, text: value, axis: .vertical)
                .multilineTextAlignment(.trailing).lineLimit(1...4)
                .focused($focus, equals: .detail(title)).accessibilityLabel(title)
        }.frame(minHeight: 44)
    }

    private func detailField(_ label: String, key: String) -> Binding<String> {
        // Only write fields created by this editor. Same-named imported fields
        // may have their own visibility, units or custom validation rules.
        Binding {
            draft.content.fields.first(where: { $0.stableKey == key && $0.isVisible })?.value ?? ""
        } set: { value in
            if let index = draft.content.fields.firstIndex(where: { $0.stableKey == key && $0.isVisible }) {
                if value.isEmpty { draft.content.fields.remove(at: index) }
                else { draft.content.fields[index].value = value }
            } else if !value.isEmpty {
                draft.content.fields.append(.init(label: label, value: value, stableKey: key))
            }
        }
    }

    @ViewBuilder private var extraActions: some View {
        if undo != nil {
            Button("Undo last removal", systemImage: "arrow.uturn.backward", action: restore).builderRowAction()
        }
        if !editing {
            if !component {
                Button("Add to this cup", systemImage: "cup.and.saucer") { useOnce() }
                    .builderRowAction().disabled(!canSave).accessibilityIdentifier("builder.cup")
            }
            NavigationLink {
                RecipeTextBuilderView(store: store, asComponent: component, including: including,
                                      onUse: onUse, onSaved: onSaved)
            } label: { Label("More ways to create", systemImage: "text.badge.plus").frame(minHeight: 44) }
            .accessibilityIdentifier("builder.alternatives")
            if changed { Text("This draft stays here if you start another recipe.").font(.footnote).foregroundStyle(Color.roastBrown) }
        }
        if changed || isDraft {
            Button("Discard draft", role: .destructive) { discard = true }.frame(minHeight: 44)
        }
    }

    private var saveAction: some View {
        VStack(spacing: 7) {
            Label(editing ? "Private · Earlier sips stay as they were" : "Private · Only a name is required",
                  systemImage: "lock").font(.footnote).foregroundStyle(Color.roastBrown)
            Button(editing ? "Save changes" : "Save recipe") { save() }
                .buttonStyle(RecipeActionStyle(primary: canSave))
                .disabled(!canSave).accessibilityIdentifier("builder.save")
        }
        .padding(.horizontal, 20).padding(.vertical, 10).background(Color.creamWhite)
    }

    private var drafts: some View {
        NavigationStack {
            List {
                if owner == store.scope {
                    if isDraft || changed {
                        Label(title(draft), systemImage: "pencil").accessibilityHint("Currently editing")
                    }
                    ForEach(resumable) { previous in
                        Button { resume(previous) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title(previous)).font(.headline)
                                Text(previous.content.shelfCredit).font(.subheadline)
                            }
                        }
                    }
                    if !isDraft && !changed && resumable.isEmpty {
                        Text(editing ? "There are no other drafts for this recipe." : "Your unfinished recipes will appear here.")
                    }
                }
            }
            .navigationTitle("Recipe drafts").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { showingDrafts = false } } }
        }
    }

    private func title(_ item: HomeRecipeEditorDraft) -> String {
        item.content.name.recipeTrim.isEmpty ? "Untitled recipe" : item.content.name
    }

    private func resume(_ previous: HomeRecipeEditorDraft) {
        guard preserve(), owner == store.scope, store.workspace.recipeDrafts.contains(previous) else { return }
        focus = nil
        showingDrafts = false
        undo = nil
        original = previous
        draft = previous
        photoItem = nil
        photo = files.draftPhoto(previous.id)
        savedPhoto = previous.recipeID.flatMap { store.workspace.library.covers[$0.uuidString]?.personal }
    }

    private func scheduleSave() {
        autosave?.cancel()
        guard !finished, !busy else { return }
        autosave = Task {
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            _ = preserve()
        }
    }

    private func preserve() -> Bool {
        autosave?.cancel()
        guard owner == store.scope else { return false }
        guard !finished, !busy, changed || isDraft else { return true }
        do {
            if !store.workspace.recipeDrafts.contains(draft) { try store.saveDraft(draft) }
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private func discardDraft() {
        autosave?.cancel()
        guard owner == store.scope else { return }
        do {
            if isDraft { try store.discardRecipeDraft(id: draft.id) }
            files.removeDraftPhoto(draft.id)
            finished = true
            dismiss()
        } catch { self.error = error.localizedDescription }
    }

    private func readPhoto() async {
        guard let choice = photoItem else { editingPhoto = false; return }
        let id = draft.id
        editingPhoto = true
        defer { if photoItem == choice { editingPhoto = false } }
        do {
            guard let bytes = try await choice.loadTransferable(type: Data.self) else { throw RecipeImportError.unreadable }
            let cover = try await RecipeSourceLoader.cover(bytes)
            guard !Task.isCancelled, id == draft.id, owner == store.scope, !finished else { return }
            photo = cover
            if preserve() { try files.saveDraftPhoto(cover, id: id) }
        } catch {
            if !Task.isCancelled { self.error = "This photo couldn’t be saved to the draft. Try another image." }
        }
    }

    private func useOnce() {
        guard owner == store.scope, canSave else { return }
        do {
            let item = try RecipeBuilderModel.prepared(draft)
            if isDraft { try store.discardRecipeDraft(id: item.id) }
            files.removeDraftPhoto(item.id)
            finished = true
            autosave?.cancel()
            onUse(.init(content: store.workspace.setup(for: item.content), action: .setup))
        } catch { self.error = error.localizedDescription }
    }

    private func save() {
        guard owner == store.scope, canSave else { return }
        focus = nil
        autosave?.cancel()
        busy = true
        do {
            let item = try RecipeBuilderModel.prepared(draft)
            let key = item.recipeID ?? item.id
            if photo != nil, store.workspace.library.covers[key.uuidString]?.personal != savedPhoto {
                throw HomeRecipeWorkspaceError.conflict
            }
            let id = try store.saveRecipe(item)
            finished = true
            guard let photo else { complete(id); return }
            let committed = store.workspace.record(id)?.current?.id
            Task {
                do {
                    try await store.replaceCover(photo, for: id, owner: owner)
                    guard owner == store.scope else { return }
                    try files.save(.automatic, for: .recipe(id))
                    PrivateCoverChanges.shared.revision &+= 1
                    complete(id)
                } catch {
                    guard owner == store.scope else { return }
                    // The recipe itself is already committed. Retrying just the
                    // cover must not create a second recipe or discard the photo.
                    busy = false
                    finished = false
                    draft.recipeID = id
                    draft.baseVersionID = committed
                    _ = preserve()
                    let changed = store.workspace.record(id)?.current?.id != committed ||
                        store.workspace.library.covers[id.uuidString]?.personal != savedPhoto
                    self.error = changed
                        ? "Recipe saved. A newer change is available. Reopen the recipe to choose a cover."
                        : "Recipe saved. The photo couldn’t be applied. Try saving again."
                }
            }
        } catch {
            busy = false
            self.error = error.localizedDescription
            _ = preserve()
        }
    }

    private func complete(_ id: UUID) {
        guard owner == store.scope else { return }
        files.removeDraftPhoto(draft.id)
        busy = false
        onSaved(id)
        Task { if owner == store.scope { await store.synchronize() } }
    }

    private func removeIngredient(_ id: UUID) {
        guard let index = draft.content.ingredients.firstIndex(where: { $0.id == id }) else { return }
        let links = draft.content.steps.filter { $0.ingredientIDs?.contains(id) == true }.map(\.id)
        undo = .ingredient(index, draft.content.ingredients.remove(at: index), links)
        for i in draft.content.steps.indices where links.contains(draft.content.steps[i].id) {
            draft.content.steps[i].ingredientIDs?.removeAll { $0 == id }
        }
    }

    private func removeStep(_ id: UUID) {
        guard let index = draft.content.steps.firstIndex(where: { $0.id == id }) else { return }
        undo = .step(index, draft.content.steps.remove(at: index))
    }

    private func restore() {
        switch undo {
        case .ingredient(let index, let row, let links):
            draft.content.ingredients.insert(row, at: min(index, draft.content.ingredients.count))
            for i in draft.content.steps.indices where links.contains(draft.content.steps[i].id) {
                draft.content.steps[i].ingredientIDs?.append(row.id)
            }
        case .step(let index, let step):
            draft.content.steps.insert(step, at: min(index, draft.content.steps.count))
        case nil: break
        }
        undo = nil
    }
}

enum RecipeBuilderModel {
    static func prepared(_ draft: HomeRecipeEditorDraft) throws -> HomeRecipeEditorDraft {
        var value = draft
        value.content.name = value.content.name.recipeTrim
        let unused = Set(value.content.ingredients.filter {
            $0.recipe == nil && $0.name.recipeTrim.isEmpty && $0.amount == nil && $0.unit.recipeTrim.isEmpty
        }.map(\.id))
        value.content.ingredients.removeAll { unused.contains($0.id) }
        for i in value.content.steps.indices {
            value.content.steps[i].ingredientIDs?.removeAll { unused.contains($0) }
        }
        value.content.steps.removeAll {
            $0.instruction.recipeTrim.isEmpty && $0.isHidden == nil &&
            $0.startSeconds == nil && $0.waitSeconds == nil && $0.waterGrams == nil &&
            ($0.ingredientIDs ?? []).isEmpty
        }
        if value.content.ingredients.contains(where: { $0.recipe == nil && $0.name.recipeTrim.isEmpty }) {
            throw HomeRecipeWorkspaceError.invalid("Name the ingredient next to its amount or remove that row.")
        }
        if let issue = value.content.validationMessage { throw HomeRecipeWorkspaceError.invalid(issue) }
        return value
    }
}

private enum RecipeBuilderUndo {
    case ingredient(Int, HomeRecipeIngredient, [UUID])
    case step(Int, HomePreparationStep)
}

private enum RecipeBuilderFocus: Hashable {
    case name, ingredient(UUID), amount(UUID), unit(UUID), step(UUID), timer(UUID), detail(String)
}

private extension View {
    func builderRowAction() -> some View {
        font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
            .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 52)
    }
}

/// Suggestions are derived from the current draft. A linked syrup or foam
/// stays attached to its exact recipe version, even when the drink changes.
struct DrinkIngredientShortcuts {
    enum Choice: String, CaseIterable {
        case oat = "Oat milk", whole = "Whole milk", almond = "Almond milk"
        case soy = "Soy milk", coconut = "Coconut milk", twoPercent = "2% milk", skim = "Skim milk", milk = "Milk"
        case espresso = "Espresso", matcha = "Matcha", hojicha = "Hojicha"

        static let bases: [Self] = [.espresso, .matcha, .hojicha]
        static let milks = allCases.filter(\.isMilk)
        private static let byName = Dictionary(uniqueKeysWithValues: allCases.map { ($0.rawValue.ingredientKey, $0) })
        var isMilk: Bool { !Self.bases.contains(self) }

        static func matching(_ name: String) -> Self? {
            let key = name.ingredientKey
            switch key {
            case "double espresso", "double shot of espresso", "shot of espresso": return .espresso
            case "matcha powder": return .matcha
            case "hojicha powder": return .hojicha
            default: return byName[key]
            }
        }

        var unit: String { self == .matcha || self == .hojicha ? "g" : "oz" }

        func amount(_ servings: Double) -> Double {
            let single: Double = switch self {
            case .espresso: 2
            case .matcha: HomeRecipeContent.defaultTargets(for: .matchaLatte).dose ?? 3
            case .hojicha: HomeRecipeContent.defaultTargets(for: .hojichaLatte).dose ?? 4
            default: 6
            }
            return single * servings
        }

        func measure(_ servings: Double) -> String {
            "\(HomeRecipeContent.number(amount(servings))) \(unit)"
        }
    }

    let enabled: Bool
    let needsMilk: Bool
    let needsBase: Bool
    let servings: Double

    init(_ content: HomeRecipeContent) {
        servings = content.servings
        enabled = (content.template == .drink || content.template == .custom) &&
            content.ingredients.contains { $0.recipe != nil }
        needsMilk = enabled && !content.ingredients.contains { row in
            let key = row.name.ingredientKey
            return key == "milk" || key.hasSuffix(" milk")
        }
        needsBase = enabled && !content.ingredients.contains { Choice.matching($0.name)?.isMilk == false }
    }

    static func add(_ choices: [Choice], to content: inout HomeRecipeContent) {
        for choice in choices {
            let current = Self(content)
            guard choice.isMilk ? current.needsMilk : current.needsBase else { continue }
            // Reuse an untouched Add ingredient row without consuming a
            // partially typed measurement or an ingredient linked to a step.
            let empty = content.ingredients.firstIndex { row in
                row.recipe == nil && row.name.recipeTrim.isEmpty && row.amount == nil && row.unit.recipeTrim.isEmpty &&
                    !content.steps.contains { $0.ingredientIDs?.contains(row.id) == true }
            }
            var row = HomeRecipeIngredient(name: choice.rawValue, amount: choice.amount(current.servings), unit: choice.unit)
            if let empty {
                row.id = content.ingredients[empty].id
                content.ingredients[empty] = row
            } else {
                content.ingredients.append(row)
            }
        }
    }

    func swap(_ row: inout HomeRecipeIngredient, to choice: Choice) {
        guard enabled, row.recipe == nil, let old = Choice.matching(row.name),
              old.isMilk == choice.isMilk, old != choice else { return }
        row.name = choice.rawValue
        if !choice.isMilk {
            row.amount = choice.amount(servings)
            row.unit = choice.unit
        }
    }
}

private struct DrinkIngredientButtons: View {
    typealias Choice = DrinkIngredientShortcuts.Choice
    let shortcuts: DrinkIngredientShortcuts
    let add: ([Choice]) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if shortcuts.needsMilk && shortcuts.needsBase {
                Button { add([.oat, .espresso]) } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "cup.and.saucer").font(.title3)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Oat latte").font(.subheadline.bold())
                            Text("\(Choice.oat.measure(shortcuts.servings)) oat milk · \(Choice.espresso.measure(shortcuts.servings)) espresso")
                                .font(.footnote).foregroundStyle(Color.roastBrown)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "plus.circle.fill").font(.title2).foregroundStyle(Color.mugshotSageText)
                    }
                    .multilineTextAlignment(.leading).padding(12)
                    .background(Color.mugshotMint.opacity(0.28), in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add oat milk and espresso")
                .accessibilityValue("\(Choice.oat.measure(shortcuts.servings)) oat milk, \(Choice.espresso.measure(shortcuts.servings)) espresso")
                .accessibilityIdentifier("builder.quick.latte")
            }
            TastingLensFlowLayout(spacing: 6) {
                if shortcuts.needsMilk {
                    Menu {
                        ForEach(Choice.milks, id: \.self) { milk in
                            Button("\(milk.rawValue) · \(milk.measure(shortcuts.servings))") { add([milk]) }
                        }
                    } label: {
                        chip("Milk", icon: "chevron.down")
                    }
                    .accessibilityLabel("Add milk")
                    .accessibilityIdentifier("builder.quick.milk")
                }
                if shortcuts.needsBase {
                    ForEach(Choice.bases, id: \.self) { base in
                        Button { add([base]) } label: { chip(base.rawValue, icon: "plus") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Add \(base.rawValue)")
                            .accessibilityValue(base.measure(shortcuts.servings))
                            .accessibilityIdentifier("builder.quick.\(base.rawValue.lowercased())")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12).padding(.bottom, 5)
    }

    private func chip(_ title: String, icon: String) -> some View {
        HStack(spacing: 4) {
            if icon == "plus" { Image(systemName: icon).font(.caption2.bold()) }
            Text(title).font(.footnote.weight(.semibold))
            if icon != "plus" { Image(systemName: icon).font(.caption2.bold()) }
        }
        .foregroundStyle(Color.mugshotSageText)
        .padding(.horizontal, 9).padding(.vertical, 9)
        .background(Color.creamWhite, in: Capsule())
        .frame(minHeight: 44).contentShape(Rectangle())
    }
}

private struct RecipeBuilderIngredient: View {
    typealias Choice = DrinkIngredientShortcuts.Choice
    @Binding var row: HomeRecipeIngredient
    let focus: FocusState<RecipeBuilderFocus?>.Binding
    let shortcuts: DrinkIngredientShortcuts
    let remove: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    private func changeMenu(_ current: Choice) -> some View {
        Menu {
            ForEach(current.isMilk ? Choice.milks : Choice.bases, id: \.self) { choice in
                if choice == current {
                    Label(row.name, systemImage: "checkmark")
                } else {
                    let label = choice.isMilk ? choice.rawValue : "\(choice.rawValue) · \(choice.measure(shortcuts.servings))"
                    Button(label) {
                        focus.wrappedValue = nil
                        shortcuts.swap(&row, to: choice)
                    }
                }
            }
        } label: {
            Image(systemName: "chevron.down.circle").font(.body)
                .foregroundStyle(Color.mugshotSageText).frame(width: 44, height: 44)
        }
        .accessibilityLabel("Change \(row.name)")
        .accessibilityIdentifier(current.isMilk ? "builder.swap.milk" : "builder.swap.base")
    }

    var body: some View {
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Group {
                if row.recipe == nil {
                    HStack(spacing: 0) {
                        TextField("Ingredient", text: $row.name, axis: .vertical)
                            .focused(focus, equals: .ingredient(row.id))
                            .lineLimit(1...5).accessibilityLabel("Ingredient")
                        if shortcuts.enabled, let current = DrinkIngredientShortcuts.Choice.matching(row.name) {
                            changeMenu(current)
                        }
                    }
                } else {
                    Label(row.name, systemImage: "link").font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.mugshotSageText)
                }
            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            HStack(spacing: 6) {
                TextField("Amt", value: $row.amount, format: .number)
                    .keyboardType(.decimalPad).focused(focus, equals: .amount(row.id))
                    .accessibilityLabel("Amount for \(row.name)").frame(minHeight: 44)
                TextField("Unit", text: $row.unit)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused(focus, equals: .unit(row.id))
                    .accessibilityLabel("Unit for \(row.name)").frame(minHeight: 44)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : 110)
            Button("Remove \(row.name)", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                .foregroundStyle(Color.roastBrown)
        }.padding(.vertical, 5)
    }
}

private struct RecipeBuilderStep: View {
    @Binding var step: HomePreparationStep
    let index: Int
    let ingredients: [HomeRecipeIngredient]
    let focus: FocusState<RecipeBuilderFocus?>.Binding
    let remove: () -> Void
    let move: () -> Void
    @State private var expanded = false
    @State private var timer = false
    private var named: [HomeRecipeIngredient] { ingredients.filter { !$0.name.recipeTrim.isEmpty } }
    private var caption: String {
        switch step.ingredientIDs?.count ?? 0 {
        case 0: "Link ingredients"
        case 1: "1 ingredient"
        case let n: "\(n) ingredients"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(index + 1)").font(.subheadline.bold())
                    .frame(minWidth: 29, minHeight: 29).background(Color.mugshotMint.opacity(0.45), in: Circle())
                TextField(index == 0 ? "How do you start?" : "What happens next?", text: $step.instruction, axis: .vertical)
                    .lineLimit(2...12).focused(focus, equals: .step(step.id)).accessibilityLabel("Step \(index + 1)")
                Button("Remove step \(index + 1)", systemImage: "minus.circle", action: remove)
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44).foregroundStyle(Color.roastBrown)
            }
            HStack {
                if !named.isEmpty {
                    Button(caption, systemImage: "link") { expanded.toggle() }
                        .font(.footnote.weight(.semibold)).frame(minHeight: 44)
                }
                Spacer(minLength: 0)
                Button("Timer", systemImage: "timer") { timer.toggle() }
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                if index > 0 {
                    Button("Move up", systemImage: "arrow.up", action: move)
                        .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
            }
            if step.isHidden == true { Text("Hidden during preparation").font(.caption).foregroundStyle(Color.roastBrown) }
            if timer || step.waitSeconds != nil {
                HStack {
                    Text("Wait")
                    TextField("Seconds", value: $step.waitSeconds, format: .number)
                        .keyboardType(.decimalPad).focused(focus, equals: .timer(step.id))
                        .multilineTextAlignment(.trailing).accessibilityLabel("Wait time in seconds")
                    Text("sec")
                }.frame(minHeight: 44)
            }
            if expanded {
                TastingLensFlowLayout(spacing: 6) {
                    ForEach(named) { ingredient in
                        let selected = step.ingredientIDs?.contains(ingredient.id) ?? false
                        Button {
                            var ids = step.ingredientIDs ?? []
                            if selected { ids.removeAll { $0 == ingredient.id } } else { ids.append(ingredient.id) }
                            step.ingredientIDs = ids.isEmpty ? nil : ids
                        } label: {
                            Label(ingredient.name, systemImage: selected ? "checkmark" : "plus")
                                .font(.footnote.weight(.medium)).padding(.horizontal, 11).frame(minHeight: 44)
                                .background(selected ? Color.mugshotMint.opacity(0.4) : Color.creamWhite, in: Capsule())
                        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }.padding(.vertical, 9)
    }
}

private struct RecipeBuilderLinks: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    @Binding var draft: HomeRecipeEditorDraft
    let owner: LocalAccountScope
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    private var candidates: [RecipeComponentChoice] {
        let existing = Set(draft.content.ingredients.compactMap { $0.recipe?.recipeID })
        return store.workspace.availableComponents.filter { item in
            guard !existing.contains(item.id), search.isEmpty || item.name.localizedStandardContains(search) else { return false }
            let link = HomeRecipeReference(recipeID: item.id, versionID: item.version)
            let candidate = HomeRecipeContent(ingredients: [.init(name: item.name, recipe: link)])
            return !store.workspace.wouldCreateCycle(recipeID: draft.recipeID ?? draft.id, content: candidate)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if owner == store.scope {
                    if candidates.isEmpty { Text("No other homemade ingredients here.").foregroundStyle(Color.roastBrown) }
                    ForEach(candidates) { item in
                        Button {
                            guard owner == store.scope else { return }
                            let link = HomeRecipeReference(recipeID: item.id, versionID: item.version)
                            draft.content.ingredients.append(.init(name: item.name, unit: "ml", recipe: link))
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                RecipeArtwork(store: store, id: item.id, name: item.name, ratio: 1, radius: 12).frame(width: 62)
                                VStack(alignment: .leading) {
                                    Text(item.name).font(.headline)
                                    if !item.credit.isEmpty { Text(item.credit).font(.caption) }
                                }
                                Spacer()
                                Image(systemName: "plus")
                            }
                        }.buttonStyle(.plain).accessibilityIdentifier("builder.item.\(item.id)")
                    }
                }
            }
            .navigationTitle("From recipes").navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .searchable(text: $search, prompt: "Find syrup, foam & more")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}
