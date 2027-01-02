import SwiftUI

/// The drink guide writes directly into the existing recoverable sip, including
/// edits made after stepping back from Capture. A batch has a separate owner.
struct RecipeMakingView: View {
    @Binding var draft: SipDraft
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let cup: HomeRecipeContent
    let onStart: () -> Void
    let onCapture: () -> Void
    @State private var change = false
    @Environment(\.dynamicTypeSize) private var type

    private var recipe: HomeRecipeRecord? {
        draft.launchContext.sourceRecipeIdentityID.flatMap { store.workspace.record($0) }
    }
    private var editable: Binding<HomeRecipeContent> {
        Binding(get: { draft.recipeCup ?? cup }, set: { update($0) })
    }
    private var position: Binding<Int> {
        Binding(get: { draft.recipeGuideStep ?? 0 }, set: { draft.recipeGuideStep = $0 })
    }
    private var picked: Binding<[UUID: UUID]?> {
        Binding(get: { draft.componentBatches }, set: {
            draft.componentBatches = RecipeGuideLogic.checked($0, in: cup, workspace: store.workspace)
        })
    }

    var body: some View {
        if draft.homeWorkbenchPhase == .brew && !cup.visibleSteps.isEmpty {
            RecipeGuide(store: store, recipeID: recipe?.id, cup: editable, step: position,
                        started: $draft.recipeGuideStarted, duration: $draft.recipeGuideDuration,
                        batches: picked, reminder: draft.repeatReminder, finish: capture)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    RecipeArtwork(store: store, id: recipe?.id, name: cup.name, ratio: 2)
                    Text(cup.name).mugshotDisplay(size: 30).accessibilityAddTraits(.isHeader)
                    if let recipe, recipe.versions.count > 1 {
                        let original = recipe.original?.id == draft.launchContext.homeRecipeVersionID
                        Button(original ? "Back to recipe" : "See original") { changeVersion(recipe) }
                            .font(.subheadline.bold()).frame(minHeight: 44)
                    }
                    if let note = draft.repeatReminder?.remoteTrimmedNonEmpty {
                        Label(note, systemImage: "bookmark").font(.callout).foregroundStyle(Color.roastBrown)
                    }
                    Text("Ingredients").mugshotDisplay(size: 26)
                    RecipePortionRows(store: store, cup: editable, batches: picked)
                    Button("Adjust this cup", systemImage: "slider.horizontal.3") { change = true }
                        .frame(minHeight: 44).accessibilityIdentifier("recipe.adjust")
                    RecipeDirections(cup: cup, jump: { draft.recipeGuideStep = $0; onStart() })
                    if type.isAccessibilitySize { actions }
                }
                .frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
            .safeAreaInset(edge: .bottom) {
                if !type.isAccessibilitySize { actions.padding(16).background(Color.creamWhite) }
            }
            .tint(.mugshotSageText)
            .sheet(isPresented: $change) {
                RecipeCupEditor(cup: cup, owner: store.scope, store: store, recipeID: recipe?.id, apply: update)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if !cup.visibleSteps.isEmpty {
                Button(draft.recipeGuideStep == nil ? "Make this" : "Resume making") {
                    draft.recipeGuideStep = draft.recipeGuideStep ?? 0
                    onStart()
                }.buttonStyle(RecipePrimaryStyle()).accessibilityIdentifier("recipe.make")
            }
            Button("Log this sip", action: capture)
                .buttonStyle(RecipePrimaryStyle(filled: cup.visibleSteps.isEmpty)).accessibilityIdentifier("recipe.made")
        }
    }

    private func capture() {
        draft.recipeGuideStarted = nil
        draft.recipeGuideDuration = nil
        onCapture()
    }

    private func changeVersion(_ recipe: HomeRecipeRecord) {
        let wasOriginal = recipe.original?.id == draft.launchContext.homeRecipeVersionID
        guard let version = wasOriginal ? recipe.current : recipe.original else { return }
        draft.launchContext.homeRecipeVersionID = version.id
        draft.recipeGuideStep = nil
        draft.recipeGuideStarted = nil
        draft.recipeGuideDuration = nil
        draft.componentBatches = nil
        update(store.workspace.setup(for: version.content))
    }

    private func update(_ result: HomeRecipeContent) {
        draft.recipeCup = result
        draft.componentBatches = RecipeGuideLogic.checked(draft.componentBatches, in: result, workspace: store.workspace)
        draft.drinkName = result.name
        draft.brewMethod = result.methodDisplayName
        draft.drinkType = result.method.drinkType
        draft.keepRecipeChanges = nil
        draft.recipePublication = .privateOriginal
    }
}

