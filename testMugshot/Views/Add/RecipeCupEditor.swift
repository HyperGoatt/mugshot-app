import SwiftUI

/// Edits are local to this make. A second, explicit decision is required to
/// remember any equipment, coffee or preparation settings for another day.
struct RecipeCupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cup: HomeRecipeContent
    @State private var extra = ""
    @State private var library = HomeLibrarySnapshot.empty
    @State private var remember = false
    @State private var forget = false
    @State private var problem: String?
    @State private var profile: [String: RecipeCollection.Setup] = [:]
    @State private var prior: [String: RecipeCollection.Setup] = [:]
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let recipeID: UUID?
    let advanced: Bool
    let showName: Bool
    let apply: (HomeRecipeContent) -> Void
    private var isBatch: Bool { cup.template == .component }
    private var key: String { cup.method.rawValue }

    init(cup: HomeRecipeContent, owner: LocalAccountScope, store: HomeRecipeWorkspaceStore,
         recipeID: UUID? = nil, advanced: Bool = false, apply: @escaping (HomeRecipeContent) -> Void) {
        _cup = State(initialValue: cup)
        self.store = store
        self.owner = owner
        self.recipeID = recipeID
        self.advanced = advanced
        self.showName = !advanced || cup.name.recipeTrim.isEmpty
        self.apply = apply
    }

    var body: some View {
        NavigationStack {
            Form {
                if showName {
                    Section {
                        TextField(isBatch ? "Batch name" : "Drink name", text: $cup.name)
                    } footer: {
                        Text(isBatch ? "Changes are just for this batch." : "Changes are just for this cup. Your recipe stays as it was.")
                    }
                }
                if !advanced { ingredients }
                Section {
                    Picker("Made with", selection: Binding(get: { cup.method }, set: switchMethod)) {
                        ForEach(HomeBrewMethod.allCases) { method in Text(method.title).tag(method) }
                    }
                    if cup.method == .other { TextField("Method name", text: $cup.customMethodName) }
                    if let saved = prior[key] {
                        if forget {
                            Button("Undo forget") { forget = false }
                        } else {
                            Button("Use my setup") { recall(saved) }
                            Button("Forget setup", role: .destructive) { forget = true; remember = false }
                        }
                    }
                } header: { Text("Method") }
                if advanced {
                    fields
                    RecipeEquipmentFields(coffee: $cup.coffee, equipment: $cup.equipment, library: library)
                    Section {
                        Toggle(prior[key] == nil ? "Remember this setup" : "Update my setup", isOn: $remember)
                            .onChange(of: remember) { _, value in if value { forget = false } }
                            .accessibilityIdentifier("recipe.remember")
                    } footer: {
                        Text("Save these settings privately for \(cup.methodDisplayName.lowercased()). Recipes and past sips stay the same.")
                    }
                } else {
                    Section {
                        NavigationLink("Equipment and brewing") {
                            Form {
                                fields
                                RecipeEquipmentFields(coffee: $cup.coffee, equipment: $cup.equipment, library: library)
                            }.homeRecipePage().navigationTitle("Prep details").navigationBarTitleDisplayMode(.inline)
                        }
                    }
                }
                if let problem { Text(problem).foregroundStyle(Color.roastBrown) }
            }
            .homeRecipePage()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(advanced ? "Prep details" : (isBatch ? "Adjust batch" : "Adjust this cup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(advanced ? "Apply" : "Done", action: finish)
                        .disabled(!valid).accessibilityIdentifier("recipe.adjust.done")
                }
            }
            .onAppear {
                guard owner == store.scope else { dismiss(); return }
                library = HomeLibraryStore.shared.load(in: owner)
                prior = store.workspace.library.setups
            }
        }.tint(.mugshotSageText)
    }

    private var valid: Bool {
        !cup.name.recipeTrim.isEmpty && cup.name.recipeTrim.count <= 120 && cup.targets.isValid &&
        cup.ingredients.allSatisfy { !$0.name.recipeTrim.isEmpty && ($0.amount.map { $0.isFinite && $0 > 0 } ?? true) }
    }

    private var ingredients: some View {
        Section("Ingredients") {
            ForEach($cup.ingredients) { $item in
                VStack(alignment: .leading, spacing: 8) {
                    if item.recipe != nil { Text(item.name).font(.headline) }
                    else { TextField("Ingredient", text: $item.name, axis: .vertical) }
                    HStack {
                        TextField("Amount", value: $item.amount, format: .number)
                            .keyboardType(.decimalPad)
                            .accessibilityLabel("Amount of \(item.name)")
                            .accessibilityIdentifier("cup.amount.\(item.id)")
                        Divider()
                        TextField("Unit", text: $item.unit)
                            .textInputAutocapitalization(.never)
                            .accessibilityLabel("Unit for \(item.name)")
                    }.foregroundStyle(Color.roastBrown)
                }
            }.onDelete { cup.ingredients.remove(atOffsets: $0) }
            HStack {
                TextField("Add an ingredient", text: $extra).onSubmit(add)
                Button("Add", action: add).disabled(extra.recipeTrim.isEmpty)
            }
            if !choices.isEmpty {
                Menu("Add syrup, foam or another ingredient", systemImage: "plus") {
                    ForEach(choices) { option in
                        Button(option.displayName) {
                            cup.ingredients.append(.init(name: option.displayName, unit: "ml", recipe: option.reference))
                        }
                    }
                }
            }
        }
    }

    private var choices: [HomeRecipeRecord] {
        store.workspace.libraryItems.filter { part in
            guard part.isComponent, let ref = part.reference, ref.recipeID != recipeID,
                  !cup.ingredients.contains(where: { $0.recipe?.recipeID == part.id }) else { return false }
            guard let recipeID else { return true }
            var candidate = cup
            candidate.ingredients.append(.init(name: part.displayName, recipe: ref))
            return !store.workspace.wouldCreateCycle(recipeID: recipeID, content: candidate)
        }
    }

    private var fields: some View {
        Section("Preparation") {
            if cup.method != .other {
                HomeConfiguredTargetsEditor(content: $cup)
            }
            TextField("Technique", text: technique, axis: .vertical).lineLimit(2...6)
        }
    }

    private var technique: Binding<String> {
        Binding(get: { cup.fields.first { $0.stableKey == "personal-technique" }?.value ?? "" },
                set: { text in
                    if let i = cup.fields.firstIndex(where: { $0.stableKey == "personal-technique" }) {
                        if text.isEmpty { cup.fields.remove(at: i) } else { cup.fields[i].value = text }
                    } else if !text.isEmpty {
                        cup.fields.append(.init(label: "Technique", value: text, stableKey: "personal-technique"))
                    }
                })
    }

    private var current: RecipeCollection.Setup {
        var result = RecipeCollection.Setup(coffee: cup.coffee, equipment: cup.equipment)
        result.targets = cup.targets
        result.technique = technique.wrappedValue.remoteTrimmedNonEmpty
        return result
    }

    private func switchMethod(_ method: HomeBrewMethod) {
        guard method != cup.method else { return }
        profile[key] = current
        cup.method = method
        cup.metricConfiguration = nil
        remember = false
        forget = false
        recall(profile[key] ?? prior[key] ?? .init())
    }

    private func recall(_ value: RecipeCollection.Setup) {
        cup.coffee = value.coffee
        cup.equipment = value.equipment
        cup.targets = value.targets ?? .init(calculation: .output)
        technique.wrappedValue = value.technique ?? ""
    }

    private func finish() {
        guard owner == store.scope else { dismiss(); return }
        add()
        guard valid else { problem = "Check the ingredient names and amounts."; return }
        cup.name = cup.name.recipeTrim
        cup.equipment.removeAll { $0.displayName.recipeTrim.isEmpty }
        if remember || forget {
            do {
                try store.mutate { state in
                    guard state.library.setups[key] == prior[key] else { throw HomeRecipeWorkspaceError.conflict }
                    state.library.setups[key] = forget ? nil : current
                }
                Task { await store.synchronize() }
            } catch { problem = error.localizedDescription; return }
        }
        apply(cup)
        dismiss()
    }

    private func add() {
        guard !extra.recipeTrim.isEmpty else { return }
        let row = RecipePortion.parse(extra)
        cup.ingredients.append(.init(name: row.name, amount: row.amount, unit: row.unit))
        extra = ""
    }
}

