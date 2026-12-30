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
                SipFlowStartHeader(count: resumeCount, onResume: onResumeDraft)
                VStack(alignment: .leading, spacing: 15) {
                    SipFlowContextPicker(draft: $draft)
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
                    resume
                    VStack(spacing: 0) {
                        homeAction("New drink recipe", icon: "plus") {
                            destination = .create(component: false)
                            library = true
                        }.accessibilityIdentifier("home.newDrink")
                        Divider().padding(.leading, 66)
                        homeAction("Brew tools", icon: "timer", action: onAdvanced)
                            .accessibilityIdentifier("home.brewTools")
                    }
                    .sipFlowCard()
                    if textSize.isAccessibilitySize { quickAction }
                }
                .font(.body).tint(.mugshotSageText)
                .padding(.horizontal, DesignSystem.Space.md).padding(.top, 10).padding(.bottom, 20)
            }.frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !textSize.isAccessibilitySize {
                quickAction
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

    private func homeAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SipFlowTile(systemImage: icon)
                Text(title).font(.body.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Color.mugshotSageText)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private var quickAction: some View {
        LogASipV3BottomAction(
            title: name.isEmpty ? "I already made it" : "Log \(name)",
            subtitle: "",
            systemImage: "arrow.right",
            identifier: "logASipV3.home.quick",
            action: logNamed
        )
        .lineLimit(2)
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
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(Array(recent.enumerated()), id: \.element.id) { index, sip in
                            let isPin = pinned?.attempt == sip.id ||
                                (sip.recipe != nil && pinned?.recipe == sip.recipe?.recipeID)
                            let label = index == 0 && sip.savedAt != nil ? "Last made" : isPin ? "Pinned" : "Recently made"
                            let recipe = sip.recipe.flatMap { store.workspace.record($0.recipeID) }
                            let drink = recipe?.displayName ?? sip.name
                            Button { onUse(.repeatSip(sip, in: store.workspace)) } label: {
                                VStack(spacing: 0) {
                                    RecipeArtwork(store: store, id: recipe?.id, name: drink,
                                                  personalPhoto: recipe == nil ? sip.photoNames.first : nil,
                                                  ratio: 1.65, radius: 0)
                                    Text(drink).font(.subheadline.weight(.semibold))
                                        .lineLimit(textSize.isAccessibilitySize ? nil : 1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(10)
                                }
                                .frame(width: textSize.isAccessibilitySize ? 220 : 144)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .sipFlowCard(radius: 16)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(drink), \(label)")
                            .accessibilityIdentifier("home.again.\(index)")
                        }
                    }
                    .padding(.bottom, 6)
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
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                     count: textSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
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
                        }.padding(9).sipFlowCard(radius: 14)
                    }.buttonStyle(.plain).accessibilityIdentifier("home.base.\(item)")
                }
            }
        }
    }

    @ViewBuilder private var resume: some View {
        ForEach(store.workspace.sessions.filter { [.preparing, .awaitingReflection].contains($0.currentPhase) }) { session in
            Button { onResumeSession(session.id) } label: {
                Label("Resume \(session.attempt.name)", systemImage: "play.circle")
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
        }
    }
}
