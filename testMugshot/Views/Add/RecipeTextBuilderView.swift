import SwiftUI

struct RecipeTextBuilderView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let asComponent: Bool
    let including: HomeRecipeReference?
    let onUse: (RecipeUse) -> Void
    let onSaved: (UUID) -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var owner: LocalAccountScope?
    @State private var mode = "Choose items"
    @State private var search = ""
    @State private var writing = ""
    @State private var previousWriting = ""
    @State private var draft = RecipeImport()
    @State private var reviewing = false
    @State private var editing = false
    @State private var showAll = false
    @State private var problem: String?
    @State private var ingredients: [String] = []
    @State private var writtenRecipe: RecipeImport?
    @State private var addedTextIDs = Set<UUID>()

    private var records: [HomeRecipeRecord] {
        let term = search.recipeTrim
        return store.workspace.libraryItems.filter { item in
            item.reference != nil && (term.isEmpty || item.displayName.localizedStandardContains(term))
        }
    }
    private var choices: [String] {
        let defaults = asComponent
            ? ["Cream", "Vanilla", "Brown sugar", "Water", "Cinnamon", "Milk", "Honey"]
            : ["Espresso", "Ice", "Oat milk", "Cold brew", "Matcha", "Tea", "Cinnamon", "Vanilla"]
        var seen = Set<String>()
        let term = search.recipeTrim
        var values = (defaults + ingredients).filter {
            (term.isEmpty || $0.localizedStandardContains(term)) && seen.insert($0.ingredientKey).inserted
        }
        if !term.isEmpty, !seen.contains(term.ingredientKey) { values.insert(term, at: 0) }
        return values
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(asComponent ? "New component" : "New drink")
                    .mugshotDisplay(size: 32).accessibilityAddTraits(.isHeader)
                MugshotSegmentedControl(options: ["Choose items", "Write it down"], selection: $mode, title: { $0 },
                                        stacksAtAccessibilitySizes: true)
                if mode == "Choose items" {
                    RecipeSearchField(text: $search, prompt: "Find a recipe or ingredient")
                    savedItems
                    ingredientChips
                } else {
                    Text("Write the ingredients and steps in your own words. Put each on a new line.")
                        .foregroundStyle(Color.roastBrown)
                    TextField("Oat latte\n2 shots espresso\nOat milk\nPour over ice", text: $writing, axis: .vertical)
                        .lineLimit(7...16).padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityIdentifier("recipes.write")
                    if !draft.drink.items.isEmpty {
                        Text("Already in this cup").font(.headline)
                        Text(draft.drink.items.map(\.name).joined(separator: ", "))
                    }
                }
                if textSize.isAccessibilitySize { reviewAction }
            }
            .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 20).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { Label("Private", systemImage: "lock").font(.caption) } }
        .safeAreaInset(edge: .bottom) {
            if !textSize.isAccessibilitySize { reviewAction }
        }
        .background(Color.creamWhite.ignoresSafeArea())
        .navigationDestination(isPresented: $reviewing) { review }
        .sheet(item: $writtenRecipe) { recipe in
            RecipeImportReview(recipe, components: store.workspace.availableComponents, onSave: { entry, confirmed in
                guard let owner else { throw RecipeImportError.changedAccount }
                if confirmed { try save(entry, owner: owner) }
                else { try RecipeInboxCoordinator.shared.complete(entry, confirmed: false, owner: owner) }
            }, onClose: { writtenRecipe = nil })
        }
        .task {
            guard owner == nil else { return }
            owner = store.scope
            draft.asComponent = asComponent
            if let including, let part = store.workspace.version(including) {
                toggle(part.content.name, link: including)
            }
            let snapshot = store.workspace
            let labels = await Task.detached { RecipeIngredientIndex(snapshot).ingredients }.value
            if !Task.isCancelled, owner == store.scope { ingredients = labels }
        }
    }

    @ViewBuilder private var savedItems: some View {
        let results = records
        if !results.isEmpty {
            HStack {
                Text("From your library").font(.headline)
                Spacer()
                if results.count > 4 {
                    Button(showAll ? "Show less" : "See all") { showAll.toggle() }.frame(minHeight: 44)
                }
            }
            RecipeGrid {
                ForEach(results.prefix(showAll || !search.isEmpty ? results.count : 4)) { item in
                    let taken = draft.drink.items.contains { $0.componentID == item.id }
                    Button {
                        if let link = item.reference { toggle(item.displayName, link: link) }
                    } label: {
                        RecipeTile(store: store, id: item.id, name: item.displayName, ratio: 1.55, selected: taken)
                    }
                    .buttonStyle(.plain).accessibilityValue(taken ? "Selected" : "Add to drink")
                    .accessibilityIdentifier("builder.item.\(item.id)")
                }
            }
        }
    }

    private var ingredientChips: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(store.workspace.libraryItems.isEmpty && !asComponent ? "Start with a base" : "Ingredients").font(.headline)
            TastingLensFlowLayout(spacing: 8) {
                ForEach(choices.prefix(search.isEmpty ? 18 : 30), id: \.self) { item in
                    let chosen = draft.drink.items.contains { $0.name.ingredientKey == item.ingredientKey && $0.componentID == nil }
                    Button { toggle(item, link: nil) } label: {
                        HStack(spacing: 8) {
                            Text(item)
                            Image(systemName: chosen ? "checkmark" : "plus").foregroundStyle(Color.mugshotSageText)
                        }
                        .font(.subheadline.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 44)
                        .background(chosen ? Color.mugshotMint.opacity(0.38) : Color.foamWhite, in: Capsule())
                        .overlay(Capsule().stroke(Color.mugshotLine))
                    }.buttonStyle(.plain).accessibilityLabel(item).accessibilityValue(chosen ? "Selected" : "Add ingredient")
                }
            }
        }
    }

    private var review: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                TextField(asComponent ? "Component name" : "Drink name", text: $draft.drink.name, axis: .vertical)
                    .mugshotDisplay(size: 27)
                    .accessibilityIdentifier("builder.name")
                if let content = try? content() {
                    RecipeIngredients(store: store, cup: content)
                    RecipeDirections(cup: content)
                }
                RecipeComponentLinks(items: $draft.drink.items, choices: store.workspace.availableComponents)
                Button("Edit amounts & steps", systemImage: "pencil") { editing = true }.frame(minHeight: 44)
                    .accessibilityIdentifier("builder.edit")
                if let problem { Text(problem).foregroundStyle(Color.roastBrown) }
                if textSize.isAccessibilitySize { saveActions }
            }
            .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity).padding(20)
        }
        .navigationTitle("Review recipe").navigationBarTitleDisplayMode(.inline)
        .background(Color.creamWhite)
        .navigationDestination(isPresented: $editing) { RecipePortionEditor(part: $draft.drink) }
        .safeAreaInset(edge: .bottom) {
            if !textSize.isAccessibilitySize { saveActions }
        }
    }

    private var reviewAction: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !draft.drink.items.isEmpty {
                Text(draft.drink.items.map(\.name).joined(separator: " · ")).font(.footnote)
                    .foregroundStyle(Color.roastBrown).lineLimit(2)
            }
            let ready = draft.drink.hasDetails || !writing.recipeTrim.isEmpty
            Button("Review recipe", action: preview)
                .buttonStyle(RecipeActionStyle(primary: ready)).disabled(!ready)
                .accessibilityIdentifier("recipes.reviewNew")
        }
        .padding(.horizontal, 20).padding(.vertical, 10).background(Color.creamWhite)
        .overlay(alignment: .top) { Divider() }
    }

    private var saveActions: some View {
        VStack(spacing: 6) {
            if !asComponent {
                Button("Add to this cup") {
                    do {
                        let cup = try content()
                        guard store.scope == owner else { throw RecipeImportError.changedAccount }
                        if let warning = cup.validationMessage { throw HomeRecipeWorkspaceError.invalid(warning) }
                        onUse(.init(content: store.workspace.setup(for: cup), action: .setup))
                    } catch { problem = error.localizedDescription }
                }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("builder.cup")
            }
            Button(asComponent ? "Save component" : "Save as a new recipe") {
                do {
                    guard let owner else { throw RecipeImportError.changedAccount }
                    try save(draft, owner: owner)
                } catch { problem = error.localizedDescription }
            }.buttonStyle(RecipeActionStyle(primary: asComponent)).accessibilityIdentifier("builder.save")
        }.padding(.horizontal, 20).padding(.vertical, 10).background(Color.creamWhite)
    }

    private func save(_ value: RecipeImport, owner: LocalAccountScope) throws {
        let id = try store.accept(value, owner: owner)
        onSaved(id)
        Task { await store.synchronize() }
    }

    private func content() throws -> HomeRecipeContent {
        try draft.drink.content(in: store.workspace, type: asComponent ? .component : .drink, source: "", creator: "")
    }

    private func toggle(_ name: String, link: HomeRecipeReference?) {
        if let index = draft.drink.items.firstIndex(where: { row in
            if let id = link?.recipeID { return row.componentID == id }
            return row.componentID == nil && row.name.ingredientKey == name.ingredientKey
        }) {
            draft.drink.items.remove(at: index)
        } else {
            draft.drink.items.append(.init(name: name.recipeTrim, componentID: link?.recipeID, savedVersionID: link?.versionID))
        }
        search = ""
    }

    private func preview() {
        if writing != previousWriting && !writing.recipeTrim.isEmpty {
            var result = RecipeReader.read(writing)
            result.asComponent = asComponent
            let retained = draft.drink.items.filter { !addedTextIDs.contains($0.id) }
            if !result.components.isEmpty {
                result.drink.items.insert(contentsOf: retained, at: 0)
                writtenRecipe = result
                return
            }
            if result.drink.name.recipeTrim.isEmpty { result.drink.name = draft.drink.name }
            if !result.drink.hasDetails {
                result.drink.items = writing.split(separator: "\n").map { .parse(String($0)) }
                result.drink.name = draft.drink.name
            }
            addedTextIDs = Set(result.drink.items.map(\.id))
            result.drink.items.insert(contentsOf: retained, at: 0)
            draft.drink = result.drink
            previousWriting = writing
        }
        if draft.drink.name.recipeTrim.isEmpty {
            let items = draft.drink.items
            let base = items.first { entry in
                if let id = entry.componentID { return store.workspace.record(id)?.isComponent == false }
                return ["espresso", "cold brew", "matcha", "tea"].contains(entry.name.ingredientKey)
            } ?? items.first
            let other = items.first { $0.id != base?.id && $0.name.ingredientKey != "ice" }
            draft.drink.name = [base?.name, other?.name].compactMap { $0 }.joined(separator: " with ")
        }
        problem = nil
        reviewing = true
    }
}
