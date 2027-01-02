import SwiftUI
import PhotosUI

extension HomeBatch {
    var batchSummary: String {
        let date = (savedAt ?? createdAt).formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return [date, yield.recipeTrim].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A dated batch is owner-only. A selection belongs to today's drink and
/// never modifies the syrup's recipe, serving amount or available quantity.
struct RecipeBatchPicker: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let reference: HomeRecipeReference
    @Binding var selected: [UUID: UUID]?

    private var choices: [HomeBatch] {
        store.workspace.batches(for: reference.recipeID).filter { $0.recipe == reference }
    }

    var body: some View {
        if !choices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Which batch?").font(.headline)
                Text("Optional · just for this drink").font(.footnote).foregroundStyle(Color.roastBrown)
                ForEach(choices) { item in
                    let chosen = selected?[reference.recipeID] == item.id
                    Button {
                        var value = selected ?? [:]
                        value[reference.recipeID] = chosen ? nil : item.id
                        selected = value.isEmpty ? nil : value
                    } label: {
                        HStack {
                            RecipeBatchRow(store: store, batch: item)
                            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Color.mugshotSageText).font(.title3)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? [.isSelected] : [])
                    .accessibilityIdentifier("recipe.batch.pick.\(item.id)")
                }
                if selected?[reference.recipeID] != nil {
                    Button("Remove selection") {
                        var value = selected ?? [:]
                        value.removeValue(forKey: reference.recipeID)
                        selected = value.isEmpty ? nil : value
                    }.frame(minHeight: 44)
                }
            }.padding(14).cardStyle()
        }
    }
}

struct RecipeBatchRow: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let batch: HomeBatch

    var body: some View {
        HStack(spacing: 12) {
            RecipeArtwork(store: store, id: batch.recipe.recipeID, name: batch.content.name,
                          personalPhoto: batch.photoName, ratio: 0.94, radius: 12).frame(width: 52)
            VStack(alignment: .leading, spacing: 5) {
                let list = store.workspace.batches(for: batch.recipe.recipeID)
                if let index = list.firstIndex(where: { $0.id == batch.id }) {
                    Text("Batch \(list.count - index)").font(.headline)
                } else { Text(batch.content.name).font(.headline) }
                Text(batch.batchSummary).font(.subheadline).foregroundStyle(Color.roastBrown)
                if !batch.note.isEmpty { Text(batch.note).font(.callout).lineLimit(2) }
            }
            Spacer(minLength: 4)
        }
        .foregroundStyle(Color.espressoBrown).frame(minHeight: 64)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct BatchDrinkChoice: Hashable {
    let drink: HomeRecipeReference
    let component: UUID
    let batchID: UUID
}

struct RecipeBatchHistory: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let recipeID: UUID
    let onUse: (BatchDrinkChoice) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(store.workspace.record(recipeID)?.displayName ?? "My batches").mugshotDisplay(size: 30)
                    ForEach(store.workspace.batches(for: recipeID)) { batch in
                        NavigationLink {
                            RecipeBatchReceipt(store: store, batch: batch, onUse: { value in
                                onUse(value)
                                dismiss()
                            })
                        } label: {
                            HStack {
                                RecipeBatchRow(store: store, batch: batch)
                                Image(systemName: "chevron.right")
                            }
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }.padding(20)
            }.homeRecipePage().navigationTitle("My batches").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.tint(.mugshotSageText)
    }
}

