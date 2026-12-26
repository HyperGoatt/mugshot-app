import Foundation

extension RecipePart {
    func content(in state: HomeRecipeWorkspace, type: HomeRecipeTemplate, source: String, creator: String,
                 links: [UUID: HomeRecipeReference] = [:]) throws -> HomeRecipeContent {
        guard hasDetails else { throw RecipeImportError.missingDetails }
        var value = HomeRecipeContent()
        value.name = name.recipeTrim
        value.template = type
        if type == .drink {
            value.method = HomeRecipeContent.recipeMethod(name: value.name, ingredients: items.map(\.name))
        }
        value.sourceURL = source
        value.creatorCredit = creator.recipeTrim
        if !source.isEmpty { value.sourceReuseAllowed = false }
        value.yieldDescription = yield.recipeTrim
        value.equipment = (tools ?? []).map { EquipmentSnapshot(role: .other, displayName: $0) }
        for choice in alternatives ?? [] {
            value.fields.append(HomeCustomField(label: "Variation", value: choice, stableKey: "creator-variation-\(value.fields.count)"))
        }
        value.ingredients = try items.map { item in
            guard !item.name.recipeTrim.isEmpty else {
                throw HomeRecipeWorkspaceError.invalid("Name each ingredient or remove the empty row.")
            }
            var link = item.componentID.flatMap { links[$0] }
            if let id = item.componentID, let version = item.savedVersionID {
                let ref = HomeRecipeReference(recipeID: id, versionID: version)
                guard state.version(ref) != nil else { throw HomeRecipeWorkspaceError.unavailableReference }
                link = ref
            }
            return HomeRecipeIngredient(id: item.id, name: item.name.recipeTrim, amount: item.amount,
                                        unit: item.unit.recipeTrim, recipe: link)
        }
        value.steps = steps.map(\.recipeTrim).filter { !$0.isEmpty }.map { HomePreparationStep(instruction: $0) }
        return value
    }
}

extension HomeRecipeWorkspaceStore {
    /// Components, their parent and the operation receipt share a single local
    /// write. A retry, including one after the extension inbox was not cleared,
    /// must never create another version.
    @discardableResult
    func accept(_ draft: RecipeImport, owner: LocalAccountScope,
                updating: HomeRecipeReference? = nil) throws -> UUID {
        guard scope == owner else { throw RecipeImportError.changedAccount }
        if let receipt = workspace.library.receipts[draft.id.uuidString] {
            guard workspace.record(receipt.drink) != nil else { throw HomeRecipeWorkspaceError.conflict }
            return receipt.drink
        }
        guard draft.canSave else { throw RecipeImportError.missingDetails }
        let prior = workspace.savedSource(draft)
        if let prior, updating == nil {
            if prior.id == draft.drink.id { return prior.id }
            throw RecipeImportError.duplicate
        }
        if let updating {
            guard prior?.reference == updating else { throw HomeRecipeWorkspaceError.conflict }
        }
        let id = updating?.recipeID ?? draft.drink.id
        // Reimporting a skipped part must keep the first source image and
        // any personal replacement. Cover changes have their own confirmation.
        let hasOriginal = workspace.library.covers[id.uuidString]?.original != nil
        let cover = hasOriginal ? nil : try draft.cover.map { try savePhoto($0, attemptID: id) }
        do {
            try mutate { state in
                guard self.scope == owner else { throw RecipeImportError.changedAccount }
                var links: [UUID: HomeRecipeReference] = [:]
                for component in draft.selected {
                    guard component.hasMethod,
                          draft.drink.items.contains(where: { $0.componentID == component.id }) else {
                        throw HomeRecipeWorkspaceError.invalid("Check the linked component and its instructions.")
                    }
                    // A second review of the same post can add a skipped part. Keep
                    // the exact earlier links for parts already on the drink.
                    if let originalLink = prior?.current?.content.ingredients.compactMap(\.recipe).first(where: {
                        state.version($0)?.content.name.ingredientKey == component.name.ingredientKey
                    }) {
                        links[component.id] = originalLink
                        continue
                    }
                    let part = try component.content(in: state, type: .component, source: draft.source, creator: draft.creator)
                    #if DEBUG
                    if draft.multipleFromPost == true, let batch = state.record(component.id) {
                        // A second serving may point to the exact batch already
                        // committed from this same import. A name is insufficient.
                        guard !batch.isArchived, batch.isComponent, let first = batch.original,
                              first.content.sourceURL == part.sourceURL, first.content.creatorCredit == part.creatorCredit,
                              first.content.name == part.name, first.content.ingredients == part.ingredients,
                              first.content.yieldDescription == part.yieldDescription,
                              first.content.steps.map(\.instruction) == part.steps.map(\.instruction),
                              first.content.fields.map(\.value) == part.fields.map(\.value),
                              first.content.equipment.map(\.displayName) == part.equipment.map(\.displayName)
                        else { throw HomeRecipeWorkspaceError.conflict }
                        links[component.id] = .init(recipeID: batch.id, versionID: first.id)
                        continue
                    }
                    #endif
                    try Self.stageRecipe(.init(id: component.id, content: part), in: &state)
                    guard let reference = state.record(component.id)?.reference else {
                        throw HomeRecipeWorkspaceError.unavailableReference
                    }
                    links[component.id] = reference
                }
                var content = try draft.drink.content(in: state, type: draft.asComponent ? .component : .drink,
                                                      source: draft.source, creator: draft.creator, links: links)
                if let previous = prior?.current?.content {
                    // Reimport only adds newly selected components. A deliberate
                    // recipe edit is required to replace personal quantities or steps.
                    let proposed = content
                    content = previous
                    for addition in proposed.ingredients where addition.recipe != nil {
                        if let i = content.ingredients.firstIndex(where: { $0.name.ingredientKey == addition.name.ingredientKey }) {
                            if content.ingredients[i].recipe == nil { content.ingredients[i].recipe = addition.recipe }
                        } else { content.ingredients.append(addition) }
                    }
                }
                try Self.stageRecipe(.init(id: draft.drink.id, recipeID: updating?.recipeID,
                                           baseVersionID: updating?.versionID, content: content), in: &state)
                state.library.receipts[draft.id.uuidString] = .init(drink: id, parts: links.values.map(\.recipeID))
                if let cover {
                    state.library.covers[id.uuidString, default: .init()].original = cover
                }
                guard try JSONEncoder().encode(state).count < 7_500_000 else {
                    throw HomeRecipeWorkspaceError.invalid("This library is too large to sync. Your draft is still available.")
                }
            }
        } catch {
            if let cover { try? FileManager.default.removeItem(at: directory(owner).appendingPathComponent(cover)) }
            throw error
        }
        return id
    }

