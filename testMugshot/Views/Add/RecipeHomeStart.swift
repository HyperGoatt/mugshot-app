import SwiftUI

extension RecipeUse {
    static func repeatSip(_ previous: HomeAttemptRecord, in state: HomeRecipeWorkspace) -> Self {
        let fresh = state.repeatDrink(previous)
        let cup = fresh.preparation ?? .namedCup(fresh.name)
        let note = fresh.recipe.flatMap { state.record($0.recipeID)?.nextTimeNote } ?? previous.nextTimeNote
        return Self(content: cup, reference: fresh.recipe, action: .setup, reminder: note)
    }
}

struct RecipeHomeStart: View {
    @Binding var draft: SipDraft
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let resumeCount: Int
    let onResumeDraft: () -> Void
    let onResumeSession: (UUID) -> Void
    let onAdvanced: () -> Void
    let onCompose: (SipDraft) -> Void
    let onUse: (RecipeUse) -> Void
    @Environment(\.firstSipGuide) private var firstSipGuide
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var library = false
    @State private var destination: RecipeShelfRoute?
    @State private var index = RecipeIngredientIndex(HomeRecipeWorkspace())

    private var headingLayout: AnyLayout {
        textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
    }

    private var name: String { draft.drinkName.recipeTrim }
    private var choices: [HomeAttemptRecord] { store.workspace.homeShortcuts }
    private var pinned: RecipeCollection.Favorite? { store.workspace.library.pin }
    private var owner: LocalAccountScope { .forUserID(draft.ownerUserID) }
    private var matches: [HomeRecipeRecord] {
        store.workspace.libraryItems.filter { item in
            !item.isComponent && (item.displayName.localizedStandardContains(name) || index.matches(name, in: item.id))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let firstSipGuide { firstSipGuide }
                MugshotScreenHeader("Log a Sip")
                VStack(alignment: .leading, spacing: 18) {
                    MugshotSegmentedControl(
                        options: [JournalEntryContext.cafe, .home, .elsewhere],
                        selection: Binding(get: { draft.context == .recipe ? .home : draft.context },
                                           set: { draft.selectV3Context($0) }),
                        title: { $0.rawValue }, icon: { $0.systemImage },
                        accessibilityIdentifier: { "logASipV3.context.\($0.rawValue.lowercased())" },
                        stacksAtAccessibilitySizes: true
                    )
                    VStack(alignment: .leading, spacing: 10) {
                        Text("What are you making?").mugshotDisplay(size: 25).accessibilityAddTraits(.isHeader)
                        RecipeSearchField(text: $draft.drinkName, prompt: "Search recipes or name this sip")
                            .onSubmit { if !name.isEmpty { logNamed() } }
                    }
                    if !name.isEmpty { searchResults }
                    else {
                        shortcuts
                        starters
                    }
                    Button {
                        destination = .create(component: false)
                        library = true
                    } label: { Label("New drink recipe", systemImage: "plus").frame(minHeight: 44) }
                        .accessibilityIdentifier("home.newDrink")
                    resume
                    Button(action: onAdvanced) {
                        Label("Brew tools", systemImage: "timer").frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("home.brewTools")
                    if textSize.isAccessibilitySize { quickAction }
                }
                .font(.body).tint(.mugshotSageText)
                .padding(.horizontal, DesignSystem.Space.md).padding(.top, 10).padding(.bottom, 20)
            }.frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize {
                quickAction.padding(.horizontal, DesignSystem.Space.md).padding(.vertical, 10)
                    .background(Color.creamWhite).overlay(alignment: .top) { Divider() }
            }
        }
        .fullScreenCover(isPresented: $library) {
            RecipeLibraryView(owner: owner, origin: "Home", initialRoute: destination, onClose: {
                library = false
            }, onCompose: { next in
                library = false
                onCompose(next)
            }, onUse: { use in
                library = false
                onUse(use)
            })
        }
        .task(id: store.workspace.recipes) {
            let state = store.workspace
            let result = await Task.detached(priority: .userInitiated) { RecipeIngredientIndex(state) }.value
            guard !Task.isCancelled, store.scope == owner else { return }
            index = result
        }
    }

