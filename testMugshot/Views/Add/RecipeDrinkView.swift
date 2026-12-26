import SwiftUI
import PhotosUI

struct RecipeDrinkView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let reference: HomeRecipeReference
    let serving: String?
    let onEdit: (HomeRecipeEditorDraft) -> Void
    let onUse: (RecipeUse) -> Void
    @State private var original = false
    #if DEBUG
    @State private var correction: HomeRecipeEditorDraft?
    #endif
    @State private var adjustment: HomeRecipeContent?
    @State private var changing = false
    private struct SelectedCover: Identifiable {
        let id = UUID()
        let bytes: Data
    }
    @State private var pendingCover: SelectedCover?
    @State private var picture: PhotosPickerItem?
    @State private var coverPicker = false
    @State private var errorText: String?
    @State private var archiveConfirm = false
    @Environment(\.isMugshotTabActive) private var tabIsActive
    @State private var owner: LocalAccountScope?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize

    private var recipe: HomeRecipeRecord? { store.workspace.record(reference.recipeID) }
    private var shown: HomeRecipeReference {
        if original, let first = recipe?.original { return .init(recipeID: reference.recipeID, versionID: first.id) }
        return reference
    }
    private var isPart: Bool { recipe?.isComponent == true }
    private var pinned: Bool { store.workspace.library.pin?.recipe == reference.recipeID }
    private var hasReplacement: Bool { store.workspace.library.covers[reference.recipeID.uuidString]?.personal != nil }

    var body: some View {
        Group {
            if let record = recipe, let version = store.workspace.version(shown) {
                let cup = adjustment ?? store.workspace.setup(for: version.content)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        artwork(cup)
                        Text(cup.name).mugshotDisplay(size: 32)
                            .accessibilityAddTraits(.isHeader)
                        if record.versions.count > 1 { versionPicker(record) }
                        #if DEBUG
                        if let correction, record.reference == shown, adjustment == nil,
                           correction.baseVersionID == shown.versionID, owner == store.scope {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("We found the measurements in the original post. Review them before saving a new version.")
                                    .font(.callout).foregroundStyle(Color.roastBrown)
                                Button("Review corrected recipe", systemImage: "text.badge.checkmark") {
                                    onEdit(correction)
                                }
                                .buttonStyle(RecipeActionStyle(primary: false))
                                .accessibilityIdentifier("recipe.reviewCorrection")
                            }
                        }
                        #endif
                        if let serving, !serving.isEmpty {
                            Text("Use \(serving) in the drink").font(.headline).foregroundStyle(Color.mugshotSageText)
                        }
                        if !cup.yieldDescription.isEmpty { Text("Makes \(cup.yieldDescription)") }
                        if !record.nextTimeNote.recipeTrim.isEmpty && !isPart {
                            Label(record.nextTimeNote, systemImage: "bookmark").font(.subheadline)
                                .foregroundStyle(Color.roastBrown)
                        }
                        RecipeIngredients(store: store, cup: cup, adjust: isPart ? nil : { changing = true })
                        RecipeDirections(cup: cup)
                        let options = cup.fields.filter { $0.stableKey?.hasPrefix("creator-variation-") == true && $0.isVisible }
                        if !options.isEmpty {
                            Text("Variations").font(.headline)
                            ForEach(options) { option in Text(option.value) }
                        }
                        if !cup.notes.recipeTrim.isEmpty {
                            Text("My notes").font(.headline)
                            Text(cup.notes)
                        }
                        usedIn
                        if tabIsActive && textSize.isAccessibilitySize { actions(cup, recipe: record) }
                    }
                    .frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
                    .padding(.horizontal, 20).padding(.bottom, 24)
                }
                .safeAreaInset(edge: .bottom) {
                    if tabIsActive && !textSize.isAccessibilitySize { actions(cup, recipe: record) }
                }
                .toolbar { toolbar(record: record, content: version.content) }
                .sheet(isPresented: $changing) {
                    RecipeCupEditor(cup: cup, owner: store.scope) { adjustment = $0 }
                }
            } else {
                ContentUnavailableView("Recipe unavailable", systemImage: "book.closed")
            }
        }
        .accessibilityHidden(!tabIsActive)
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.creamWhite.ignoresSafeArea())
        .onAppear { if owner == nil { owner = store.scope } }
        #if DEBUG
        .task(id: shown) {
            correction = nil
            guard let record = recipe, record.versions.count == 1, !record.isArchived,
                  let version = record.current, version.id == shown.versionID,
                  let inbox = RecipeInbox.shared else { return }
            let scope = store.scope
            let proposed = await Task.detached(priority: .utility) {
                record.correction(in: inbox, owner: scope.defaultsComponent)
            }.value
            guard !Task.isCancelled, store.scope == scope, recipe?.reference == shown else { return }
            correction = proposed
        }
        #endif
        .photosPicker(isPresented: $coverPicker, selection: $picture, matching: .images)
        .task(id: picture) {
            guard let picture else { return }
            await prepareCover(picture)
        }
        .sheet(item: $pendingCover) { cover in
            ScrollView {
                VStack(spacing: 16) {
                    Text("Use this cover?").mugshotDisplay(size: 28)
                    if let image = UIImage(data: cover.bytes) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                            .accessibilityLabel("New cover for " + (recipe?.displayName ?? "this recipe"))
                    }
                    Text("Only you see this cover. You can restore the original anytime.")
                        .foregroundStyle(Color.roastBrown).multilineTextAlignment(.center)
                    Button("Use this cover") {
                        pendingCover = nil
                        Task { await updateCover(cover.bytes) }
                    }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipe.cover.confirm")
                    Button("Cancel") { pendingCover = nil }.frame(minHeight: 44)
                }.padding(20)
            }.background(Color.creamWhite.ignoresSafeArea()).presentationDragIndicator(.visible)
        }
        .alert("Couldn’t change this recipe", isPresented: Binding(get: { errorText != nil },
            set: { if !$0 { errorText = nil } })) {
            Button("OK") { errorText = nil }
        } message: { Text(errorText ?? "") }
        .confirmationDialog("Move to archive?", isPresented: $archiveConfirm, titleVisibility: .visible) {
            Button("Archive recipe", role: .destructive) { archive() }
        } message: { Text("Past sips and drinks using this recipe will stay intact.") }
    }

    @ViewBuilder private func versionPicker(_ record: HomeRecipeRecord) -> some View {
        let current = record.reference == shown
        let label = current ? "My usual" : record.original?.id == shown.versionID ? "Original" : "As used in this drink"
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        layout {
            Text(label).font(.subheadline.bold())
            Spacer()
            if original || record.original?.id != reference.versionID {
                Button(original ? (record.reference == reference ? "My usual" : "Back to this version") : "See original") {
                    original.toggle()
                    adjustment = nil
                }.accessibilityIdentifier("recipe.version").frame(minHeight: 44)
            } else if let latest = record.reference, latest != shown {
                NavigationLink("My usual", value: RecipeShelfRoute.detail(latest)).frame(minHeight: 44)
            }
        }.font(.subheadline.weight(.medium))
    }

    private func artwork(_ cup: HomeRecipeContent) -> some View {
        RecipeArtwork(store: store, id: reference.recipeID, name: cup.name, ratio: 1.82, radius: 20)
            .overlay(alignment: .bottomTrailing) {
                Menu {
                    Button("Choose a photo", systemImage: "photo") { coverPicker = true }
                    if hasReplacement {
                        Button("Restore original", systemImage: "arrow.uturn.backward") { Task { await updateCover(nil) } }
                    }
                } label: {
                    Image(systemName: "photo").frame(width: 44, height: 44)
                        .imageScale(.medium).font(.system(size: 18, weight: .medium))
                        .background(Color.creamWhite, in: Circle()).foregroundStyle(Color.espressoBrown)
                }.padding(10).accessibilityLabel("Change recipe cover")
            }
    }

    @ToolbarContentBuilder private func toolbar(record: HomeRecipeRecord, content: HomeRecipeContent) -> some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if let url = URL(string: content.sourceURL), url.scheme == "https", let host = url.host, url.user == nil {
                let credit = content.creatorCredit.recipeTrim.isEmpty ? host : content.creatorCredit
                Link(destination: url) {
                    HStack(spacing: 4) {
                        Image(systemName: "link")
                        Text(credit)
                    }.font(.caption).lineLimit(1).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Original recipe from \(credit)")
            } else if !content.creatorCredit.isEmpty {
                Text(content.creatorCredit).font(.caption).lineLimit(1)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                if !isPart && !record.isArchived {
                    Button(pinned ? "Unpin from Home" : "Pin to Home", systemImage: pinned ? "pin.slash" : "pin") {
                        do {
                            try store.setHomePin(recipe: reference.recipeID)
                            Task { await store.synchronize() }
                        } catch { errorText = error.localizedDescription }
                    }
                }
                if record.reference == shown {
                    Button("Edit recipe", systemImage: "pencil") {
                        onEdit(.init(recipeID: reference.recipeID, baseVersionID: shown.versionID, content: content))
                    }
                }
                if !record.isArchived {
                    Button("Archive recipe", systemImage: "archivebox", role: .destructive) { archiveConfirm = true }
                }
            } label: { Image(systemName: "ellipsis") }.accessibilityLabel("Recipe options")
        }
    }

    private func actions(_ cup: HomeRecipeContent, recipe: HomeRecipeRecord) -> some View {
        VStack(spacing: 4) {
            if isPart {
                NavigationLink(value: RecipeShelfRoute.create(component: false, using: shown)) {
                    Text("Use in a drink")
                }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipe.usePart")
            } else {
                if !cup.visibleSteps.isEmpty {
                    Button("Make this") {
                        onUse(.init(content: cup, reference: shown, action: .make, reminder: recipe.nextTimeNote))
                    }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipe.make")
                }
                Button("I made it") {
                    onUse(.init(content: cup, reference: shown, action: .capture, reminder: recipe.nextTimeNote))
                }
                .buttonStyle(RecipeActionStyle(primary: cup.visibleSteps.isEmpty))
                .accessibilityIdentifier("recipe.made")
            }
        }
        .padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 6)
        .background(Color.creamWhite).overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder private var usedIn: some View {
        let parents = store.workspace.drinksUsing(shown)
        if !parents.isEmpty {
            Text("Used in").font(.headline).padding(.top, 6)
            RecipeGrid {
                ForEach(parents) { drink in
                    if let ref = drink.reference {
                        NavigationLink(value: RecipeShelfRoute.detail(ref)) {
                            RecipeTile(store: store, id: drink.id, name: drink.displayName)
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func archive() {
        guard owner == store.scope else { return }
        do {
            try store.mutate { state in
                guard let idx = state.recipes.firstIndex(where: { $0.id == reference.recipeID }) else {
                    throw HomeRecipeWorkspaceError.unavailableReference
                }
                state.recipes[idx].isArchived = true
                if state.library.pin?.recipe == reference.recipeID { state.library.pin = nil }
            }
            Task { await store.synchronize() }
            dismiss()
        } catch { errorText = error.localizedDescription }
    }

    private func prepareCover(_ item: PhotosPickerItem) async {
        guard let owner, owner == store.scope else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw HomeRecipeWorkspaceError.invalid("Choose another photo.")
            }
            let bytes = try await RecipeSourceLoader.cover(data)
            try Task.checkCancellation()
            guard owner == store.scope, item == picture else { return }
            pendingCover = SelectedCover(bytes: bytes)
        } catch is CancellationError { return }
        catch { errorText = error.localizedDescription }
        if item == picture { picture = nil }
    }

    private func updateCover(_ bytes: Data?) async {
        guard let owner, owner == store.scope else { return }
        do {
            try await store.replaceCover(bytes, for: reference.recipeID, owner: owner)
            await store.synchronize()
        } catch is CancellationError { return }
        catch { errorText = error.localizedDescription }
    }
}

struct RecipeIngredients: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let cup: HomeRecipeContent
    var adjust: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let linked = cup.ingredients.filter { $0.recipe != nil }
        let ordinary = cup.ingredients.filter { $0.recipe == nil }
        let layout = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        if !cup.ingredients.isEmpty || adjust != nil {
            layout {
                Text(cup.template == .component ? "Ingredients" : "In this drink").font(.headline)
                Spacer(minLength: 0)
                if let adjust {
                    Button(action: adjust) {
                        Text("Adjust this cup").font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("recipe.adjust")
                }
            }
        }
        if !linked.isEmpty {
            RecipeGrid {
                ForEach(linked) { row in
                    if let ref = row.recipe, let part = store.workspace.version(ref) {
                        NavigationLink(value: RecipeShelfRoute.detail(ref, serving: row.recipeAmount)) {
                            RecipeTile(store: store, id: ref.recipeID, name: part.content.name,
                                       caption: row.recipeAmount, highlighted: true, ratio: 1.64, navigates: true)
                        }.buttonStyle(.plain)
                    } else {
                        Text(row.name + " " + row.recipeAmount)
                    }
                }
            }
        }
        if !ordinary.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(ordinary) { row in
                    layout {
                        Text(row.name)
                        Spacer(minLength: 0)
                        Text(row.recipeAmount).foregroundStyle(Color.roastBrown)
                    }.padding(.vertical, 10).accessibilityElement(children: .combine)
                    Divider()
                }
            }
        }
    }
}

struct RecipeDirections: View {
    let cup: HomeRecipeContent
    var body: some View {
        if !cup.visibleSteps.isEmpty {
            Text("Steps").font(.headline).padding(.top, 6)
            ForEach(Array(cup.visibleSteps.enumerated()), id: \.element.id) { i, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)").bold().foregroundStyle(Color.mugshotSageText)
                    Text(step.instruction).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
        }
    }
}
