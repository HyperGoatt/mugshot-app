import SwiftUI

struct RecipeFolderPicker: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let recipe: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RecipeCollectionsView(store: store, owner: owner, picking: recipe, explore: { _ in })
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .tint(.mugshotSageText).preferredColorScheme(.light)
        .onChange(of: store.scope) { _, scope in if scope != owner { dismiss() } }
    }
}

struct RecipeCollectionsView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    var picking: UUID?
    let explore: (RecipeBrowseRoute) -> Void
    @State private var name = ""
    @State private var problem: String?
    private var folders: [RecipeFolder] { store.workspace.library.folders }

    var body: some View {
        ScrollView {
            if store.scope == owner {
                VStack(alignment: .leading, spacing: 16) {
                    if picking == nil {
                        VStack(spacing: 0) {
                            shortcut(.favorites, "heart")
                            Divider().padding(.leading, 48)
                            shortcut(.untried, "book")
                            Divider().padding(.leading, 48)
                            shortcut(.improve, "pencil")
                        }.sipReviewCard(radius: 18)
                    }
                    Text("My collections").mugshotDisplay(size: 25).accessibilityAddTraits(.isHeader)
                    if !folders.isEmpty { folderRows }
                    HStack(spacing: 10) {
                        TextField("New collection name", text: $name)
                            .padding(.horizontal, 12).frame(minHeight: 50)
                            .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.mugshotLine))
                            .submitLabel(.done).onSubmit(create)
                            .accessibilityIdentifier("recipes.collection.name")
                        Button(action: create) {
                            Image(systemName: "plus").font(.headline).frame(width: 46, height: 46)
                                .background(Color.mugshotSageText, in: Circle()).foregroundStyle(Color.foamWhite)
                        }.disabled(name.recipeTrim.isEmpty).accessibilityLabel("Create collection")
                            .accessibilityIdentifier("recipes.collection.create")
                    }
                    if let problem { Text(problem).font(.footnote).foregroundStyle(Color.roastBrown) }
                }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
        }
        .background(Color.creamWhite.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(picking == nil ? "Collections" : "Add to a collection").navigationBarTitleDisplayMode(.inline)
    }

    private func shortcut(_ filter: RecipeShelfFilter, _ image: String) -> some View {
        RecipeShelfRow(title: filter.rawValue, icon: image, store: store) {
            explore(.search(filter, expanded: false))
        }
    }

    private var folderRows: some View {
        let recipes = store.workspace.libraryItems
        return VStack(spacing: 0) {
            ForEach(folders) { folder in
                let ids = Set(folder.members)
                let members = recipes.filter { ids.contains($0.id) }
                let contains = picking.map { ids.contains($0) } ?? false
                if folder.id != folders.first?.id { Divider().padding(.leading, 48) }
                RecipeShelfRow(title: folder.name, subtitle: "\(members.count) saved", icon: "folder",
                               image: members.first, accessory: picking == nil ? "chevron.right" :
                                   (contains ? "checkmark.circle.fill" : "plus.circle"), store: store) {
                    if let picking { toggle(picking, folder: folder.id) }
                    else { explore(.folder(folder.id)) }
                }.accessibilityValue(contains ? "Selected" : "")
            }
        }.sipReviewCard(radius: 18)
    }

    private func toggle(_ recipe: UUID, folder: UUID) {
        do {
            try store.toggleMember(recipe, in: folder, owner: owner)
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    private func create() {
        guard !name.recipeTrim.isEmpty else { return }
        do {
            let id = try store.createFolder(name.recipeTrim, owner: owner)
            name = ""
            problem = nil
            if let picking { toggle(picking, folder: id) }
            else { explore(.folder(id)) }
        } catch { problem = error.localizedDescription }
    }
}

struct RecipeFolderView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let folderID: UUID
    let open: (HomeRecipeRecord) -> Void
    @State private var selecting = false
    @State private var problem: String?

    var body: some View {
        let folder = store.workspace.library.folders.first { $0.id == folderID }
        ScrollView {
            if store.scope == owner, let folder {
                let ids = Set(folder.members)
                let recipes = store.workspace.libraryItems
                let included = recipes.filter { ids.contains($0.id) }
                VStack(alignment: .leading, spacing: 16) {
                    if selecting {
                        if let problem { Text(problem).font(.footnote) }
                        LazyVStack(spacing: 0) {
                            ForEach(recipes) { recipe in
                                let selected = ids.contains(recipe.id)
                                RecipeShelfRow(title: recipe.displayName, image: recipe,
                                               accessory: selected ? "checkmark.circle.fill" : "plus", store: store) {
                                    do {
                                        try store.toggleMember(recipe.id, in: folderID, owner: owner)
                                        problem = nil
                                    } catch { problem = error.localizedDescription }
                                }
                                .background(selected ? Color.mugshotMint.opacity(0.3) : Color.clear)
                                .accessibilityValue(selected ? "Selected" : "")
                                .accessibilityIdentifier("recipes.member.\(recipe.id)")
                            }
                        }.background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                    } else {
                        Button("Add or remove recipes", systemImage: "plus") { selecting = true }
                            .frame(minHeight: 44).accessibilityIdentifier("recipes.collection.edit")
                        if included.isEmpty {
                            Text("Choose recipes to keep together here.").foregroundStyle(Color.roastBrown)
                        } else {
                            RecipeGrid {
                                ForEach(included) { recipe in
                                    Button { open(recipe) } label: {
                                        RecipeTile(store: store, id: recipe.id, name: recipe.displayName,
                                                   caption: recipe.current?.content.shelfCaption ?? "", ratio: 0.8)
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.creamWhite.ignoresSafeArea())
        .navigationTitle(selecting ? "Choose recipes" : folder?.name ?? "Collection")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if selecting {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { selecting = false }.accessibilityIdentifier("recipes.collection.done")
                }
            }
        }
    }
}

struct RecipeNextPicker: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    @State private var query = ""

    var body: some View {
        ScrollView {
            if store.scope == owner {
                let choices = store.workspace.libraryItems.filter { !$0.isComponent && $0.reference != nil }
                VStack(alignment: .leading, spacing: 14) {
                    Text("Keep one drink in Add until you log it. Your usual stays the same.")
                        .foregroundStyle(Color.roastBrown)
                    if choices.count > 8 { RecipeSearchField(text: $query, prompt: "Search drinks") }
                    if let problem { Text(problem).font(.footnote) }
                    LazyVStack(spacing: 0) {
                        ForEach(choices.filter { query.recipeTrim.isEmpty || $0.displayName.localizedStandardContains(query.recipeTrim) }) { item in
                            let selected = store.workspace.library.nextUp == item.id
                            RecipeShelfRow(title: item.displayName, subtitle: selected ? "Next up now" : item.current?.content.shelfCaption ?? "",
                                           image: item, accessory: selected ? "checkmark.circle.fill" : "chevron.right", store: store) {
                                choose(selected ? nil : item.id)
                            }.accessibilityIdentifier("recipes.choose.\(item.id)")
                        }
                    }.sipReviewCard(radius: 18)
                    if store.workspace.library.nextUp != nil {
                        Button("Clear Next up") { choose(nil) }.frame(minHeight: 44)
                    }
                }.padding(18).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.creamWhite.ignoresSafeArea()).navigationTitle("Next up").navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ id: UUID?) {
        do {
            try store.setNextUp(id, owner: owner)
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}
