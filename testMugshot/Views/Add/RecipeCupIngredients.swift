import SwiftUI

struct RecipePortionRows: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    @Binding var cup: HomeRecipeContent
    @Binding var batches: [UUID: UUID]?
    var instruction: HomePreparationStep?
    var allowBatches = true
    @State private var editing: UUID?
    @State private var linked: HomeRecipeIngredient?
    @Environment(\.dynamicTypeSize) private var type

    private var visible: [HomeRecipeIngredient] {
        guard let instruction else { return cup.ingredients }
        let rows = RecipeGuideLogic.visible(cup.ingredients, step: instruction)
        guard let editing else { return rows }
        // Hold focus when an inline substitution changes the matching word.
        let visibleIDs = Set(rows.map(\.id))
        return cup.ingredients.filter { $0.id == editing || visibleIDs.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let rows = visible
            ForEach(rows) { row in
                if row.id != rows.first?.id { Divider() }
                let layout = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    if let ref = row.recipe, store.workspace.version(ref) != nil {
                        Button { linked = row } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Label(row.name, systemImage: "book").font(.body.weight(.medium))
                                if let batchID = batches?[ref.recipeID],
                                   let batch = store.workspace.batches(for: ref.recipeID).first(where: { $0.id == batchID && $0.recipe == ref }) {
                                    Text(batch.batchSummary).font(.caption)
                                } else if allowBatches && RecipeGuideLogic.canSelect(ref, in: cup.ingredients)
                                            && store.workspace.batches(for: ref.recipeID).contains(where: { $0.recipe == ref }) {
                                    Text("Choose a batch").font(.caption)
                                }
                            }.frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("recipe.link.\(row.id)")
                    } else {
                        Text(row.name).foregroundStyle(Color.espressoBrown)
                    }
                    if !type.isAccessibilitySize { Spacer(minLength: 4) }
                    Button { editing = editing == row.id ? nil : row.id } label: {
                        HStack(spacing: 6) {
                            Text(row.recipeAmount.isEmpty ? "To taste" : row.recipeAmount)
                            Image(systemName: "pencil").font(.caption)
                        }
                        .font(.subheadline.bold()).foregroundStyle(Color.mugshotSageText)
                        .padding(.horizontal, 12).frame(minHeight: 42)
                        .background(Color.mugshotMint.opacity(0.24), in: RoundedRectangle(cornerRadius: 14))
                        .frame(minHeight: 44)
                    }
                    .accessibilityHint("Change \(row.name) for this preparation")
                    .accessibilityIdentifier("recipe.amount.\(row.id)")
                }.padding(.vertical, 4)
                if editing == row.id {
                    PortionAdjustment(item: row) { newValue in
                        if let i = cup.ingredients.firstIndex(where: { $0.id == newValue.id }) {
                            cup.ingredients[i] = newValue
                        }
                    } done: {
                        editing = nil
                    }
                }
            }
        }
        .sheet(item: $linked) { row in
            if let ref = row.recipe, let part = store.workspace.version(ref) {
                NavigationStack {
                    MakingRecipeReference(store: store, cup: part.content, serving: row.recipeAmount,
                                          part: allowBatches && RecipeGuideLogic.canSelect(ref, in: cup.ingredients) ? ref : nil,
                                          selected: $batches)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { linked = nil } }
                        }
                        .navigationDestination(for: RecipeShelfRoute.self) { route in
                            if case .detail(let child, let amount) = route, let content = store.workspace.version(child)?.content {
                                MakingRecipeReference(store: store, cup: content, serving: amount)
                            }
                        }
                }.tint(.mugshotSageText)
            }
        }
    }
}

private struct PortionAdjustment: View {
    let item: HomeRecipeIngredient
    let change: (HomeRecipeIngredient) -> Void
    let done: () -> Void
    @State private var raw: String
    @State private var name: String
    @State private var unit: String
    @Environment(\.dynamicTypeSize) private var type

    init(item: HomeRecipeIngredient, change: @escaping (HomeRecipeIngredient) -> Void, done: @escaping () -> Void) {
        self.item = item
        self.change = change
        self.done = done
        _raw = State(initialValue: RecipePortion(name: item.name, amount: item.amount).quantity)
        _name = State(initialValue: item.name)
        _unit = State(initialValue: item.unit)
    }

    private var value: Double? {
        Double(raw.recipeTrim.replacingOccurrences(of: ",", with: "."))
    }

