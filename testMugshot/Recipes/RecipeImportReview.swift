import SwiftUI
import PhotosUI

struct RecipeActionStyle: ButtonStyle {
    var primary = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(primary ? Color.foamWhite : Color.espressoBrown)
            .background(primary ? Color.mugshotSageText : Color.foamWhite, in: Capsule())
            .overlay(Capsule().stroke(primary ? Color.clear : Color.mugshotLine))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

struct RecipePortionEditor: View {
    @Binding var part: RecipePart
    @Environment(\.dismiss) private var dismiss
    @State private var newIngredient = ""
    @State private var newStep = ""

    var body: some View {
        Form {
            Section("Recipe name") { TextField("Name", text: $part.name).accessibilityIdentifier("recipe.part.name") }
            Section("Ingredients & amounts") {
                ForEach($part.items) { $row in
                    VStack(alignment: .leading) {
                        TextField("Ingredient", text: $row.name, axis: .vertical)
                        HStack {
                            TextField("Amount", value: $row.amount, format: .number)
                                .keyboardType(.decimalPad)
                                .accessibilityLabel("Amount of \(row.name)")
                            Divider()
                            TextField("Unit", text: $row.unit)
                                .textInputAutocapitalization(.never)
                                .accessibilityLabel("Unit for \(row.name)")
                        }
                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                    }
                }.onDelete { part.items.remove(atOffsets: $0) }
                HStack {
                    TextField("Add an ingredient", text: $newIngredient).onSubmit(addItem)
                    Button("Add", action: addItem).disabled(newIngredient.recipeTrim.isEmpty)
                }
            }
            Section("Steps") {
                ForEach(part.steps.indices, id: \.self) { i in
                    TextField("Step \(i + 1)", text: Binding(get: {
                        part.steps.indices.contains(i) ? part.steps[i] : ""
                    }, set: { if part.steps.indices.contains(i) { part.steps[i] = $0 } }), axis: .vertical)
                }.onDelete { part.steps.remove(atOffsets: $0) }
                HStack {
                    TextField("Add a step", text: $newStep, axis: .vertical)
                    Button("Add", action: addStep).disabled(newStep.recipeTrim.isEmpty)
                }
            }
            Section("Makes") { TextField("Serving or batch size", text: $part.yield) }
        }
        .scrollContentBackground(.hidden).background(Color.creamWhite)
        .navigationTitle("Ingredients & steps").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { addItem(); addStep(); dismiss() }
            }
        }
    }
    private func addItem() {
        guard !newIngredient.recipeTrim.isEmpty else { return }
        part.items.append(.parse(newIngredient))
        newIngredient = ""
    }
    private func addStep() {
        guard !newStep.recipeTrim.isEmpty else { return }
        part.steps.append(newStep.recipeTrim)
        newStep = ""
    }
}

struct RecipeComponentLinks: View {
    @Binding var items: [RecipePortion]
    let choices: [RecipeComponentChoice]