    private var quickAction: some View {
        Button(action: logNamed) {
            Label(name.isEmpty ? "I already made it" : "Log \(name)", systemImage: "cup.and.saucer")
                .lineLimit(2).multilineTextAlignment(.center)
        }
        .buttonStyle(RecipeActionStyle(primary: !name.isEmpty))
        .accessibilityIdentifier("logASipV3.home.quick")
    }

    private func logNamed() {
        onUse(.init(content: store.workspace.setup(for: .namedCup(name)), action: .quick))
    }

    @ViewBuilder private var searchResults: some View {
        let results = matches
        if !results.isEmpty {
            Text("In your recipes").font(.headline)
            RecipeGrid {
                ForEach(results.prefix(8)) { record in
                    if let version = record.current {
                        Button {
                            onUse(.init(content: store.workspace.setup(for: version.content), reference: record.reference,
                                        action: .setup, reminder: record.nextTimeNote))
                        } label: {
                            RecipeTile(store: store, id: record.id, name: record.displayName,
                                       caption: index.via(name, in: record.id).map { "Via \($0)" } ?? "")
                        }
                    }
                }
            }
        }
        allRecipes
    }

    private var allRecipes: some View {
        Button {
            destination = nil
            library = true
        } label: {
            Text("All recipes").font(.subheadline.weight(.semibold))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .foregroundStyle(Color.mugshotSageText).accessibilityIdentifier("home.recipes")
    }

    @ViewBuilder private var shortcuts: some View {
        let recent = choices
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                headingLayout {
                    Text("Make again").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    allRecipes
                }
                RecipeGrid {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { index, sip in
                        let isPin = pinned?.attempt == sip.id ||
                            (sip.recipe != nil && pinned?.recipe == sip.recipe?.recipeID)
                        let label = index == 0 && sip.savedAt != nil ? "Last made" : isPin ? "Pinned" : "Recently made"
                        let recipe = sip.recipe.flatMap { store.workspace.record($0.recipeID) }
                        Button { onUse(.repeatSip(sip, in: store.workspace)) } label: {
                            RecipeTile(store: store, id: recipe?.id, name: recipe?.displayName ?? sip.name, caption: label,
                                       highlighted: true, photo: recipe == nil ? sip.photoNames.first : nil, ratio: 1.4)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("home.again.\(index)")
                    }
                }
            }
        }
    }

    private var starters: some View {
        VStack(alignment: .leading, spacing: 10) {
            headingLayout {
                Text("Start with a drink").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if choices.isEmpty { allRecipes }
            }
            RecipeGrid {
                ForEach(["Latte", "Espresso", "Matcha", "Tea"], id: \.self) { item in
                    Button {
                        var cup = HomeRecipeContent.namedCup(item)
                        if item == "Latte" { cup.method = .espresso }
                        onUse(.init(content: store.workspace.setup(for: cup), action: .setup))
                    } label: {
                        HStack(spacing: 9) {
                            RecipeArtwork(store: store, id: nil, name: item, ratio: 1, radius: 9)
                                .frame(width: 36, height: 36)
                            Text(item).font(.body.weight(.medium))
                            Spacer(minLength: 0)
                        }.padding(9).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.mugshotLine))
                    }.buttonStyle(.plain).accessibilityIdentifier("home.base.\(item)")
                }
            }
        }
    }

    @ViewBuilder private var resume: some View {
        if resumeCount > 0 {
            Button(action: onResumeDraft) {
                Label("Resume a draft", systemImage: "clock.arrow.circlepath").frame(minHeight: 44).contentShape(Rectangle())
            }
        }
        ForEach(store.workspace.sessions.filter { [.preparing, .awaitingReflection].contains($0.currentPhase) }) { session in
            Button { onResumeSession(session.id) } label: {
                Label("Resume \(session.attempt.name)", systemImage: "play.circle")
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
        }
    }
}
