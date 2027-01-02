import SwiftUI

/// Heavy work (including walking exact linked versions) happens once per
/// workspace snapshot, independently of query keystrokes.
struct RecipeIndexContent<Content: View>: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    @ViewBuilder let content: (RecipeDiscoveryIndex) -> Content
    @State private var index: RecipeDiscoveryIndex?

    var body: some View {
        Group {
            if store.scope == owner, let index { content(index) }
            else { ProgressView("Opening your recipes…") }
        }
        .task(id: store.workspace) {
            guard store.scope == owner else { index = nil; return }
            let snapshot = store.workspace
            let fresh = await Task.detached(priority: .userInitiated) { RecipeDiscoveryIndex(snapshot) }.value
            guard !Task.isCancelled, store.scope == owner else { return }
            index = fresh
        }
    }
}

struct RecipeShelfBrowser: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    var allRecipes = false
    var picking = false
    var explore: ((RecipeBrowseRoute) -> Void)?
    var ingredients: (() -> Void)?
    var share: ((SipDraft) -> Void)?
    var create: (() -> Void)?
    var detach: (() -> Void)?
    let open: (HomeRecipeRecord) -> Void
    @State var filter: RecipeShelfFilter = .all
    @State var expanded = false
    @State var query = ""
    @State private var compact = false
    @State private var reference: HomeSavedRecipeReference?

    private var title: String { picking ? "Choose a recipe" : allRecipes ? "All recipes" : "Search recipes" }
    private var friendLinks: [HomeSavedRecipeReference] {
        guard !picking, share != nil, filter == .all || filter == .friends else { return [] }
        return (store.workspace.savedReferences ?? []).filter {
            query.recipeTrim.isEmpty || $0.name.localizedStandardContains(query.recipeTrim)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                filters
                if let detach {
                    Button("Log without a recipe", action: detach)
                        .font(.body.weight(.semibold)).frame(minHeight: 44)
                        .accessibilityIdentifier("recipes.detach")
                }
                RecipeIndexContent(store: store, owner: owner) { index in
                    results(index)
                }
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(Color.creamWhite.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if allRecipes, let create {
                ToolbarItem(placement: .primaryAction) { Button("New recipe", systemImage: "plus", action: create) }
            } else if let ingredients {
                ToolbarItem(placement: .primaryAction) { Button("What can I make?", systemImage: "leaf", action: ingredients) }
            }
        }
        .sheet(item: $reference) { selected in
            if let share, store.scope == owner {
                HomeSharedRecipeScreen(versionID: selected.versionID, ownerID: owner.userID) { draft in
                    guard store.scope == owner, draft.ownerUserID == owner.userID else { return }
                    reference = nil
                    share(draft)
                }
            }
        }
    }

    @ViewBuilder private var filters: some View {
        RecipeSearchField(text: $query, prompt: allRecipes ? "Search recipes or ingredients" : "Name, creator or ingredient")
        if allRecipes {
            ScrollView(.horizontal) {
                HStack(spacing: 8) { chips }
            }.scrollIndicators(.hidden)
            HStack {
                Button("Collections", systemImage: "folder") { explore?(.collections) }
                Spacer()
                Button("Ingredients", systemImage: "leaf") { ingredients?() }
                Spacer()
                Button {
                    compact.toggle()
                } label: {
                    Image(systemName: compact ? "square.grid.2x2" : "list.bullet").frame(width: 44, height: 44)
                }.accessibilityLabel(compact ? "Show photos" : "Show list")
            }.font(.subheadline.weight(.semibold))
        } else {
            DisclosureGroup(isExpanded: $expanded) {
                TastingLensFlowLayout(spacing: 8) { chips }.padding(.top, 12)
            } label: {
                Label(filter == .all ? "Filters and sorting" : filter.rawValue, systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
        }
    }

    private var chips: some View {
        ForEach(RecipeShelfFilter.allCases.filter { !picking || $0 != .components }) { value in
            RecipeFilterChip(title: value.rawValue, selected: value == filter) {
                filter = filter == value ? .all : value
            }
        }
    }

    @ViewBuilder private func results(_ index: RecipeDiscoveryIndex) -> some View {
        let list = index.results(query, filter: filter).filter { !picking || !$0.isComponent }
        let links = friendLinks
        if !links.isEmpty {
            Text("Saved from friends").mugshotDisplay(size: 23).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(links) { link in
                    RecipeShelfRow(title: link.name, subtitle: "Open shared recipe", icon: "person.2", store: store) {
                        reference = link
                    }
                }
            }.sipReviewCard(radius: 18)
        }
        if list.isEmpty && links.isEmpty {
            VStack(spacing: 12) {
                Image("MugsyPoseGuide").resizable().scaledToFit().frame(height: 115).accessibilityHidden(true)
                if query.recipeTrim.isEmpty && filter == .all {
                    Text("No saved drinks yet").mugshotDisplay(size: 24)
                    if picking {
                        Text("You can log this sip without a recipe.").foregroundStyle(Color.roastBrown)
                    } else if let create {
                        Button("Write a recipe", action: create).buttonStyle(RecipeActionStyle())
                    } else {
                        Text("Your recipes will appear here when you save one.").foregroundStyle(Color.roastBrown)
                    }
                } else {
                    Text("No matches").mugshotDisplay(size: 24)
                    Text("Try fewer words or clear the filter.").foregroundStyle(Color.roastBrown)
                    Button("Clear search") { filter = .all; query = "" }.buttonStyle(RecipeActionStyle(primary: false))
                }
            }.frame(maxWidth: .infinity).multilineTextAlignment(.center)
        } else if compact {
            LazyVStack(spacing: 0) {
                ForEach(list) { item in
                    RecipeShelfRow(title: item.displayName, subtitle: index.caption(item, query: query, filter: filter),
                                   image: item, store: store) { open(item) }
                    Divider()
                }
            }.sipReviewCard(radius: 18)
        } else {
            RecipeGrid {
                ForEach(list) { item in
                    Button { open(item) } label: {
                        RecipeTile(store: store, id: item.id, name: item.displayName,
                                   caption: index.caption(item, query: query, filter: filter), ratio: 0.8)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("recipes.tile.\(item.id)")
                }
            }
        }
    }
}

private struct RecipeFilterChip: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected { Image(systemName: "checkmark").font(.caption.bold()) }
                Text(title).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).padding(.vertical, 7).frame(minHeight: 44)
            .background(selected ? Color.mugshotMint : Color.foamWhite, in: Capsule())
            .overlay(Capsule().stroke(selected ? Color.mugshotMint : Color.mugshotLine))
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct RecipeInspirationView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let open: (HomeRecipeRecord) -> Void
    @State private var choices = Set<String>()
    @State private var expanded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("What can I make?").mugshotDisplay(size: 32).accessibilityAddTraits(.isHeader)
                Text("Pick what you have just for this search. Water and ice are left out.").foregroundStyle(Color.roastBrown)
                RecipeIndexContent(store: store, owner: owner) { index in
                    content(index)
                }
            }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
        }
        .background(Color.creamWhite.ignoresSafeArea()).navigationTitle("From your recipes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Clear") { choices.removeAll() }.disabled(choices.isEmpty)
            }
        }
    }

    @ViewBuilder private func content(_ index: RecipeDiscoveryIndex) -> some View {
        let labels = index.options
        if labels.isEmpty {
            Text("Ingredients appear here as you save recipes.").foregroundStyle(Color.roastBrown)
        } else {
            TastingLensFlowLayout(spacing: 8) {
                ForEach(Array(labels.enumerated()).filter { expanded || $0.offset < 8 || choices.contains($0.element) }, id: \.element) { _, label in
                    RecipeFilterChip(title: label.prefix(1).uppercased() + label.dropFirst(), selected: choices.contains(label)) {
                        if !choices.insert(label).inserted { choices.remove(label) }
                    }
                }
                if labels.count > 8 {
                    Button(expanded ? "Less" : "More…") { expanded.toggle() }.frame(minWidth: 44, minHeight: 44)
                }
            }
            if !choices.isEmpty {
                let matches = index.suggestions(choices)
                Text("In reach").mugshotDisplay(size: 24)
                if matches.isEmpty { Text("Nothing yet. Try adding one more ingredient.").foregroundStyle(Color.roastBrown) }
                LazyVStack(spacing: 0) {
                    ForEach(matches) { match in
                        RecipeShelfRow(title: match.recipe.displayName, subtitle: match.summary, image: match.recipe,
                                       store: store) { open(match.recipe) }
                        Divider()
                    }
                }.sipReviewCard(radius: 18)
            } else if let item = store.workspace.libraryItems.first(where: { !$0.isComponent && ($0.current?.content.ingredients.count ?? 0) > 1 }) {
                let keys = Set(item.current?.content.ingredients.map { $0.name.ingredientKey } ?? [])
                let combo = labels.filter { keys.contains($0.ingredientKey) }.prefix(4)
                if !combo.isEmpty {
                    Text("Try these together").mugshotDisplay(size: 24)
                    RecipeShelfRow(title: combo.joined(separator: " · "), subtitle: item.displayName, image: item, store: store) {
                        choices = Set(combo)
                    }.sipReviewCard(radius: 18)
                }
            }
        }
    }
}