    var body: some View {
        if !choices.isEmpty {
            ForEach($items) { $item in
                ForEach(choices.filter { $0.matches(item) }) { match in
                    let linked = item.componentID == match.id
                    Button { match.toggle(&item) } label: {
                        HStack(spacing: 10) {
                            Image(systemName: linked ? "checkmark.circle.fill" : "link")
                            VStack(alignment: .leading) {
                                Text(linked ? "Linked to \(match.name)" : "Use my \(match.name)")
                                    .font(.subheadline.weight(.semibold))
                                if !match.credit.isEmpty { Text(match.credit).font(.caption) }
                            }
                            Spacer()
                            if linked { Text("Unlink").font(.footnote) }
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                        .foregroundStyle(Color.mugshotSageText)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

/// Used by the iOS extension and by the in-app editor. Reading never saves, logs or posts.
struct RecipeImportReview: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var draft: RecipeImport
    @State private var input = ""
    @State private var choices: [RecipeImport] = []
    @State private var screenshot: PhotosPickerItem?
    @State private var coverPhoto: PhotosPickerItem?
    @State private var reading = false
    @State private var work: Task<Void, Never>?
    @State private var message: String?
    @State private var receipt: String?
    @State private var showingText = false
    @State private var addingDetails = false
    @State private var showHelp = false
    @State private var didRead = false
    @State private var confirmingRemoval = false
    let inExtension: Bool
    let saveTitle: String
    let onSave: (RecipeImport, Bool) throws -> Void
    let onClose: () -> Void
    let onDiscard: (() throws -> Void)?
    let switchToCafe: (() -> Void)?
    let components: [RecipeComponentChoice]

    init(_ draft: RecipeImport, inExtension: Bool = false, saveTitle: String = "Save to Recipes",
         components: [RecipeComponentChoice] = [],
         onSave: @escaping (RecipeImport, Bool) throws -> Void, onClose: @escaping () -> Void,
         switchToCafe: (() -> Void)? = nil, onDiscard: (() throws -> Void)? = nil) {
        var editable = draft
        editable.pendingText = nil
        _draft = State(initialValue: editable)
        _input = State(initialValue: draft.pendingText ?? "")
        _addingDetails = State(initialValue: draft.pendingText != nil && draft.hasEvidence)
        _showHelp = State(initialValue: !draft.hasEvidence && (!draft.drink.name.recipeTrim.isEmpty || draft.cover != nil))
        self.onDiscard = onDiscard
        self.inExtension = inExtension
        self.saveTitle = saveTitle
        self.components = components
        self.onSave = onSave
        self.onClose = onClose
        self.switchToCafe = switchToCafe
    }

    var body: some View {
        NavigationStack {
            Group {
                if let receipt {
                    VStack(spacing: 16) {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(Color.mugshotSageText)
                        Text(receipt).font(.title3.bold()).multilineTextAlignment(.center)
                        Button("Done", action: onClose).buttonStyle(RecipeActionStyle())
                    }
                    .padding(24).accessibilityIdentifier("recipe.receipt")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if !choices.isEmpty { chooseRecipe }
                            else if draft.hasEvidence || showHelp { preview }
                            else { capture }
                            if let message { Text(message).foregroundStyle(Color.roastBrown).font(.callout) }
                            if let switchToCafe {
                                Button("Save a cafe instead", action: switchToCafe).frame(minHeight: 44)
                            }
                            if textSize.isAccessibilitySize { actions }
                        }.padding(.horizontal, 20).padding(.vertical, 12)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if !textSize.isAccessibilitySize { actions }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.creamWhite.ignoresSafeArea())
            .navigationTitle(draft.hasEvidence ? "Review recipe" : "Save a recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if receipt == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { work?.cancel(); onClose() }
                    }
                    if let onDiscard {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button { confirmingRemoval = true } label: {
                                Label("Remove from review", systemImage: "trash")
                            }
                            .accessibilityIdentifier("recipe.remove")
                            .confirmationDialog("Remove this unfinished recipe?", isPresented: $confirmingRemoval,
                                                titleVisibility: .visible) {
                                Button("Remove from review", role: .destructive) {
                                    work?.cancel()
                                    reading = false
                                    do {
                                        try onDiscard()
                                        onClose()
                                    } catch { message = error.localizedDescription }
                                }
                                Button("Cancel", role: .cancel) {}
                            }
                        }
                    }
                }
            }
        }
        .tint(.mugshotSageText).foregroundStyle(Color.espressoBrown)
        .preferredColorScheme(.light)
        .onChange(of: screenshot) { _, photo in
            if let photo { readPhoto(photo, isCover: false) }
        }
        .onChange(of: coverPhoto) { _, photo in
            if let photo { readPhoto(photo, isCover: true) }
        }
        .onAppear {
            guard !didRead else { return }
            didRead = true
            if !draft.hasEvidence, !showHelp, input.isEmpty,
               RecipeSourceLoader.readablePage(draft.source) != nil { readPage() }
        }
        .onDisappear { work?.cancel() }
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 14) {
            if reading { ProgressView("Finding the recipe…") }
            Text(draft.source.isEmpty ? "What did you find?" : "Keep this recipe?")
                .font(.system(.title, design: .serif, weight: .bold))
            if let url = URL(string: draft.source), let domain = url.host {
                Link(domain, destination: url)
                Text("Keep the link for later, or add the recipe here.").font(.callout)
            }
            TextField(draft.source.isEmpty ? "Paste a link, caption or recipe" : "Paste the caption", text: $input, axis: .vertical)
                .lineLimit(3...9).padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("recipe.source.text")
            Button("Preview recipe", action: readText).buttonStyle(RecipeActionStyle())
                .disabled(input.recipeTrim.isEmpty || reading)
                .opacity(input.recipeTrim.isEmpty || reading ? 0.5 : 1)
                .accessibilityIdentifier("recipe.source.preview")
            PhotosPicker(selection: $screenshot, matching: .images) {
                Label("Add screenshot", systemImage: "text.viewfinder")
            }.buttonStyle(RecipeActionStyle(primary: false)).disabled(reading)
            Button("Write it down") {
                work?.cancel(); reading = false; showHelp = true
                if !input.recipeTrim.isEmpty {
                    draft = draft.adding(input)
                    input = ""
                }
            }.frame(minHeight: 44)
        }
    }

    private var chooseRecipe: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which recipe?").font(.title2.bold())
            ForEach(choices) { option in
                Button(option.drink.name) {
                    let id = draft.id
                    draft = option
                    draft.id = id
                    choices = []
                }.buttonStyle(RecipeActionStyle(primary: false))
            }
        }
    }