struct RecipeGuide: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let recipeID: UUID?
    @Binding var cup: HomeRecipeContent
    @Binding var step: Int
    @Binding var started: Date?
    @Binding var duration: Double?
    @Binding var batches: [UUID: UUID]?
    var reminder: String?
    var batch = false
    var readOnly = false
    let finish: () -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene
    @Environment(\.isMugshotTabActive) private var active
    @State private var sheet: Sheet?
    @State private var overview = false
    @State private var originalIdle: Bool?

    private enum Sheet: String, Identifiable {
        case adjustments, ingredients, advanced
        var id: String { rawValue }
    }

    private var steps: [HomePreparationStep] { cup.visibleSteps }
    private var index: Int { max(0, min(steps.count - 1, step)) }
    private var controls: AnyLayout {
        type >= .xxLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    }
    private var awake: Bool { scene == .active && active && !steps.isEmpty && sheet == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let reminder = reminder?.remoteTrimmedNonEmpty {
                    Label(reminder, systemImage: "bookmark").font(.callout).foregroundStyle(Color.roastBrown)
                }
                if steps.indices.contains(index) {
                    if overview {
                        RecipeDirections(cup: cup, jump: { move($0); overview = false }, active: index)
                    } else {
                        Text(steps[index].instruction).mugshotDisplay(size: 34)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("recipe.instruction")
                    }
                    values(steps[index])
                    if readOnly {
                        sharedIngredients(RecipeGuideLogic.visible(cup.ingredients, step: steps[index]))
                    } else if !cup.ingredients.isEmpty {
                        RecipePortionRows(store: store, cup: $cup, batches: $batches,
                                          instruction: steps[index], allowBatches: !batch)
                            .padding(.horizontal, 12).padding(.vertical, 5).cardStyle()
                    }
                    controls {
                        if !readOnly || !cup.ingredients.isEmpty {
                            Button("Ingredients", systemImage: "list.bullet") { sheet = .ingredients }
                                .frame(minHeight: 44).accessibilityIdentifier("recipe.seeRecipe")
                        }
                        if type < .xxLarge { Spacer() }
                        Button(overview ? "Focus" : "All steps", systemImage: "book") { overview.toggle() }
                            .frame(minHeight: 44).accessibilityIdentifier("recipe.allSteps")
                    }
                    RecipeClock(step: steps[index], started: $started, duration: $duration)
                    if !readOnly {
                        controls {
                            Button(batch ? "Adjust batch" : "Adjust cup", systemImage: "pencil") { sheet = .adjustments }
                                .frame(minHeight: 44).accessibilityIdentifier("recipe.change")
                            if type < .xxLarge { Spacer() }
                            Button("Prep details") { sheet = .advanced }.frame(minHeight: 44)
                        }
                        Text(batch ? "Changes stay with this batch. Pause to finish later." :
                                "Changes stay with this cup. Pause to finish later.")
                            .font(.footnote).foregroundStyle(Color.roastBrown)
                    }
                }
                if type.isAccessibilitySize { actions }
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            .padding(.horizontal, 18).padding(.vertical, 10)
        }
        .id(index).scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            if !type.isAccessibilitySize {
                actions.padding(.horizontal, 16).padding(.vertical, 10)
                    .background(.ultraThinMaterial).background(Color.creamWhite.opacity(0.84))
            }
        }
        .background(Color.creamWhite.ignoresSafeArea()).tint(.mugshotSageText)
        .sheet(item: $sheet) { mode in
            if readOnly {
                NavigationStack {
                    ScrollView { sharedIngredients(cup.ingredients).padding(18) }
                        .homeRecipePage().navigationTitle("Ingredients").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } }
                        }
                }
            } else if mode == .ingredients {
                NavigationStack {
                    MakingRecipeReference(store: store, cup: cup, serving: nil)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil } }
                        }
                        .navigationDestination(for: RecipeShelfRoute.self) { route in
                            if case let .detail(ref, serving) = route, let part = store.workspace.version(ref) {
                                MakingRecipeReference(store: store, cup: part.content, serving: serving,
                                                      part: !batch && RecipeGuideLogic.canSelect(ref, in: cup.ingredients) ? ref : nil,
                                                      selected: $batches)
                            }
                        }
                }.tint(.mugshotSageText)
            } else {
                RecipeCupEditor(cup: cup, owner: store.scope, store: store, recipeID: recipeID,
                                advanced: mode == .advanced) { cup = $0 }
            }
        }
        .onChange(of: awake, initial: true) { _, value in keepAwake(value) }
        .onDisappear { keepAwake(false) }
    }

    // A shared original is only a projection. In particular, never resolve any
    // nested references against the viewer’s private recipes or batch history.
    @ViewBuilder private func sharedIngredients(_ items: [HomeRecipeIngredient]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(items) { row in HomeRecipeValue(row.name, value: row.recipeAmount) }
            }.padding(14).cardStyle()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RecipeArtwork(store: store, id: recipeID, name: cup.name, ratio: 0.92, radius: 13)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 6) {
                Text(cup.name).font(.headline)
                HStack {
                    ProgressView(value: Double(index + 1), total: Double(max(1, steps.count)))
                        .accessibilityHidden(true)
                    Text("\(index + 1) of \(steps.count)").font(.caption).foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    @ViewBuilder private func values(_ current: HomePreparationStep) -> some View {
        if let time = current.startSeconds, time > 0 {
            Label("At \(HomeRecipeContent.durationSummary(time))", systemImage: "timer")
        }
        if let grams = current.waterGrams {
            Label(current.waterMode == .cumulative ? "Pour to \(HomeRecipeContent.number(grams)) g" :
                    "Add \(HomeRecipeContent.number(grams)) g", systemImage: "drop")
            if current.waterMode == .incremental, let total = cup.cumulativeWater(through: index) {
                Text("\(HomeRecipeContent.number(total)) g total").font(.subheadline)
            }
        }
    }

    private var actions: some View {
        controls {
            if index > 0 {
                Button { move(index - 1) } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 48)
                }.accessibilityLabel("Previous step").accessibilityIdentifier("recipe.previous")
            }
            if index + 1 < steps.count {
                Button("Next step") { move(index + 1) }
                    .buttonStyle(RecipePrimaryStyle(guide: true)).accessibilityIdentifier("recipe.next")
            }
            Button(batch ? "Log batch" : "Log this sip", action: finish)
                .buttonStyle(RecipePrimaryStyle(filled: index + 1 >= steps.count))
                .accessibilityIdentifier(index + 1 >= steps.count ? "recipe.next" : "recipe.finish")
        }
    }

    private func move(_ next: Int) {
        guard steps.indices.contains(next), next != index else { return }
        step = next
        started = nil
        duration = nil
    }

    private func keepAwake(_ flag: Bool) {
        if flag && originalIdle == nil {
            originalIdle = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        } else if !flag, let was = originalIdle {
            UIApplication.shared.isIdleTimerDisabled = was
            originalIdle = nil
        }
    }
}

