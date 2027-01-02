import SwiftUI

extension HomeAttemptRecord {
    var cupDescription: String {
        let cup = preparation ?? targets
        let rows = (cup?.ingredients ?? []).filter { !["water", "ice", "paper filter"].contains($0.name.ingredientKey) }
        let amounts = rows.prefix(2).map { "\($0.recipeAmount) \($0.name)".recipeTrim }
        return amounts.isEmpty ? cup?.summary ?? "" : amounts.joined(separator: " · ")
    }

    var cupRating: String {
        resolvedRating.map { "★ " + $0.formatted(.number.precision(.fractionLength(1))) } ?? "Unrated"
    }

    var cupDate: String { createdAt.formatted(.dateTime.month(.abbreviated).day()) }
}

struct RecipePreparationSummary: View {
    let cup: HomeRecipeContent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if cup.method != .other { HomeRecipeValue("Method", value: cup.methodDisplayName) }
            if let name = cup.coffee?.displayName { HomeRecipeValue("Coffee", value: name) }
            ForEach(cup.equipment.indices, id: \.self) { i in
                let equipment = cup.equipment[i]
                HomeRecipeValue(equipment.role.title, value: equipment.displayName)
            }
            ForEach(cup.configuredMetrics.filter(\.isVisible)) { field in
                if let value = metric(field.metric) {
                    HomeRecipeValue(field.label, value: value)
                }
            }
            ForEach(cup.fields.filter { $0.isVisible && !$0.value.isEmpty }) { field in
                HomeRecipeValue(field.label, value: "\(field.value) \(field.unit)".recipeTrim)
            }
        }.font(.subheadline)
    }

    private func metric(_ value: HomeRecipeMetric) -> String? {
        switch value {
        case .grind: return cup.targets.grind.remoteTrimmedNonEmpty
        case .dilution: return cup.targets.dilution.remoteTrimmedNonEmpty
        case .output: return cup.targets.resolvedOutput.map(HomeRecipeContent.number)
        default:
            guard let path = value.numericKeyPath else { return nil }
            return cup.targets[keyPath: path].map(HomeRecipeContent.number)
        }
    }
}

struct RecipeCupHistory: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let recipeID: UUID
    var onUse: ((RecipeUse) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var owner: LocalAccountScope?
    @State private var error: String?

    private var cups: [HomeAttemptRecord] { store.workspace.cups(for: recipeID) }
    private var record: HomeRecipeRecord? { store.workspace.record(recipeID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Text(record?.displayName ?? "My cups").mugshotDisplay(size: 32)
                    if cups.count >= 2 {
                        NavigationLink {
                            RecipeCupComparison(store: store, recipeID: recipeID)
                        } label: { Label("Compare two cups", systemImage: "rectangle.split.2x1") }
                            .buttonStyle(RecipePrimaryStyle(filled: false))
                            .accessibilityIdentifier("recipe.compare")
                    }
                    if cups.isEmpty {
                        ContentUnavailableView("No cups yet", systemImage: "mug",
                            description: Text("Your first sip will appear here."))
                    }
                    ForEach(cups) { attempt in
                        memory(attempt)
                        Divider()
                    }
                }.padding(20)
            }
            .homeRecipePage().navigationTitle("My cups").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(.mugshotSageText)
        .onAppear { if owner == nil { owner = store.scope } }
        .onChange(of: store.scope) { _, _ in dismiss() }
        .alert("Couldn’t save your favorite", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }

    private func memory(_ attempt: HomeAttemptRecord) -> some View {
        let favorite = record?.favoriteAttemptID == attempt.id
        return VStack(alignment: .leading, spacing: 12) {
            NavigationLink {
                RecipePastCup(store: store, id: attempt.id)
            } label: {
                HStack(spacing: 12) {
                    RecipeArtwork(store: store, id: recipeID, name: attempt.name, personalPhoto: attempt.coverPhoto ?? attempt.photoNames.first,
                                  ratio: 1, radius: 14).frame(width: 62)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(attempt.cupDate) · \(attempt.cupRating)").font(.headline)
                        Text(attempt.cupDescription).font(.subheadline).foregroundStyle(Color.roastBrown)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !attempt.reaction.isEmpty { Text(attempt.reaction).mugshotDisplay(size: 20) }
            if !attempt.privateNote.isEmpty { Label(attempt.privateNote, systemImage: "lock").font(.callout) }
            if !attempt.nextTimeNote.isEmpty {
                Label(attempt.nextTimeNote, systemImage: "bookmark").font(.subheadline).foregroundStyle(Color.roastBrown)
            }
            ViewThatFits(in: .horizontal) {
                HStack { actions(attempt, favorite: favorite) }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading) { actions(attempt, favorite: favorite) }
            }
        }
    }

    @ViewBuilder private func actions(_ attempt: HomeAttemptRecord, favorite: Bool) -> some View {
        if let onUse {
            Button("Make this again", systemImage: "arrow.right") {
                guard owner == store.scope else { return }
                let next = store.workspace.repeatDrink(attempt)
                let cup = next.preparation ?? .namedCup(next.name)
                onUse(.init(content: cup, reference: next.recipe, action: cup.visibleSteps.isEmpty ? .capture : .make,
                            reminder: attempt.nextTimeNote))
                dismiss()
            }.font(.subheadline.bold()).frame(minHeight: 44).accessibilityIdentifier("recipe.repeat.\(attempt.id)")
        }
        Button(favorite ? "Favorite cup" : "Favorite", systemImage: favorite ? "heart.fill" : "heart") {
            guard owner == store.scope else { return }
            do {
                try store.mutate { state in
                    guard let index = state.recipes.firstIndex(where: { $0.id == recipeID }),
                          state.cups(for: recipeID).contains(where: { $0.id == attempt.id }) else {
                        throw HomeRecipeWorkspaceError.unavailableReference
                    }
                    state.recipes[index].favoriteAttemptID = favorite ? nil : attempt.id
                }
                Task { await store.synchronize() }
            } catch { self.error = error.localizedDescription }
        }.font(.subheadline.bold()).frame(minHeight: 44).accessibilityAddTraits(favorite ? [.isSelected] : [])
    }
}

private struct RecipePastCup: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let id: UUID

    var body: some View {
        ScrollView {
            if let attempt = store.workspace.attempts.first(where: { $0.id == id && $0.savedAt != nil }) {
                VStack(alignment: .leading, spacing: 14) {
                    if !attempt.photoNames.isEmpty {
                        ScrollView(.horizontal) {
                            HStack {
                                ForEach(attempt.photoNames, id: \.self) { name in
                                    RecipeArtwork(store: store, id: nil, name: attempt.name, personalPhoto: name, ratio: 1)
                                        .containerRelativeFrame(.horizontal)
                                }
                            }
                        }.scrollTargetBehavior(.paging)
                    }
                    Text(attempt.name).mugshotDisplay(size: 30)
                    Text("\(attempt.createdAt.formatted()) · \(attempt.cupRating)").font(.headline)
                    if let caption = attempt.caption?.remoteTrimmedNonEmpty { Text(caption) }
                    if !attempt.reaction.isEmpty { Text(attempt.reaction).mugshotDisplay(size: 20) }
                    if !attempt.privateNote.isEmpty { Label(attempt.privateNote, systemImage: "lock") }
                    if let again = attempt.makeAgain { HomeRecipeValue("Make again", value: again.title) }
                    if !attempt.nextTimeNote.isEmpty { Label(attempt.nextTimeNote, systemImage: "bookmark") }
                    let content = attempt.recipeCandidate
                    ForEach(content.ingredients) { ingredient in
                        HomeRecipeValue(ingredient.name, value: ingredient.recipeAmount)
                        if let ref = ingredient.recipe, let selected = attempt.componentBatches?[ref.recipeID],
                           let batch = store.workspace.batches(for: ref.recipeID).first(where: { $0.id == selected && $0.recipe == ref }) {
                            NavigationLink { RecipeBatchReceipt(store: store, batch: batch) } label: {
                                RecipeBatchRow(store: store, batch: batch)
                            }
                        }
                    }
                    RecipePreparationSummary(cup: content)
                    RecipeDirections(cup: content)
                }.padding(20)
            }
        }.homeRecipePage().navigationTitle("Your sip").navigationBarTitleDisplayMode(.inline)
    }
}