struct RecipeSetupPreferences: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    @Environment(\.dismiss) private var dismiss
    @State private var method = HomeBrewMethod.espresso
    @State private var choices: [String: RecipeCollection.Setup] = [:]
    @State private var original: [String: RecipeCollection.Setup] = [:]
    @State private var library = HomeLibrarySnapshot.empty
    @State private var owner: LocalAccountScope?
    @State private var problem: String?

    private var setup: Binding<RecipeCollection.Setup> {
        Binding(get: { choices[method.rawValue] ?? .init() }, set: { choices[method.rawValue] = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Method", selection: $method) {
                        ForEach(HomeBrewMethod.allCases) { method in Text(method.title).tag(method) }
                    }
                } footer: {
                    Text("Optional shortcuts for new cups. A recipe’s own choices take priority. Change anything while you make it.")
                }
                RecipeEquipmentFields(coffee: setup.coffee, equipment: setup.equipment, library: library)
                if let problem { Text(problem).foregroundStyle(Color.roastBrown) }
            }
            .id(method)
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("My usual setup").navigationBarTitleDisplayMode(.inline)
            .onAppear {
                guard owner == nil else { return }
                owner = store.scope
                library = HomeLibraryStore.shared.load(in: store.scope)
                choices = store.workspace.library.setups
                original = choices
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }.tint(.mugshotSageText)
    }

    private func save() {
        guard store.scope == owner else { dismiss(); return }
        do {
            try store.mutate { state in
                for (key, value) in choices where value != original[key] {
                    guard state.library.setups[key] == original[key] else { throw HomeRecipeWorkspaceError.conflict }
                    var next = value
                    next.equipment.removeAll { $0.displayName.recipeTrim.isEmpty }
                    state.library.setups[key] = next == .init() ? nil : next
                }
            }
            Task { await store.synchronize() }
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

private struct RecipeEquipmentFields: View {
    @Binding var coffee: CoffeeBagSnapshot?
    @Binding var equipment: [EquipmentSnapshot]
    let library: HomeLibrarySnapshot

    var body: some View {
        Section("Coffee") {
            if !library.bags.isEmpty {
                Menu("Choose a coffee") {
                    ForEach(library.bags) { bag in
                        if let name = bag.safeSnapshot.displayName {
                            Button(name) {
                                // A reusable coffee identity survives the end of a bag.
                                coffee = CoffeeBagSnapshot(roaster: bag.safeSnapshot.roaster, name: bag.safeSnapshot.name)
                            }
                        }
                    }
                    Button("Skip coffee") { coffee = nil }
                }
            }
            TextField("Coffee name", text: field(\.name))
            TextField("Roaster", text: field(\.roaster))
        }
        Section("Equipment") {
            ForEach(EquipmentRole.allCases) { role in
                if let value = equipment.first(where: { $0.role == role }) {
                    VStack(alignment: .leading) {
                        Text(role.title).font(.caption).foregroundStyle(Color.roastBrown)
                        TextField(role.title, text: Binding(get: {
                            equipment.first(where: { $0.role == role })?.displayName ?? ""
                        }, set: { name in
                            if let index = equipment.firstIndex(where: { $0.role == role }) {
                                equipment[index] = EquipmentSnapshot(role: role, displayName: name)
                            }
                        }))
                    }
                    .swipeActions { Button("Remove", role: .destructive) { equipment.removeAll { $0.role == value.role } } }
                }
            }
            Menu("Add equipment") {
                ForEach(library.activeEquipment) { gear in
                    Button(gear.displayName) { choose(gear.snapshot) }
                }
                Section("Enter a name") {
                    ForEach(EquipmentRole.allCases) { role in
                        Button(role.title) { choose(.init(role: role, displayName: "")) }
                    }
                }
            }
        }
    }

    private func choose(_ choice: EquipmentSnapshot) {
        equipment.removeAll { $0.role == choice.role }
        equipment.append(choice)
    }

    private func field(_ key: WritableKeyPath<CoffeeBagSnapshot, String?>) -> Binding<String> {
        Binding(get: { coffee?[keyPath: key] ?? "" }, set: { text in
            var value = coffee ?? CoffeeBagSnapshot()
            value[keyPath: key] = text.isEmpty ? nil : text
            coffee = value.displayName == nil ? nil : value
        })
    }
}