    func replaceCover(_ data: Data?, for id: UUID, owner: LocalAccountScope) async throws {
        guard scope == owner, workspace.record(id) != nil else { throw RecipeImportError.changedAccount }
        let previous = workspace.library.covers[id.uuidString]?.personal
        var newName: String?
        if let data { newName = try await savePhotoAsync(data, attemptID: id) }
        do {
            try Task.checkCancellation()
            guard scope == owner, workspace.record(id) != nil, workspace.library.covers[id.uuidString]?.personal == previous else {
                throw HomeRecipeWorkspaceError.conflict
            }
            try mutate { $0.library.covers[id.uuidString, default: .init()].personal = newName }
        } catch {
            if let newName { try? FileManager.default.removeItem(at: directory(owner).appendingPathComponent(newName)) }
            throw error
        }
        if let previous, !workspace.referencedPhotoNames.contains(previous),
           (try? HomeRecipeMediaService.path(owner: owner.userID ?? UUID(), name: previous)) != nil {
            try? FileManager.default.removeItem(at: directory(owner).appendingPathComponent(previous))
        }
    }

    /// Convert a one-off Journal entry exactly once. Its recorded measurements,
    /// original time and private notes stay with the sip, including after a retry.
    @discardableResult
    func saveDrink(from attemptID: UUID, owner: LocalAccountScope) throws -> UUID {
        guard owner == scope else { throw RecipeImportError.changedAccount }
        guard let sip = workspace.attempts.first(where: { $0.id == attemptID && $0.savedAt != nil }) else {
            throw HomeRecipeWorkspaceError.unavailableReference
        }
        if let ref = sip.recipe {
            guard workspace.version(ref) != nil else { throw HomeRecipeWorkspaceError.unavailableReference }
            return ref.recipeID
        }
        var content = sip.recipeCandidate
        content.template = .drink
        let draft = HomeRecipeEditorDraft(content: content)
        try mutate { state in
            guard let index = state.attempts.firstIndex(where: { $0.id == sip.id }) else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
            try Self.stageRecipe(draft, in: &state)
            guard let reference = state.record(draft.id)?.reference else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
            state.attempts[index].recipe = reference
            if state.library.pin?.attempt == sip.id {
                state.library.pin = .init(recipe: draft.id)
            }
        }
        return draft.id
    }

    func setHomePin(recipe: UUID? = nil, attempt: UUID? = nil) throws {
        try mutate { state in
            let pin = RecipeCollection.Favorite(recipe: recipe, attempt: attempt)
            state.library.pin = pin == state.library.pin || (recipe == nil && attempt == nil) ? nil : pin
        }
    }
}

extension HomeRecipeWorkspaceStore {
    /// Deliberately a second commit. Failure here never rolls the sip back.
    func keepPortions(from attemptID: UUID) throws {
        try mutate { state in
            guard state.library.pendingDefaults.contains(attemptID) else { return }
            guard let saved = state.attempts.first(where: { $0.id == attemptID && $0.savedAt != nil }),
                  let reference = saved.recipe, let recipe = state.record(reference.recipeID),
                  !recipe.isArchived, let current = recipe.current, let cup = saved.preparation,
                  let baseline = saved.targets, current.id == reference.versionID else {
                throw HomeRecipeWorkspaceError.conflict
            }
            var content = current.content
            for change in cup.changedPortions(from: baseline) {
                guard let i = content.ingredients.firstIndex(where: { $0.id == change.id }),
                      content.ingredients[i].recipe == change.recipe else { throw HomeRecipeWorkspaceError.conflict }
                content.ingredients[i].amount = change.amount
                content.ingredients[i].unit = change.unit
            }
            try Self.stageRecipe(.init(recipeID: reference.recipeID, baseVersionID: current.id, content: content),
                                 in: &state)
            state.library.pendingDefaults.removeAll { $0 == attemptID }
        }
    }

    func forgetPortions(from attemptID: UUID) throws {
        try mutate { $0.library.pendingDefaults.removeAll { $0 == attemptID } }
    }
}