private struct RecipeCupComparison: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let recipeID: UUID
    @State private var first: UUID?
    @State private var second: UUID?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let cups = store.workspace.cups(for: recipeID)
        ScrollView {
            if cups.count >= 2 {
                let a = cups.first(where: { $0.id == first }) ?? cups[1]
                let b = cups.first(where: { $0.id == second }) ?? cups[0]
                let changes = b.differences(from: a)
                let layout = type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
                VStack(alignment: .leading, spacing: 16) {
                    Text(store.workspace.record(recipeID)?.displayName ?? "My cups").mugshotDisplay(size: 30)
                    layout {
                        column(a, choices: cups, selected: $first, excluding: b.id)
                        column(b, choices: cups, selected: $second, excluding: a.id)
                    }
                    Text("What changed").mugshotDisplay(size: 24)
                    if changes.isEmpty { Text("No recorded changes to preparation.").foregroundStyle(Color.roastBrown) }
                    ForEach(changes.indices, id: \.self) { i in Text(changes[i]); Divider() }
                }.padding(18)
            }
        }.homeRecipePage().navigationTitle("Compare cups").navigationBarTitleDisplayMode(.inline)
    }

    private func column(_ attempt: HomeAttemptRecord, choices: [HomeAttemptRecord], selected: Binding<UUID?>,
                        excluding id: UUID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Menu {
                ForEach(choices.filter { $0.id != id }) { choice in
                    Button(choice.createdAt.formatted()) { selected.wrappedValue = choice.id }
                }
            } label: {
                Label(attempt.cupDate, systemImage: "chevron.down").frame(minHeight: 44)
            }.disabled(choices.count == 2)
            RecipeArtwork(store: store, id: recipeID, name: attempt.name, personalPhoto: attempt.coverPhoto ?? attempt.photoNames.first, ratio: 0.85)
            Text(attempt.cupRating).font(.headline).foregroundStyle(Color.mugshotSageText)
            Text(attempt.cupDescription).font(.subheadline)
            if !attempt.reaction.isEmpty { Text(attempt.reaction).mugshotDisplay(size: 18) }
            if !attempt.nextTimeNote.isEmpty { Label(attempt.nextTimeNote, systemImage: "bookmark").font(.caption) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
