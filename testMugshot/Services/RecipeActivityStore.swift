import Foundation

extension HomeRecipeWorkspaceStore {
    private func editLibrary(owner: LocalAccountScope, recipe id: UUID? = nil,
                             _ edit: (inout RecipeCollection) throws -> Void) throws {
        guard owner == scope else { throw RecipeImportError.changedAccount }
        try mutate { state in
            if let id, state.record(id)?.isArchived != false { throw HomeRecipeWorkspaceError.unavailableReference }
            try edit(&state.library)
        }
        if owner.userID != nil, self === Self.shared {
            Task { if scope == owner { await synchronize() } }
        }
    }

    func setNextUp(_ id: UUID?, owner: LocalAccountScope) throws {
        try editLibrary(owner: owner, recipe: id) { library in
            if let id, workspace.record(id)?.isComponent == true {
                throw HomeRecipeWorkspaceError.invalid("Choose a drink for next time.")
            }
            library.nextUp = id
        }
    }

    func toggleFavorite(_ id: UUID, owner: LocalAccountScope) throws {
        try editLibrary(owner: owner, recipe: id) { library in
            if library.favorites.remove(id) == nil { library.favorites.insert(id) }
        }
    }

    @discardableResult
    func createFolder(_ name: String, owner: LocalAccountScope) throws -> UUID {
        let folder = RecipeFolder(name: name.recipeTrim)
        try editLibrary(owner: owner) { library in
            guard !folder.name.isEmpty, folder.name.count <= 80 else {
                throw HomeRecipeWorkspaceError.invalid("Give your collection a name of up to 80 characters.")
            }
            guard !library.folders.contains(where: { $0.name.localizedCaseInsensitiveCompare(folder.name) == .orderedSame }) else {
                throw HomeRecipeWorkspaceError.invalid("You already have a collection with that name.")
            }
            library.folders.append(folder)
        }
        return folder.id
    }

    func toggleMember(_ id: UUID, in folder: UUID, owner: LocalAccountScope) throws {
        try editLibrary(owner: owner, recipe: id) { library in
            guard let index = library.folders.firstIndex(where: { $0.id == folder }) else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
            if library.folders[index].members.contains(id) {
                library.folders[index].members.removeAll { $0 == id }
            } else { library.folders[index].members.append(id) }
        }
    }

    func saveBatch(_ batch: HomeBatch, owner: LocalAccountScope, finish: Bool) throws {
        guard owner == scope else { throw RecipeImportError.changedAccount }
        try mutate { state in
            guard state.version(batch.recipe)?.content.template == .component, batch.content.template == .component else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
            if let prior = state.library.batches.first(where: { $0.id == batch.id }) {
                guard prior.recipe == batch.recipe else { throw HomeRecipeWorkspaceError.conflict }
                // Ignore delayed lifecycle writes and duplicate Save taps.
                if prior.savedAt != nil { return }
            } else if state.batchDraft(for: batch.recipe.recipeID) != nil {
                throw HomeRecipeWorkspaceError.conflict
            }
            if let name = batch.photoName {
                _ = try HomeRecipeMediaService.path(owner: owner.userID ?? UUID(), name: name)
                guard name.lowercased().hasPrefix(batch.id.uuidString.lowercased() + "-") else {
                    throw HomeRecipeWorkspaceError.invalid("Choose a photo for this batch.")
                }
            }
            var copy = batch
            copy.savedAt = finish ? .now : nil
            if finish {
                if let error = copy.content.validationMessage { throw HomeRecipeWorkspaceError.invalid(error) }
                copy.timerStartedAt = nil
                copy.logging = nil
            }
            state.library.batches.removeAll { $0.id == batch.id }
            state.library.batches.append(copy)
        }
    }
}
