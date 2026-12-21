import SwiftUI

struct RecipeMakingView: View {
    @Binding var draft: SipDraft
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let cup: HomeRecipeContent
    let onStart: () -> Void
    let onCapture: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var change = false
    @State private var reference: HomeRecipeReference?
    @State private var seeRecipe = false
    @State private var showOriginal = false

    private var steps: [HomePreparationStep] { cup.visibleSteps }
    private var guiding: Bool { draft.homeWorkbenchPhase == .brew && !steps.isEmpty }
    private var index: Int { max(0, min(steps.count - 1, draft.recipeGuideStep ?? 0)) }
    private var recipe: HomeRecipeRecord? {
        draft.launchContext.sourceRecipeIdentityID.flatMap { store.workspace.record($0) }
    }
    private var description: String {
        var names = cup.equipment.map(\.displayName)
        if let coffee = cup.coffee?.displayName { names.insert(coffee, at: 0) }
        return names.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if guiding {
                    instruction(steps[index])
                } else {
                    RecipeArtwork(store: store, id: recipe?.id, name: cup.name, ratio: 2)
                    Text(cup.name).mugshotDisplay(size: 30).accessibilityAddTraits(.isHeader)
                    if let recipe, recipe.versions.count > 1 {
                        controls {
                            Text(recipe.original?.id == draft.launchContext.homeRecipeVersionID ? "Original" : "My usual")
                            Spacer()
                            Button(recipe.original?.id == draft.launchContext.homeRecipeVersionID ? "My usual" : "See original") {
                                changeVersion(recipe)
                            }.frame(minHeight: 44)
                        }.font(.subheadline.weight(.semibold))
                    }
                    if let note = draft.repeatReminder?.remoteTrimmedNonEmpty {
                        Label(note, systemImage: "bookmark").font(.callout)
                            .foregroundStyle(Color.roastBrown)
                    }
                    RecipeIngredients(store: store, cup: cup, adjust: { change = true })
                    if !description.isEmpty {
                        Label(description, systemImage: "slider.horizontal.3").font(.subheadline)
                    }
                    RecipeDirections(cup: cup)
                }
                if textSize.isAccessibilitySize { actions }
            }
            .frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .id(guiding ? index : -1)
        .safeAreaInset(edge: .bottom) {
            if !textSize.isAccessibilitySize {
                actions.padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Color.creamWhite).overlay(alignment: .top) { Divider() }
            }
        }
        .tint(.mugshotSageText)
        .sheet(isPresented: $change) {
            RecipeCupEditor(cup: cup, owner: store.scope) { update($0) }
        }
        .sheet(isPresented: $seeRecipe) {
            NavigationStack {
                MakingRecipeReference(store: store, cup: cup, serving: nil)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { seeRecipe = false } } }
                    .navigationDestination(for: RecipeShelfRoute.self, destination: partView)
            }
            .tint(.mugshotSageText)
        }
        .navigationDestination(for: RecipeShelfRoute.self, destination: partView)
    }

    private var controls: AnyLayout {
        textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout())
    }

    private func instruction(_ step: HomePreparationStep) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(cup.name).font(.title2.bold())
            if let note = draft.repeatReminder?.remoteTrimmedNonEmpty {
                Label(note, systemImage: "bookmark").font(.callout).foregroundStyle(Color.roastBrown)
            }
            ProgressView(value: Double(index + 1), total: Double(steps.count)).tint(.mugshotSageText)
            Text("Step \(index + 1) of \(steps.count)").font(.headline).foregroundStyle(Color.roastBrown)
            Text(step.instruction).mugshotDisplay(size: 30).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("recipe.instruction")
            timer
            controls {
                Button("See recipe", systemImage: "book") { seeRecipe = true }
                    .frame(minHeight: 44).accessibilityIdentifier("recipe.seeRecipe")
                if !textSize.isAccessibilitySize { Spacer() }
                Button("Change", systemImage: "slider.horizontal.3") { change = true }
                    .frame(minHeight: 44).accessibilityIdentifier("recipe.change")
            }.font(.body.weight(.semibold)).frame(minHeight: 48)
        }
    }

    @ViewBuilder private func partView(_ route: RecipeShelfRoute) -> some View {
        if case let .detail(ref, serving) = route, let part = store.workspace.version(ref) {
            MakingRecipeReference(store: store, cup: part.content, serving: serving)
        }
    }

    @ViewBuilder private var timer: some View {
        if let started = draft.recipeGuideStarted {
            controls {
                Text(started, style: .timer).monospacedDigit().font(.title)
                Spacer()
                Button("Stop timer") { draft.recipeGuideStarted = nil }.frame(minHeight: 44)
            }
        } else {
            Button("Start timer", systemImage: "timer") { draft.recipeGuideStarted = .now }
                .buttonStyle(RecipeActionStyle(primary: false)).accessibilityIdentifier("recipe.timer")
        }
    }

    private var actions: some View {
        VStack(spacing: 6) {
            if guiding {
                Button(index == steps.count - 1 ? "Finish making" : "Next step") {
                    draft.recipeGuideStarted = nil
                    if index == steps.count - 1 { onCapture() }
                    else { draft.recipeGuideStep = index + 1 }
                }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipe.next")
                controls {
                    if index > 0 {
                        Button("Previous step") {
                            draft.recipeGuideStarted = nil
                            draft.recipeGuideStep = index - 1
                        }.frame(minHeight: 44)
                        Spacer()
                    }
                    Button("I made it") { draft.recipeGuideStarted = nil; onCapture() }.frame(minHeight: 44)
                }.font(.body.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
            } else {
                if !steps.isEmpty {
                    Button(draft.recipeGuideStep == nil ? "Make this" : "Resume making") {
                        draft.recipeGuideStep = index
                        onStart()
                    }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipe.make")
                }
                Button("I made it") { draft.recipeGuideStarted = nil; onCapture() }
                    .buttonStyle(RecipeActionStyle(primary: steps.isEmpty)).accessibilityIdentifier("recipe.made")
            }
        }
    }

    private func changeVersion(_ recipe: HomeRecipeRecord) {
        let wasOriginal = recipe.original?.id == draft.launchContext.homeRecipeVersionID
        guard let version = wasOriginal ? recipe.current : recipe.original else { return }
        draft.launchContext.homeRecipeVersionID = version.id
        draft.recipeGuideStep = nil
        draft.recipeGuideStarted = nil
        update(store.workspace.setup(for: version.content))
    }

    private func update(_ result: HomeRecipeContent) {
        draft.recipeCup = result
        draft.drinkName = result.name
        draft.brewMethod = result.methodDisplayName
        draft.drinkType = result.method.drinkType
        draft.keepRecipeChanges = nil
    }
}

private struct MakingRecipeReference: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let cup: HomeRecipeContent
    let serving: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(cup.name).mugshotDisplay(size: 28).accessibilityAddTraits(.isHeader)
                if let serving, !serving.isEmpty {
                    Text("Use \(serving) in this cup").font(.headline).foregroundStyle(Color.mugshotSageText)
                }
                if !cup.yieldDescription.isEmpty { Text("Makes \(cup.yieldDescription)") }
                RecipeIngredients(store: store, cup: cup)
                RecipeDirections(cup: cup)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.creamWhite.ignoresSafeArea()).foregroundStyle(Color.espressoBrown)
    }
}
