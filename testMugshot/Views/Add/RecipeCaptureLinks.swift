import SwiftUI

/// Keep recipe and preparation work optional on the same photo/name step.
struct RecipeCaptureLinks: View {
    @Binding var draft: SipDraft
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @State private var selection: Selection?
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Selection: Identifiable {
        enum Kind { case recipe, adjustment, preparation }
        let id: UUID
        let owner: LocalAccountScope
        let kind: Kind
    }

    private var owner: LocalAccountScope { .forUserID(draft.ownerUserID) }
    private var recipeID: UUID? { draft.launchContext.sourceRecipeIdentityID }
    private var editable: Bool {
        store.scope == owner && draft.isLibraryHome && draft.launchContext.homeAttemptID == nil
    }

    var body: some View {
        if editable {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    if let id = recipeID, let record = store.workspace.record(id) {
                        RecipeShelfRow(title: record.displayName, subtitle: "Recipe", image: record, store: store) {
                            present(.recipe)
                        }.accessibilityIdentifier("capture.recipe")
                    } else {
                        if let previous = store.workspace.usualCup {
                            RecipeShelfRow(title: previous.name,
                                           subtitle: store.workspace.library.pin == nil ? "Log this again" : "My usual",
                                           icon: "cup.and.saucer", image: previous.recipe.flatMap { store.workspace.record($0.recipeID) },
                                           accessory: "arrow.right", store: store) {
                                guard editable, let previous = store.workspace.usualCup else { return }
                                var choice = RecipeUse.repeatSip(previous, in: store.workspace)
                                choice.action = .capture
                                draft = draft.selectingForCurrentSip(choice)
                            }.accessibilityIdentifier("capture.usual")
                            Divider().padding(.leading, 50)
                        }
                        RecipeShelfRow(title: "Choose a recipe", subtitle: "Optional", icon: "book", store: store) {
                            present(.recipe)
                        }.accessibilityIdentifier("capture.recipe")
                    }
                }.sipReviewCard(radius: 18)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    Button("Prep details", systemImage: "slider.horizontal.3") { present(.preparation) }
                        .frame(minHeight: 44).accessibilityIdentifier("capture.prep")
                    Spacer(minLength: 0)
                    Button("Adjust this cup", systemImage: "chevron.right") { present(.adjustment) }
                        .labelStyle(.titleAndIcon).frame(minHeight: 44).accessibilityIdentifier("capture.adjust")
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
            }
            .sheet(item: $selection) { context in
                if isCurrent(context) {
                    sheet(context)
                }
            }
            .onChange(of: store.scope) { _, _ in selection = nil }
            .onChange(of: draft.id) { _, _ in selection = nil }
        }
    }

    private func present(_ kind: Selection.Kind) {
        guard editable else { return }
        selection = .init(id: draft.id, owner: owner, kind: kind)
    }

    private func isCurrent(_ value: Selection) -> Bool {
        editable && value.owner == owner && value.id == draft.id
    }

    @ViewBuilder private func sheet(_ context: Selection) -> some View {
        switch context.kind {
        case .recipe:
            NavigationStack {
                RecipeShelfBrowser(store: store, owner: context.owner, picking: true,
                                   detach: recipeID == nil ? nil : { detach(context) },
                                   open: { select($0, context: context) })
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { selection = nil } }
                    }
            }.tint(.mugshotSageText).preferredColorScheme(.light)
        case .adjustment, .preparation:
            let current = Self.currentCup(for: draft)
            RecipeCupEditor(cup: current, owner: owner, store: store, recipeID: recipeID,
                            advanced: context.kind == .preparation) { cup in
                guard isCurrent(context) else { return }
                if draft.recipeCup?.directionsForPost != cup.directionsForPost { draft.approvedRecipe = nil }
                draft.recipeCup = cup
                draft.componentBatches = RecipeGuideLogic.checked(draft.componentBatches, in: cup, workspace: store.workspace)
                draft.drinkName = cup.name
                draft.brewMethod = cup.methodDisplayName
                draft.drinkType = cup.method.drinkType
                draft.keepRecipeChanges = nil
                draft.recipePublication = .privateOriginal
            }
        }
    }

    private static func currentCup(for draft: SipDraft) -> HomeRecipeContent {
        var cup = draft.recipeCup ?? .namedCup(draft.drinkName)
        if !draft.drinkName.recipeTrim.isEmpty { cup.name = draft.drinkName.recipeTrim }
        return cup
    }

    private func select(_ item: HomeRecipeRecord, context: Selection) {
        guard isCurrent(context), let recipe = store.workspace.record(item.id), !recipe.isArchived,
              !recipe.isComponent, let content = recipe.current?.content else { return }
        draft = draft.selectingForCurrentSip(.init(content: store.workspace.setup(for: content),
            reference: recipe.reference, action: .capture, reminder: recipe.nextTimeNote))
        selection = nil
    }

    private func detach(_ context: Selection) {
        guard isCurrent(context) else { return }
        draft = draft.selectingForCurrentSip(.init(content: .namedCup(draft.drinkName), action: .quick))
        selection = nil
    }
}
