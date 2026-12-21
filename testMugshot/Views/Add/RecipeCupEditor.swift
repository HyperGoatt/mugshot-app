import SwiftUI

/// A local edit until the person explicitly chooses to use this cup.
struct RecipeCupEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var cup: HomeRecipeContent
    @State private var extra = ""
    @State private var library = HomeLibrarySnapshot.empty
    let owner: LocalAccountScope
    let apply: (HomeRecipeContent) -> Void

    init(cup: HomeRecipeContent, owner: LocalAccountScope, apply: @escaping (HomeRecipeContent) -> Void) {
        _cup = State(initialValue: cup)
        self.owner = owner
        self.apply = apply
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Drink name", text: $cup.name)
                } footer: {
                    Text("Changes are just for this cup. You can keep a new amount when you log the sip.")
                }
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
                }
                Section("Method") {
                    Picker("Made with", selection: $cup.method) {
                        ForEach(HomeBrewMethod.allCases) { method in Text(method.title).tag(method) }
                    }
                }
                RecipeEquipmentFields(coffee: $cup.coffee, equipment: $cup.equipment, library: library)
            }
            .scrollContentBackground(.hidden).background(Color.creamWhite)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Adjust this cup").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        add()
                        cup.name = cup.name.recipeTrim
                        apply(cup)
                        dismiss()
                    }
                    .disabled(cup.name.recipeTrim.isEmpty || cup.ingredients.contains {
                        $0.name.recipeTrim.isEmpty || ($0.amount ?? 1) <= 0
                    })
                }
            }
            .onAppear { library = HomeLibraryStore.shared.load(in: owner) }
        }.tint(.mugshotSageText)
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