private struct RecipeClock: View {
    let step: HomePreparationStep
    @Binding var started: Date?
    @Binding var duration: Double?
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let wait = RecipeGuideLogic.duration(step)
        let layout = type >= .xxLarge ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Image(systemName: "timer").font(.title3).accessibilityHidden(true)
            TimelineView(.periodic(from: .now, by: 1)) { tick in
                Text(RecipeGuideLogic.clock(start: started, duration: duration ?? wait, now: tick.date))
                    .font(.title2.bold()).monospacedDigit().frame(maxWidth: .infinity)
            }
            if started == nil {
                let bloom = step.instruction.ingredientKey.contains("bloom")
                Button(bloom ? "Start bloom" : "Start timer") {
                    duration = wait
                    started = .now
                }.accessibilityIdentifier("recipe.timer")
            } else {
                Button("Stop timer") {
                    started = nil
                    duration = nil
                }.accessibilityIdentifier("recipe.stopTimer")
            }
        }
        .frame(minHeight: 54).padding(.horizontal, 14).padding(.vertical, 4).cardStyle()
    }
}

struct MakingRecipeReference: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let cup: HomeRecipeContent
    let serving: String?
    var part: HomeRecipeReference?
    var selected: Binding<[UUID: UUID]?> = .constant(nil)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(cup.name).mugshotDisplay(size: 28).accessibilityAddTraits(.isHeader)
                if let serving, !serving.isEmpty {
                    Text("Use \(serving) in this cup").font(.headline).foregroundStyle(Color.mugshotSageText)
                }
                if let part {
                    RecipeBatchPicker(store: store, reference: part, selected: selected)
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