    private var valid: Bool {
        !name.recipeTrim.isEmpty && (raw.recipeTrim.isEmpty || (value.map { $0.isFinite && $0 > 0 } ?? false))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Button { step(-1) } label: { Image(systemName: "minus").frame(width: 44, height: 44) }
                    .disabled((value ?? 0) <= 1).accessibilityLabel("Decrease amount")
                TextField("Amount", text: $raw).keyboardType(.decimalPad)
                    .minimumScaleFactor(0.6).multilineTextAlignment(.center).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Amount of \(item.name)").accessibilityIdentifier("recipe.inline.amount")
                Button { step(1) } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                    .accessibilityLabel("Increase amount")
                Button(action: done) { Image(systemName: "checkmark.circle.fill").frame(width: 44, height: 44) }
                    .accessibilityLabel("Done").disabled(!valid).accessibilityIdentifier("recipe.inline.done")
            }
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                if item.recipe == nil {
                    TextField("Ingredient", text: $name).accessibilityLabel("Ingredient for today")
                }
                TextField("Unit", text: $unit).textInputAutocapitalization(.never)
                    .frame(maxWidth: type.isAccessibilitySize ? .infinity : 105)
                    .accessibilityLabel("Unit for today")
            }.textFieldStyle(.roundedBorder)
            if item.recipe == nil && item.name.ingredientKey.contains("milk") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(["Oat milk", "Milk", "Almond milk", "Soy milk"], id: \.self) { title in
                            Button(title) {
                                name = title
                                apply(newName: title)
                                if valid { done() }
                            }.font(.subheadline.bold()).padding(.horizontal, 12).frame(minHeight: 44)
                                .background(Color.mugshotMint.opacity(0.24), in: Capsule())
                        }
                    }
                }
            }
            if !valid {
                Text("Enter a name and a positive amount, or leave the amount blank.")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
            }
        }
        .padding(.bottom, 12)
        .onChange(of: [raw, name, unit]) { _, _ in apply() }
    }

    private func step(_ delta: Double) {
        let new = (value ?? 0) + delta
        guard new > 0, new.isFinite else { return }
        raw = RecipePortion(name: item.name, amount: new).quantity
    }

    private func apply(newName: String? = nil) {
        guard valid else { return }
        var result = item
        if item.recipe == nil { result.name = newName ?? name.recipeTrim }
        result.amount = value
        result.unit = unit.recipeTrim
        if result != item { change(result) }
    }
}

struct RecipeIngredients: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let cup: HomeRecipeContent
    var adjust: (() -> Void)?

    var body: some View {
        if !cup.ingredients.isEmpty || adjust != nil {
            HStack {
                Text("Ingredients").mugshotDisplay(size: 26)
                Spacer()
                if let adjust {
                    Button("Adjust this cup", action: adjust).frame(minHeight: 44).accessibilityIdentifier("recipe.adjust")
                }
            }
            ForEach(cup.ingredients) { row in
                if let ref = row.recipe, let part = store.workspace.version(ref) {
                    NavigationLink(value: RecipeShelfRoute.detail(ref, serving: row.recipeAmount)) {
                        HStack {
                            RecipeArtwork(store: store, id: ref.recipeID, name: part.content.name, ratio: 1, radius: 10)
                                .frame(width: 44)
                            Text(row.name).font(.headline)
                            Spacer()
                            Text(row.recipeAmount)
                            Image(systemName: "chevron.right").font(.caption)
                        }.accessibilityElement(children: .combine)
                    }
                    .accessibilityIdentifier("recipe.reference.\(row.id)")
                } else { HomeRecipeValue(row.name, value: row.recipeAmount) }
            }
        }
    }
}

struct RecipeDirections: View {
    let cup: HomeRecipeContent
    var jump: ((Int) -> Void)?
    var active: Int?
    var body: some View {
        if !cup.visibleSteps.isEmpty {
            Text("Steps").mugshotDisplay(size: 26).padding(.top, 6)
            ForEach(Array(cup.visibleSteps.enumerated()), id: \.element.id) { i, step in
                if let jump {
                    Button { jump(i) } label: {
                        row(i, step)
                    }.buttonStyle(.plain).accessibilityIdentifier("recipe.step.\(i)")
                } else { row(i, step) }
            }
        }
    }

    private func row(_ i: Int, _ step: HomePreparationStep) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(i + 1)").bold().foregroundStyle(Color.mugshotSageText)
            Text(step.instruction).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, active == i ? 12 : 0).padding(.vertical, 3)
        .background(active == i ? Color.mugshotMint.opacity(0.3) : .clear, in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
    }
}

struct RecipePrimaryStyle: ButtonStyle {
    var filled = true
    var guide = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(filled && guide ? Color.foamWhite : Color.espressoBrown)
            .background(filled ? (guide ? Color.mugshotSageText : Color.mugshotMint) : Color.foamWhite, in: Capsule())
            .shadow(color: Color.espressoBrown.opacity(0.08), radius: 6, y: 2)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}