struct RecipeBatchReceipt: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let batch: HomeBatch
    var justSaved = false
    var onUse: ((BatchDrinkChoice) -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if justSaved {
                    HStack {
                        Image("MugsyPoseCelebrate").resizable().scaledToFit().frame(width: 66, height: 66).accessibilityHidden(true)
                        Text("Batch saved").font(.headline).accessibilityIdentifier("recipe.batch.saved")
                    }.frame(maxWidth: .infinity, alignment: .leading).background(Color.mugshotMint.opacity(0.26),
                        in: RoundedRectangle(cornerRadius: 18))
                }
                Text(batch.content.name).mugshotDisplay(size: 32)
                Text(receiptLine).font(.subheadline.bold()).foregroundStyle(Color.mugshotSageText)
                if let photo = batch.photoName {
                    RecipeArtwork(store: store, id: nil, name: batch.content.name, personalPhoto: photo, ratio: 1.55)
                }
                if !batch.note.isEmpty {
                    Text(batch.note).mugshotDisplay(size: 20).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16).cardStyle()
                }
                Label("Only in your recipe history. No sip was logged.", systemImage: "lock")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
                if let onUse { drinks(onUse) }
                DisclosureGroup("Ingredients & directions") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(batch.content.ingredients) { row in HomeRecipeValue(row.name, value: row.recipeAmount) }
                        RecipeDirections(cup: batch.content)
                        RecipePreparationSummary(cup: batch.content)
                    }.padding(.top, 10)
                }
            }.padding(20)
        }
        .homeRecipePage()
        .navigationTitle(justSaved ? "Saved privately" : "Batch details")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button("Done") { dismiss() }.buttonStyle(RecipePrimaryStyle())
                .padding(16).background(Color.creamWhite).accessibilityIdentifier("recipe.batch.done")
        }
    }

    private var receiptLine: String {
        let history = store.workspace.batches(for: batch.recipe.recipeID)
        guard let index = history.firstIndex(where: { $0.id == batch.id }), let date = batch.savedAt else {
            return batch.batchSummary
        }
        let day = Calendar.current.isDateInToday(date) ? "Today" : date.formatted(date: .abbreviated, time: .omitted)
        return ["Batch \(history.count - index)", day, batch.yield.recipeTrim]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder private func drinks(_ use: @escaping (BatchDrinkChoice) -> Void) -> some View {
        let parents = store.workspace.drinksUsing(batch.recipe).filter { parent in
            !parent.isComponent && RecipeGuideLogic.canSelect(batch.recipe, in: parent.current?.content.ingredients ?? [])
        }
        if !parents.isEmpty {
            Text("Use in a drink").mugshotDisplay(size: 24)
            ForEach(parents) { drink in
                if let ref = drink.reference, let row = drink.current?.content.ingredients.first(where: { $0.recipe == batch.recipe }) {
                    Button {
                        use(BatchDrinkChoice(drink: ref, component: batch.recipe.recipeID, batchID: batch.id))
                    } label: {
                        HStack {
                            RecipeArtwork(store: store, id: ref.recipeID, name: drink.displayName, ratio: 1, radius: 12)
                                .frame(width: 54)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(drink.displayName).font(.headline)
                                if !row.recipeAmount.isEmpty {
                                    Text("\(row.recipeAmount) per drink").font(.subheadline).foregroundStyle(Color.roastBrown)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("recipe.batch.use.\(drink.id)")
                }
            }
        }
    }
}

/// Batches never enter the sip composer. The same owner and UUID are used for
/// editing, pausing and finishing so an interrupted write is safe to retry.
struct RecipeBatchFlow: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let onUse: (BatchDrinkChoice) -> Void
    @State private var batch: HomeBatch
    @State private var saved: HomeBatch?
    @State private var timerDuration: Double?
    @State private var enteredFromGuide = false
    @State private var picture: PhotosPickerItem?
    @State private var working = false
    private enum SaveIntent { case draft, pause, finish }
    private struct SaveFailure {
        let intent: SaveIntent
        let message: String
    }
    @State private var failure: SaveFailure?
    @State private var photoError: String?
    @State private var closing = false
    @State private var deferred: Task<Void, Never>?
    @Environment(\.scenePhase) private var scene
    @Environment(\.dismiss) private var dismiss

    init(store: HomeRecipeWorkspaceStore, owner: LocalAccountScope, draft: HomeBatch,
         onUse: @escaping (BatchDrinkChoice) -> Void) {
        self.store = store
        self.owner = owner
        self.onUse = onUse
        _batch = State(initialValue: draft)
    }

    private var logging: Bool { batch.logging == true || batch.content.visibleSteps.isEmpty }

    var body: some View {
        NavigationStack {
            Group {
                if owner == store.scope, let saved {
                    RecipeBatchReceipt(store: store, batch: saved, justSaved: true) { choice in
                        onUse(choice)
                        dismiss()
                    }
                } else if owner == store.scope {
                    editing
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(.mugshotSageText)
        .interactiveDismissDisabled(saved == nil)
        .onChange(of: store.scope) { _, scope in if owner != scope { dismiss() } }
        .onChange(of: batch, initial: true) { before, next in
            deferred?.cancel()
            guard saved == nil else { return }
            if before.yield == next.yield && before.note == next.note {
                persist()
            } else {
                deferred = Task {
                    do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
                    persist()
                }
            }
        }
        .onChange(of: scene) { _, state in if state != .active { persist() } }
        .onDisappear { deferred?.cancel() }
        .task(id: picture) { if let picture { await addPhoto(picture) } }
        .alert("Couldn’t save this batch", isPresented: Binding(get: { failure != nil },
            set: { if !$0 { failure = nil } }), presenting: failure) { problem in
            Button("Try again") {
                Task { @MainActor in
                    await Task.yield()
                    persist(problem.intent)
                }
            }
            Button("Close without saving latest changes", role: .destructive) {
                closing = true
                deferred?.cancel()
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        } message: { problem in Text(problem.message) }
        .alert("Couldn’t add this photo", isPresented: Binding(get: { photoError != nil },
            set: { if !$0 { photoError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(photoError ?? "") }
    }

    private var editing: some View {
        Group {
            if logging { entry }
            else {
                RecipeGuide(store: store, recipeID: batch.recipe.recipeID, cup: $batch.content, step: $batch.stepIndex,
                            started: $batch.timerStartedAt, duration: $timerDuration, batches: .constant(nil),
                            batch: true) {
                    enteredFromGuide = true
                    batch.logging = true
                    batch.timerStartedAt = nil
                    timerDuration = nil
                }
            }
        }
        .navigationTitle(logging ? "Log batch" : "")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button {
                    if logging && enteredFromGuide && !batch.content.visibleSteps.isEmpty { batch.logging = false }
                    else if !logging && batch.stepIndex > 0 { batch.stepIndex -= 1; batch.timerStartedAt = nil; timerDuration = nil }
                    else { pause() }
                } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Back").disabled(working)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: pause) { Image(systemName: "pause") }
                    .accessibilityLabel("Pause and save").disabled(working).accessibilityIdentifier("recipe.batch.pause")
            }
        }
    }

    private var entry: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(batch.content.name).mugshotDisplay(size: 32)
                Label("Private · Saved with the recipe", systemImage: "lock")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("Amount made").font(.headline); Text("Optional").font(.footnote) }
                    let hint = batch.content.yieldDescription.remoteTrimmedNonEmpty ?? "150 ml"
                    TextField("e.g. \(hint)", text: $batch.yield).mugshotInput()
                        .accessibilityLabel("Amount made").accessibilityIdentifier("recipe.batch.yield")
                        .onChange(of: batch.yield) { _, text in batch.yield = String(text.prefix(42)) }
                    HStack { Text("Batch note").font(.headline); Text("Optional").font(.footnote) }
                    TextField("Anything to remember for next time?", text: $batch.note, axis: .vertical)
                        .lineLimit(3...8).mugshotInput().accessibilityLabel("Batch note")
                        .accessibilityIdentifier("recipe.batch.note")
                        .onChange(of: batch.note) { _, text in batch.note = String(text.prefix(450)) }
                }.padding(16).cardStyle()
                if working { ProgressView("Preparing photo…") }
                else if let photo = batch.photoName {
                    RecipeArtwork(store: store, id: nil, name: batch.content.name, personalPhoto: photo, ratio: 1.7)
                    Button("Remove photo") { batch.photoName = nil }.frame(minHeight: 44)
                } else {
                    PhotosPicker(selection: $picture, matching: .images) {
                        Label("Add a batch photo", systemImage: "camera")
                    }.buttonStyle(RecipePrimaryStyle(filled: false))
                }
                DisclosureGroup("What went in") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(batch.content.ingredients) { item in HomeRecipeValue(item.name, value: item.recipeAmount) }
                        RecipePreparationSummary(cup: batch.content)
                    }.padding(.top, 10)
                }
            }.padding(20)
        }
        .homeRecipePage().scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            Button("Save batch") { persist(.finish) }
                .buttonStyle(RecipePrimaryStyle()).padding(16).background(Color.creamWhite)
                .disabled(working || picture != nil).accessibilityIdentifier("recipe.batch.save")
        }
    }

    private func pause() { persist(.pause) }

    private func persist(_ intent: SaveIntent = .draft) {
        guard !closing, owner == store.scope, saved == nil, !Task.isCancelled else { return }
        if intent != .draft { deferred?.cancel() }
        do {
            try store.saveBatch(batch, owner: owner, finish: intent == .finish)
            if intent == .pause {
                closing = true
                dismiss()
            } else if intent == .finish {
                saved = store.workspace.batches(for: batch.recipe.recipeID).first { $0.id == batch.id }
                guard saved != nil else { throw HomeRecipeWorkspaceError.unavailableReference }
                Task { await store.synchronize() }
            }
        } catch {
            if failure == nil || intent != .draft {
                failure = SaveFailure(intent: intent, message: error.localizedDescription)
            }
        }
    }

    private func addPhoto(_ source: PhotosPickerItem) async {
        guard store.scope == owner else { return }
        working = true
        defer {
            if picture == source { picture = nil }
            working = false
        }
        do {
            guard let data = try await source.loadTransferable(type: Data.self) else {
                throw HomeRecipeWorkspaceError.invalid("Choose another photo.")
            }
            try Task.checkCancellation()
            guard owner == store.scope, picture == source else { return }
            let name = try await store.savePhotoAsync(data, attemptID: batch.id)
            try Task.checkCancellation()
            guard owner == store.scope, picture == source else { return }
            batch.photoName = name
            persist()
        } catch is CancellationError { return }
        catch { photoError = error.localizedDescription }
    }
}
