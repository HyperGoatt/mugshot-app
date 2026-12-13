import SwiftUI

struct HomeRecipeEditorView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    @Environment(\.dynamicTypeSize) private var textSize
    @State var draft: HomeRecipeEditorDraft
    let onSaved: (UUID) -> Void
    private let originalScope: LocalAccountScope
    @Environment(\.dismiss) private var dismiss
    @State private var advanced: Bool
    @State private var sourceExpanded: Bool
    @State private var showIngredients: Bool
    @State private var showSteps: Bool
    @State private var showOrganization: Bool
    @State private var showCustomFields: Bool
    @State private var showCoffeeLibrary: Bool
    @State private var linkedPicker: HomeRecipeLinkPickerPresentation?
    @State private var error: String?
    @State private var autosaveTask: Task<Void, Never>?
    @State private var didSave = false
    @State private var tagsText: String
    @State private var choicesText: [UUID: String]

    init(store: HomeRecipeWorkspaceStore, draft: HomeRecipeEditorDraft, onSaved: @escaping (UUID) -> Void) {
        self.store = store
        originalScope = store.scope
        _draft = State(initialValue: draft)
        self.onSaved = onSaved
        let content = draft.content
        _advanced = State(initialValue: content.targets.temperature != nil || !content.targets.grind.isEmpty
            || content.targets.preinfusion != nil || content.targets.pressure != nil)
        _sourceExpanded = State(initialValue: !content.sourceURL.isEmpty || !content.creatorCredit.isEmpty)
        _showIngredients = State(initialValue: content.template == .component || content.template == .drink || !content.ingredients.isEmpty)
        _showSteps = State(initialValue: content.template == .component || content.template == .drink || !content.steps.isEmpty)
        _showOrganization = State(initialValue: !content.yieldDescription.isEmpty || !content.tags.isEmpty || !content.notes.isEmpty)
        _showCustomFields = State(initialValue: !content.fields.isEmpty)
        _showCoffeeLibrary = State(initialValue: content.coffee != nil || !content.equipment.isEmpty)
        _tagsText = State(initialValue: content.tags.joined(separator: ", "))
        _choicesText = State(initialValue: Dictionary(uniqueKeysWithValues: content.fields.map {
            ($0.id, $0.choices.joined(separator: ", "))
        }))
    }

    var body: some View {
        Form {
            Section {
                TextField("Recipe name", text: $draft.content.name)
                    .mugshotInput()
                    .accessibilityIdentifier("home.recipe.name")
                    .font(.system(.title3, design: .serif))
                    .accessibilityHint("Required to save")
                Picker("Recipe type", selection: Binding(
                    get: { draft.content.template },
                    set: { changeTemplate(to: $0) }
                )) {
                    ForEach(HomeRecipeTemplate.allCases.filter { $0 != .coffee }) { template in
                        Text(template == .component ? "Component" : template.title).tag(template)
                    }
                }
                DisclosureGroup("Inspiration & credit", isExpanded: $sourceExpanded) {
                    TextField("Instagram, TikTok, or website link", text: $draft.content.sourceURL)
                        .mugshotInput()
                        .textInputAutocapitalization(.never).keyboardType(.URL)
                    TextField("Creator credit (optional)", text: $draft.content.creatorCredit)
                        .mugshotInput()
                }
            } header: {
                Text("Recipe name · required")
            } footer: {
                Text("Save to your private library. You can add the rest later.")
            }
            if draft.content.template == .coffee || draft.content.template == .preparation {
                Section("Preparation") {
                    Picker("Method", selection: Binding(get: { draft.content.method }, set: { method in
                        let previous = draft.content.method
                        draft.content.changeMethod(from: previous, to: method)
                        if method == .pourOver { showSteps = true }
                    })) {
                        ForEach(HomeBrewMethod.allCases) { Text($0.title).tag($0) }
                    }
                    .accessibilityIdentifier("home.recipe.method")
                    if draft.content.method == .other {
                        TextField("Custom method name", text: $draft.content.customMethodName)
                            .mugshotInput()
                            .accessibilityIdentifier("home.recipe.customMethodName")
                        Text("Add any text, number, duration, or choice fields below. Mugshot keeps this method name exactly as written.")
                            .font(.caption).foregroundStyle(Color.roastBrown)
                    }
                    if draft.content.metricConfiguration != nil {
                        HomeConfiguredTargetsEditor(content: $draft.content)
                    } else if draft.content.method != .other {
                        HomeTargetsEditor(targets: $draft.content.targets, method: draft.content.method, advanced: $advanced)
                    }
                    NavigationLink("Customize preparation fields") {
                        HomeRecipeFieldConfigurationScreen(content: $draft.content)
                    }
                }
                if showCoffeeLibrary {
                    Section("Beans and equipment") {
                        let library = HomeLibraryStore.shared.load(in: store.scope)
                        Menu(draft.content.coffee?.displayName ?? "Choose coffee (optional)") {
                            Button("None") { draft.content.coffee = nil }
                            ForEach(library.bags.filter { $0.status.isCurrent }) { bag in
                                Button(bag.displayName) { draft.content.coffee = bag.safeSnapshot }
                            }
                        }
                        ForEach(library.equipment.filter { $0.archivedAt == nil }) { gear in
                            Toggle(gear.displayName, isOn: Binding(get: {
                                draft.content.equipment.contains(gear.snapshot)
                            }, set: { selected in
                                draft.content.equipment.removeAll { $0 == gear.snapshot }
                                if selected { draft.content.equipment.append(gear.snapshot) }
                            }))
                        }
                    }
                }
            }
            if showIngredients {
                Section("Ingredients") {
                    ForEach($draft.content.ingredients) { $ingredient in
                        VStack(alignment: .leading) {
                            TextField("Ingredient", text: $ingredient.name)
                                .mugshotInput()
                                .frame(minHeight: 44)
                            let quantity = textSize >= .xxLarge
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                : AnyLayout(HStackLayout(spacing: 8))
                            quantity {
                                HomeNumberField(title: "Amount", value: $ingredient.amount)
                                TextField("Unit", text: $ingredient.unit)
                                    .mugshotInput()
                                    .frame(maxWidth: textSize >= .xxLarge ? .infinity : 78, minHeight: 44)
                                    .accessibilityLabel("Ingredient unit")
                            }
                            if ingredient.recipe != nil {
                                Label("Linked recipe version", systemImage: "link").font(.caption).foregroundStyle(Color.roastBrown)
                                Button("Use as plain ingredient") { ingredient.recipe = nil }
                                    .buttonStyle(SecondaryButtonStyle())
                            }
                        }
                    }
                    .onDelete { draft.content.ingredients.remove(atOffsets: $0) }
                    .onMove { draft.content.ingredients.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add ingredient", systemImage: "plus") { draft.content.ingredients.append(HomeRecipeIngredient()) }
                    Button("Link a saved recipe", systemImage: "link") { linkedPicker = HomeRecipeLinkPickerPresentation() }
                        .accessibilityIdentifier("home.recipe.link")
                }
            }
            if showSteps {
                Section(draft.content.method == .pourOver ? "Pouring steps" : "Instructions") {
                    ForEach($draft.content.steps) { $step in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Instruction", text: $step.instruction, axis: .vertical)
                                .mugshotInput()
                            Toggle("Show when making", isOn: Binding(get: { step.isHidden != true }, set: { step.isHidden = !$0 }))
                            HomeNumberField(title: "Start at (seconds)", value: $step.startSeconds)
                            HomeNumberField(title: "Wait (seconds)", value: $step.waitSeconds)
                            if draft.content.method == .pourOver {
                                Picker("Water", selection: $step.waterMode) {
                                    ForEach(HomeWaterTargetMode.allCases, id: \.self) { Text($0.title).tag($0) }
                                }
                                HomeNumberField(title: "Water (g)", value: $step.waterGrams)
                            }
                        }
                    }
                    .onDelete { draft.content.steps.remove(atOffsets: $0) }
                    .onMove { draft.content.steps.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add step", systemImage: "plus") { draft.content.steps.append(HomePreparationStep()) }
                }
            }
            if showOrganization {
                Section("Yield and organization") {
                    TextField("Servings", value: $draft.content.servings, format: .number).keyboardType(.decimalPad)
                        .mugshotInput()
                    TextField("Yield, e.g. one bottle", text: $draft.content.yieldDescription)
                        .mugshotInput()
                    TextField("Tags, separated by commas", text: $tagsText)
                        .mugshotInput()
                        .onChange(of: tagsText) { _, value in
                            draft.content.tags = value.split(separator: ",", omittingEmptySubsequences: true)
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                        }
                    TextField("Preparation notes", text: $draft.content.notes, axis: .vertical)
                        .mugshotInput()
                }
            }
            if showCustomFields {
                Section("Custom fields") {
                    ForEach($draft.content.fields) { $field in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Field name", text: $field.label)
                                .mugshotInput()
                            Picker("Type", selection: $field.kind) {
                                ForEach(HomeCustomFieldKind.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                            if field.kind == .choice {
                                TextField("Choices, separated by commas", text: Binding(
                                    get: { choicesText[field.id] ?? field.choices.joined(separator: ", ") },
                                    set: { value in
                                        choicesText[field.id] = value
                                        field.choices = value.split(separator: ",", omittingEmptySubsequences: true)
                                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                                        if !field.value.isEmpty, !field.choices.contains(field.value) { field.value = "" }
                                    }
                                ))
                                .mugshotInput()
                                Picker("Value", selection: $field.value) {
                                    Text("Not set").tag("")
                                    ForEach(field.choices, id: \.self) { Text($0).tag($0) }
                                }
                            } else {
                                TextField("Value", text: $field.value)
                                    .mugshotInput()
                                    .keyboardType(field.kind == .number || field.kind == .duration ? .decimalPad : .default)
                                if field.kind == .number { TextField("Unit", text: $field.unit) }
                                if field.kind == .duration { Text("Duration in seconds").font(.caption).foregroundStyle(Color.roastBrown) }
                            }
                            Toggle("Show when making", isOn: $field.isVisible)
                        }
                    }
                    .onDelete { draft.content.fields.remove(atOffsets: $0) }
                    .onMove { draft.content.fields.move(fromOffsets: $0, toOffset: $1) }
                    Button("Add custom field", systemImage: "plus") { draft.content.fields.append(HomeCustomField()) }
                }
            }
            if optionalSectionsRemain {
                Section("Add to this recipe") {
                    if (draft.content.template == .coffee || draft.content.template == .preparation),
                       draft.content.method.family == .coffee,
                       !showCoffeeLibrary {
                        Button("Beans and equipment", systemImage: "shippingbox") { showCoffeeLibrary = true }
                    }
                    if !showIngredients { Button("Ingredients", systemImage: "list.bullet") { showIngredients = true } }
                    if !showSteps { Button("Instructions", systemImage: "list.number") { showSteps = true } }
                    if !showOrganization { Button("Yield, tags, and notes", systemImage: "tag") { showOrganization = true } }
                    if !showCustomFields { Button("Custom field", systemImage: "slider.horizontal.3") { showCustomFields = true } }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let error { MugshotFormError(message: error, identifier: "home.recipe.error") }
        }
        .homeRecipePage()
        .navigationTitle(draft.recipeID == nil ? "New recipe" : "Edit recipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            MugshotToolbarAction(placement: .cancellationAction) { Button("Close") { dismiss() } }
            ToolbarItem(placement: .primaryAction) { EditButton() }
            MugshotToolbarAction(placement: .confirmationAction) {
                Button("Save", action: save)
                    .fontWeight(.semibold)
                    .disabled(didSave || draft.content.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel("Save recipe")
                    .accessibilityIdentifier("home.recipe.save")
            }
        }
        // Form scrolls only the caret clear of the keyboard. Reserve
        // enough room for the label and bottom of a numeric row as well.
        .safeAreaPadding(.bottom, DesignSystem.Space.xl)
        .mugshotKeyboardControls()
        .tint(.mugshotSageText)
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: draft) { previous, value in
            if let error, error == previous.content.validationMessage, error != value.content.validationMessage {
                self.error = nil
            }
            autosaveTask?.cancel()
            autosaveTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, store.scope == originalScope else { return }
                do { try store.saveDraft(value) } catch { self.error = error.localizedDescription }
            }
        }
        .onDisappear {
            autosaveTask?.cancel()
            guard !didSave, store.scope == originalScope else { return }
            do {
                if draft.content.hasMeaningfulDraftContent { try store.saveDraft(draft) }
                else { try store.discardRecipeDraft(id: draft.id) }
            } catch { self.error = error.localizedDescription }
        }
        .sheet(item: $linkedPicker) { _ in
            HomeRecipeLinkPicker(store: store, excluding: draft.recipeID) { record, version in
                draft.content.ingredients.append(HomeRecipeIngredient(name: version.content.name,
                    amount: 1, unit: "serving", recipe: HomeRecipeReference(recipeID: record.id, versionID: version.id)))
            }
        }
    }
    private var optionalSectionsRemain: Bool {
        ((draft.content.template == .coffee || draft.content.template == .preparation)
            && draft.content.method.family == .coffee && !showCoffeeLibrary)
            || !showIngredients || !showSteps
            || !showOrganization || !showCustomFields
    }
    private func changeTemplate(to template: HomeRecipeTemplate) {
        guard draft.content.template != template else { return }
        draft.content.template = template
        if (template == .coffee || template == .preparation),
           draft.content.method == .other,
           !draft.content.isActionable {
            draft.content.method = .espresso
            draft.content.targets = HomeRecipeContent.defaultTargets(for: .espresso)
        }
        if template == .component || template == .drink {
            showIngredients = true
            showSteps = true
        }
    }
    private func save() {
        guard !didSave else { return }
        guard store.scope == originalScope else {
            error = "Your account changed. This recipe was not moved to another account."
            return
        }
        do {
            let id = try store.saveRecipe(draft)
            didSave = true
            autosaveTask?.cancel()
            onSaved(id)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct HomeRecipeLinkPickerPresentation: Identifiable {
    let id = UUID()
}

/// Both lists offer these exact four choices. The caller still owns
/// the matching rules and, in the library, per-account scene restoration.
struct HomeRecipeKindFilter: View {
    @Binding var selection: HomeRecipeTemplate?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                option("All", value: nil)
                option("Coffee", value: .coffee)
                option("Components", value: .component)
                option("Drinks", value: .drink)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Recipe kind")
    }

    private func option(_ title: String, value: HomeRecipeTemplate?) -> some View {
        let selected = selection == value
        return Button {
            selection = value
        } label: {
            Text(title)
                .font(.subheadline.weight(selected ? .semibold : .medium))
                .foregroundStyle(selected ? Color.mugshotSageText : Color.roastBrown)
                .frame(minWidth: 44, minHeight: 44)
                .overlay(alignment: .bottom) {
                    if selected { Rectangle().fill(Color.mugshotSageText).frame(height: 2) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct HomeRecipeLinkPicker: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let excluding: UUID?
    let onSelect: (HomeRecipeRecord, HomeRecipeVersion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var filter: HomeRecipeTemplate?
    @State private var preview: HomeLinkedRecipeSheet?

    private var recipes: [HomeRecipeRecord] {
        store.workspace.recipes.filter { record in
            guard !record.isArchived, record.id != excluding, let content = record.current?.content else { return false }
            return (filter == nil || matches(content, filter: filter))
                && (query.isEmpty || content.searchText.localizedCaseInsensitiveContains(query))
        }
    }

    private func matches(_ content: HomeRecipeContent, filter: HomeRecipeTemplate?) -> Bool {
        guard let filter else { return true }
        switch filter {
        case .coffee:
            return content.template == .coffee
                || (content.template == .preparation && content.method.family == .coffee)
        case .component:
            return content.template == .component
                || (content.template == .preparation && content.method.family == .component)
        case .drink:
            return content.template == .drink || content.method == .completeDrink
        case .preparation: return content.template == .preparation
        case .custom: return content.template == .custom
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HomeRecipeKindFilter(selection: $filter)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if recipes.isEmpty {
                    ContentUnavailableView("No matching recipes", systemImage: "book.closed",
                        description: Text("Save a recipe first, or add this as a plain ingredient."))
                } else {
                    Section("Choose an exact saved version") {
                        ForEach(recipes) { record in
                            if let version = record.current {
                                VStack(alignment: .leading, spacing: 8) {
                                    HomeRecipeRow(content: version.content)
                                    let actions = textSize >= .xxLarge
                                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                        : AnyLayout(HStackLayout(spacing: 12))
                                    actions {
                                        Button("Preview") {
                                            preview = HomeLinkedRecipeSheet(reference: HomeRecipeReference(recipeID: record.id, versionID: version.id))
                                        }
                                        .buttonStyle(SecondaryButtonStyle())
                                        if textSize < .xxLarge { Spacer(minLength: 0) }
                                        Button("Link version \(version.number)") {
                                            onSelect(record, version)
                                            dismiss()
                                        }
                                        .buttonStyle(PrimaryButtonStyle())
                                        .accessibilityIdentifier("home.recipe.link.\(version.id.uuidString)")
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search recipes")
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Link a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { MugshotToolbarAction(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .homeRecipePage()
            .sheet(item: $preview) { item in HomeLinkedRecipeDetail(store: store, reference: item.reference) }
        }
    }
}

struct HomeRecipeTemplateChooser: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let onSelect: (HomeRecipeTemplate) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSystem.Space.md) {
                VStack(alignment: .leading, spacing: DesignSystem.Space.xs) {
                    Text("What are you saving?")
                        .mugshotDisplay(size: 32)
                        .foregroundStyle(Color.espressoBrown)
                        .accessibilityAddTraits(.isHeader)
                    Text("Start with a name. Add the details you’ll want next time.")
                        .foregroundStyle(Color.roastBrown)
                }
                .padding(.bottom, DesignSystem.Space.xs)

                ForEach(HomeRecipeTemplate.allCases.filter { $0 != .coffee }) { template in
                    Divider()
                    Button { onSelect(template) } label: {
                        HStack(alignment: .top, spacing: DesignSystem.Space.md) {
                            if !textSize.isAccessibilitySize {
                                Image(systemName: template.symbol)
                                    .font(.title2.weight(.medium))
                                    .foregroundStyle(Color.mugshotSageText)
                                    .frame(width: 32)
                                    .accessibilityHidden(true)
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(template.title).font(.headline).foregroundStyle(Color.espressoBrown)
                                Text(description(for: template)).font(.subheadline).foregroundStyle(Color.roastBrown)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(Color.mugshotSageText)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.recipe.template.\(template.rawValue)")
                }
            }
            .padding(DesignSystem.Space.md)
            .frame(maxWidth: 620, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color.creamWhite)
        .navigationTitle("New recipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { MugshotToolbarAction(placement: .cancellationAction) { Button("Close") { dismiss() } } }
    }

    private func description(for template: HomeRecipeTemplate) -> String {
        switch template {
        case .preparation: "Coffee, matcha, hojicha, tea, components, and any other method."
        case .coffee: "Legacy coffee preparation. Existing recipes remain unchanged."
        case .component: "Syrups, foams, sauces, concentrates, flavored milks, and toppings."
        case .drink: "Lattes, mochas, iced drinks, and complete creations with linked recipes."
        case .custom: "Start with only a name, then add exactly the fields you need."
        }
    }
}

struct HomeRecipeCreationFlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.mugshotReduceMotionOverride) private var motionOverride
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let onSaved: (UUID) -> Void
    @State private var selectedTemplate: HomeRecipeTemplate?

    var body: some View {
        NavigationStack {
            if let selectedTemplate {
                HomeRecipeEditorView(
                    store: store,
                    draft: HomeRecipeEditorDraft(content: .starting(selectedTemplate)),
                    onSaved: onSaved
                )
            } else {
                HomeRecipeTemplateChooser { template in
                    withAnimation((motionOverride ?? reduceMotion) ? nil : DesignSystem.Motion.base) { selectedTemplate = template }
                }
            }
        }
    }
}

private struct HomeRecipeFieldConfigurationScreen: View {
    @Binding var content: HomeRecipeContent
    private var fields: Binding<[HomeRecipeMetricConfiguration]> {
        Binding(get: {
            let configured = content.configuredMetrics
            let known = Set(configured.map(\.metric))
            return configured + HomeRecipeMetric.allCases.filter { !known.contains($0) }.map {
                HomeRecipeMetricConfiguration(metric: $0, label: $0.label, isVisible: false)
            }
        }, set: { content.metricConfiguration = $0 })
    }
    var body: some View {
        List {
            Section {
                Text("Rename, hide, or reorder fields for this recipe. Hiding a field keeps its saved value and calculations.")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
            }
            ForEach(fields) { $field in
                VStack(alignment: .leading) {
                    TextField(field.metric.label, text: $field.label)
                        .mugshotInput()
                        .accessibilityLabel("Label for \(field.metric.label)")
                    Toggle("Show field", isOn: $field.isVisible)
                }
            }
            .onMove { source, destination in
                var values = content.configuredMetrics
                values.move(fromOffsets: source, toOffset: destination)
                content.metricConfiguration = values
            }
            Button("Use method defaults") { content.metricConfiguration = nil }
        }
        .mugshotKeyboardControls()
        .navigationTitle("Preparation fields")
        .toolbar { EditButton() }
        .homeRecipePage()
    }
}

struct HomeConfiguredTargetsEditor: View {
    @Binding var content: HomeRecipeContent
    var body: some View {
        Picker("Calculate", selection: Binding(
            get: { content.targets.calculation },
            set: { content.targets.setCalculation($0) }
        )) {
            ForEach(HomeRecipeCalculation.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if content.targets.calculation == .ratio {
            HomeNumberField(title: "Ratio · 1 to", value: $content.targets.ratio)
        } else {
            HomeRecipeValue("Calculated ratio", value: content.targets.resolvedRatio.map { "1:\(HomeRecipeContent.number($0))" } ?? "Not set")
        }
        ForEach(content.configuredMetrics.filter(\.isVisible)) { field in
            let label = field.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? field.metric.label : field.label
            if field.metric == .output, content.targets.calculation == .ratio {
                HomeRecipeValue(label, value: content.targets.resolvedOutput.map { "\(HomeRecipeContent.number($0)) g" } ?? "Not set")
            } else if let keyPath = field.metric.numericKeyPath {
                HomeNumberField(title: label, value: Binding(get: { content.targets[keyPath: keyPath] }, set: { content.targets[keyPath: keyPath] = $0 }))
            } else if field.metric == .grind {
                TextField(label, text: $content.targets.grind)
                    .mugshotInput()
            } else if field.metric == .dilution {
                TextField(label, text: $content.targets.dilution)
                    .mugshotInput()
            }
        }
    }
}

struct HomeNumberField: View {
    let title: String
    @Binding var value: Double?
    var format: FloatingPointFormatStyle<Double> = .number
    @Environment(\.dynamicTypeSize) private var textSize

    @FocusState private var isEditing: Bool

    var body: some View {
        let stacked = textSize >= .xxLarge
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            TextField("Optional", value: $value, format: format)
                .focused($isEditing)
                .mugshotInput()
                .keyboardType(.decimalPad)
                .multilineTextAlignment(stacked ? .leading : .trailing)
                .frame(minWidth: 88, maxWidth: stacked ? .infinity : 108, minHeight: 44)
                .accessibilityLabel(title)
                .accessibilityHint("Optional")
        }
        // Form announces the whole row as the field. Keep the label
        // tappable as well as the trailing numeric editor.
        .contentShape(Rectangle())
        .onTapGesture { isEditing = true }
    }
}

struct HomeTargetsEditor: View {
    @Binding var targets: HomeRecipeTargets
    let method: HomeBrewMethod
    @Binding var advanced: Bool
    var body: some View {
        if method == .pod {
            HomeNumberField(title: "Target beverage (g)", value: Binding(get: { targets.output }, set: {
                targets.output = $0
                targets.calculation = .output
            }))
            HomeNumberField(title: "Target time (seconds)", value: $targets.seconds)
        } else {
        HomeNumberField(title: "Coffee dose (g)", value: $targets.dose)
        Picker("Calculate", selection: Binding(
            get: { targets.calculation },
            set: { targets.setCalculation($0) }
        )) {
            ForEach(HomeRecipeCalculation.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if targets.calculation == .ratio {
            HomeNumberField(title: "Ratio · 1 to", value: $targets.ratio)
            HomeRecipeValue(method == .espresso ? "Target yield" : "Total water", value: targets.resolvedOutput.map { "\(HomeRecipeContent.number($0)) g" } ?? "Not set")
        } else {
            HomeNumberField(
                title: method == .espresso
                    ? "Target yield (\(method.outputUnit))"
                    : "\(method.outputLabel) (\(method.outputUnit))",
                value: $targets.output
            )
            HomeRecipeValue("Ratio", value: targets.resolvedRatio.map { "1:\(HomeRecipeContent.number($0))" } ?? "Not set")
        }
        if method == .coldBrew {
            HomeNumberField(title: "Steep duration (hours)", value: Binding(get: { targets.steepSeconds.map { $0 / 3600 } }, set: { targets.steepSeconds = $0.map { $0 * 3600 } }))
            TextField("Serving dilution (optional)", text: $targets.dilution)
                .mugshotInput()
        } else if method == .frenchPress || method == .immersion {
            HomeNumberField(title: "Steep time (minutes)", value: Binding(
                get: { targets.steepSeconds.map { $0 / 60 } },
                set: { targets.steepSeconds = $0.map { $0 * 60 } }
            ))
        } else {
            HomeNumberField(title: "Target time (seconds)", value: $targets.seconds)
        }
        }
        DisclosureGroup("More details", isExpanded: $advanced) {
            if method == .pod { HomeNumberField(title: "Coffee dose (g)", value: $targets.dose) }
            TextField("Grinder setting", text: $targets.grind)
                .mugshotInput()
            HomeNumberField(title: "Temperature (°C)", value: $targets.temperature)
            if method == .espresso {
                HomeNumberField(title: "Preinfusion (seconds)", value: $targets.preinfusion)
                HomeNumberField(title: "Pressure (bar)", value: $targets.pressure)
            } else if method != .coldBrew && method != .frenchPress && method != .immersion {
                HomeNumberField(title: "Steep (seconds)", value: $targets.steepSeconds)
            }
        }
    }
}

struct HomeRecipeRow: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let content: HomeRecipeContent
    var body: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            if content.template == .coffee || content.template == .preparation {
                HomeMethodIconView(method: content.method, size: 24)
                    .frame(width: 32)
                    .accessibilityLabel(content.methodDisplayName)
            } else {
                Image(systemName: content.template.symbol)
                    .font(.title3).foregroundStyle(Color.mugshotSageText).frame(width: 32)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(content.name).font(.headline).foregroundStyle(Color.espressoBrown)
                Text(content.displaySummary.isEmpty ? "Saved reference" : content.displaySummary)
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .contentShape(Rectangle())
    }
}