    private func illustration(_ name: String) -> Image {
        // The extension bundles the approved PNGs directly. The app uses its
        // asset catalog. Avoid resolving a loose extension file in the host.
        if let path = Bundle.main.path(forResource: name, ofType: "png"),
           let image = UIImage(contentsOfFile: path) {
            return Image(uiImage: image)
        }
        return Image(name, bundle: .main)
    }

    private func summary(_ part: RecipePart) -> String {
        let items = part.items.count, steps = part.steps.count
        return "\(items) \(items == 1 ? "ingredient" : "ingredients") · \(steps) \(steps == 1 ? "step" : "steps")"
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 14) {
            let header = textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 14))
            header {
                PhotosPicker(selection: $coverPhoto, matching: .images) {
                    Group {
                        if let data = draft.cover, let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill()
                        } else {
                            illustration("MugsyPoseCamera").resizable().scaledToFit().accessibilityHidden(true)
                        }
                    }
                    .frame(width: 86, height: 98).background(Color.sandBeige)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }.accessibilityLabel("Choose a private recipe cover")
                VStack(alignment: .leading, spacing: 5) {
                    if let url = URL(string: draft.source), let domain = url.host {
                        Link(domain.replacingOccurrences(of: "www.", with: ""), destination: url).font(.caption.bold())
                    }
                    TextField("Recipe name", text: $draft.drink.name, axis: .vertical)
                        .font(.system(.title2, design: .serif, weight: .bold))
                        .accessibilityIdentifier("recipe.review.name")
                    TextField("Creator (optional)", text: $draft.creator)
                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                }
            }
            if !draft.warnings.isEmpty {
                ForEach(Array(draft.warnings.enumerated()), id: \.offset) { _, line in
                    Label(line, systemImage: "exclamationmark.circle").font(.callout)
                }
            }
            NavigationLink {
                RecipePortionEditor(part: $draft.drink)
            } label: {
                HStack {
                    Image(systemName: "pencil")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ingredients & steps").font(.headline)
                        Text(summary(draft.drink)).font(.subheadline)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }.padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).accessibilityIdentifier("recipe.review.edit")
            RecipeComponentLinks(items: $draft.drink.items, choices: components)
            if !draft.components.isEmpty {
                Text("Also save as components").font(.headline).padding(.top, 6)
                ForEach($draft.components) { $part in
                    HStack(spacing: 12) {
                        NavigationLink {
                            RecipePortionEditor(part: $part)
                        } label: {
                            HStack {
                                if !textSize.isAccessibilitySize {
                                    illustration(part.name.ingredientKey.contains("foam") ? "MugsyPoseTasting" : "MugsyPoseGuide")
                                        .resizable().scaledToFit().frame(width: 52, height: 54)
                                        .background(Color.sandBeige, in: RoundedRectangle(cornerRadius: 10))
                                        .accessibilityHidden(true)
                                }
                                VStack(alignment: .leading) {
                                    Text(part.name).font(.headline)
                                    Text(summary(part)).font(.caption)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.caption)
                            }
                        }.buttonStyle(.plain)
                        Button { part.included.toggle() } label: {
                            Image(systemName: part.included ? "checkmark.circle.fill" : "circle")
                                .font(.title2).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Also save \(part.name)")
                        .accessibilityValue(part.included ? "Selected" : "Off")
                    }.padding(.leading, 10).padding(.vertical, 8).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 16))
                }
                Text("Use these in other drinks later.").font(.footnote)
            } else {
                Picker("Save as", selection: $draft.asComponent) {
                    Text("Drink").tag(false)
                    Text("Component").tag(true)
                }.pickerStyle(.segmented)
            }
            if draft.hasEvidence {
                DisclosureGroup("Add more from this recipe", isExpanded: $addingDetails) {
                    VStack(spacing: 10) {
                        TextField("Paste more ingredients or steps", text: $input, axis: .vertical)
                            .lineLimit(2...8).padding()
                            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityIdentifier("recipe.source.more")
                        Button("Add details", action: readText).buttonStyle(RecipeActionStyle())
                            .disabled(input.recipeTrim.isEmpty || reading)
                            .opacity(input.recipeTrim.isEmpty || reading ? 0.5 : 1)
                        PhotosPicker(selection: $screenshot, matching: .images) {
                            Label("Add screenshot", systemImage: "text.viewfinder")
                        }.buttonStyle(RecipeActionStyle(primary: false)).disabled(reading)
                    }.padding(.top, 8)
                }
            }
            if !draft.sourceText.isEmpty {
                DisclosureGroup("Original text", isExpanded: $showingText) {
                    Text(draft.sourceText).font(.callout).textSelection(.enabled)
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 6) {
            if draft.hasEvidence || showHelp {
                Label("Private · Saved → Recipes", systemImage: "lock").font(.caption)
                if !input.recipeTrim.isEmpty {
                    Button("Preview changes", action: readText)
                        .buttonStyle(RecipeActionStyle()).disabled(reading)
                } else {
                    Button(saveTitle) { save(confirmed: true) }
                        .buttonStyle(RecipeActionStyle()).disabled(!draft.canSave || reading)
                        .opacity(draft.canSave && !reading ? 1 : 0.45).accessibilityIdentifier("recipe.confirm")
                }
            }
            if !draft.source.isEmpty || draft.hasEvidence || !input.recipeTrim.isEmpty ||
                !draft.drink.name.recipeTrim.isEmpty || draft.cover != nil {
                Button("Keep for later") { save(confirmed: false) }.font(.headline).frame(minHeight: 44)
                    .accessibilityIdentifier("recipe.keep")
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 8).background(Color.creamWhite)
    }

    private func readText() {
        message = nil
        draft = draft.adding(input)
        if draft.hasEvidence { input = ""; addingDetails = false }
        if !draft.hasEvidence {
            if RecipeSourceLoader.readablePage(draft.source) != nil { readPage() }
            else if draft.source.isEmpty { showHelp = true; input = "" }
        }
    }

    private func readPage() {
        let source = draft.source
        run {
            let results = try await RecipeSourceLoader.recipes(at: source)
            try Task.checkCancellation()
            if results.count == 1, var first = results.first {
                first.id = draft.id
                draft = first
            } else { choices = results }
        }
    }

    private func readPhoto(_ item: PhotosPickerItem, isCover: Bool) {
        run {
            guard let bytes = try await item.loadTransferable(type: Data.self) else { throw RecipeImportError.unreadable }
            if isCover {
                let image = try await RecipeSourceLoader.cover(bytes)
                try Task.checkCancellation()
                draft.cover = image
            } else {
                let text = try await RecipeSourceLoader.text(in: bytes)
                try Task.checkCancellation()
                draft = draft.adding(text)
                input = draft.hasEvidence ? "" : text
                addingDetails = false
                draft.warn("Check the amounts and line breaks from the screenshot.")
                if !draft.hasEvidence { message = "Check the text or write down the missing steps." }
            }
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        work?.cancel()
        message = nil
        reading = true
        work = Task { @MainActor in
            do { try await operation() }
            catch {
                guard !Task.isCancelled else { return }
                message = (error as? RecipeImportError ?? .unreadable).localizedDescription
            }
            if !Task.isCancelled { reading = false }
        }
    }

    private func save(confirmed: Bool) {
        work?.cancel()
        do {
            let ids = Set(draft.drink.items.compactMap(\.componentID))
            draft.components.removeAll { !ids.contains($0.id) }
            try onSave(confirmed ? draft : draft.forReview(input: input), confirmed)
            guard inExtension else { onClose(); return }
            let count = draft.selected.count
            let parts = count == 1 ? "1 component" : "\(count) components"
            let label = draft.asComponent ? "1 component" : (count == 0 ? "1 drink" : "1 drink and \(parts)")
            receipt = confirmed ? "Ready for Mugshot · \(label)" : "Saved for review"
        } catch {
            reading = false
            message = error.localizedDescription
        }
    }
}
