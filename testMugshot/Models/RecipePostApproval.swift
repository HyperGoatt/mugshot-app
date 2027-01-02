import Foundation

/// A permission for one immutable, independently reviewed set of directions.
/// The post never points at an editable private recipe or expands linked parts.
struct RecipePostApproval: Codable, Equatable {
    var owner: UUID
    var draftID: UUID
    var postAudience: VisitVisibility
    var audience: VisitVisibility
    var edition: HomeRecipeReference
}

extension HomeRecipeContent {
    var directionsForPost: Self? {
        guard template != .component, sourceURL.recipeTrim.isEmpty,
              sourceReuseAllowed != false, sourceVersionID == nil || sourceReuseAllowed == true,
              !ingredients.isEmpty || !visibleSteps.isEmpty else { return nil }
        var copy = Self.namedCup(name)
        copy.servings = servings
        copy.creatorCredit = creatorCredit
        copy.sourceVersionID = sourceVersionID
        copy.sourceReuseAllowed = sourceReuseAllowed
        copy.ingredients = ingredients.map { item in
            var row = item
            row.recipe = nil
            if row.amount == nil { row.unit = "" }
            return row
        }
        copy.steps = visibleSteps.map { .init(id: $0.id, instruction: $0.instruction) }
        return copy.validationMessage == nil ? copy : nil
    }
}

extension SipDraft {
    func permittedAttachments(in workspace: HomeRecipeWorkspace) -> [HomeRecipePostAttachment] {
        guard isLibraryHome, let approval = approvedRecipe,
              ownerUserID == approval.owner, id == approval.draftID,
              approval.postAudience == visibility, approval.audience != .private,
              approval.audience.breadth <= visibility.breadth,
              let record = workspace.record(approval.edition.recipeID), record.isPostEdition == true,
              record.isArchived, record.reference == approval.edition,
              record.editionForDraft == id, record.editionAudience == approval.audience.supabaseValue,
              let content = record.current?.content, content.directionsForPost == content else { return [] }
        if let cup = recipeCup {
            guard cup.directionsForPost == content else { return [] }
        } else if isHomeLibraryPost != true { return [] }
        return [.init(versionID: approval.edition.versionID, audience: approval.audience.supabaseValue,
                      acknowledgesSharing: true)]
    }
}

extension HomeRecipeWorkspaceStore {
    /// Stage privately using the same immutable workspace writer. The existing
    /// post worker is the only place that grants access after publication.
    func approveDirections(for draft: SipDraft, audience: VisitVisibility) throws -> RecipePostApproval {
        guard let user = draft.ownerUserID, scope == .user(user), draft.isLibraryHome,
              audience != .private, audience.breadth <= draft.visibility.breadth,
              let content = draft.recipeCup?.directionsForPost else { throw HomeRecipeWorkspaceError.unavailableReference }
        if let recipe = draft.launchContext.sourceRecipeIdentityID {
            guard let version = draft.launchContext.homeRecipeVersionID,
                  let original = workspace.version(.init(recipeID: recipe, versionID: version))?.content,
                  original.sourceURL.recipeTrim.isEmpty, original.sourceVersionID == content.sourceVersionID,
                  original.creatorCredit == content.creatorCredit, original.sourceReuseAllowed != false else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
        }
        // Use different editions for distinct audience grants. A public version
        // cannot be made private again by sharing it with fewer people.
        let existing = workspace.recipes.first {
            $0.isPostEdition == true && $0.isArchived && $0.editionForDraft == draft.id &&
                $0.editionAudience == audience.supabaseValue && $0.current?.content == content
        }
        let edition: HomeRecipeReference
        if let reference = existing?.reference {
            edition = reference
        } else {
            let version = HomeRecipeVersion(content: content)
            let record = HomeRecipeRecord(versions: [version], isArchived: true, isPostEdition: true,
                                          editionForDraft: draft.id, editionAudience: audience.supabaseValue)
            try mutate { $0.recipes.append(record) }
            edition = .init(recipeID: record.id, versionID: version.id)
        }
        return RecipePostApproval(owner: user, draftID: draft.id, postAudience: draft.visibility,
                                  audience: audience, edition: edition)
    }
}
