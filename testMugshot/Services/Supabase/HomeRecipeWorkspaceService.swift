import Foundation
import Supabase

@MainActor
protocol HomeRecipeWorkspaceTransport {
    func fetch(ownerID: UUID) async throws -> HomeRecipeWorkspace
    func requireLibraryWriter(ownerID: UUID) async throws
    func synchronize(_ workspace: HomeRecipeWorkspace, ownerID: UUID) async throws -> HomeRecipeWorkspace
    func uploadPhoto(_ data: Data, name: String, ownerID: UUID) async throws
    func downloadPhoto(name: String, ownerID: UUID) async throws -> Data
}

extension HomeRecipeWorkspace {
    /// A first cup may have a chosen photo or step links before the owner
    /// creates any collection metadata. Keep those writes off the legacy RPC.
    var requiresLibrarySync: Bool {
        if collection != nil { return true }
        func hasLinks(_ content: HomeRecipeContent?) -> Bool {
            content?.steps.contains { $0.ingredientIDs != nil } == true
        }
        func hasActivity(_ cup: HomeAttemptRecord) -> Bool {
            cup.caption != nil || cup.coverPhoto != nil || cup.componentBatches != nil ||
                hasLinks(cup.targets) || hasLinks(cup.preparation)
        }
        if attempts.contains(where: { hasActivity($0) }) ||
            attemptDrafts.contains(where: { hasActivity($0) }) ||
            attemptConflicts?.contains(where: { hasActivity($0) }) == true { return true }
        if sessions.contains(where: { hasActivity($0.attempt) }) ||
            preparationConflicts?.contains(where: { hasActivity($0.attempt) }) == true { return true }
        if recipeDrafts.contains(where: { hasLinks($0.content) }) ||
            retainedVersions?.contains(where: { hasLinks($0.version.content) }) == true { return true }
        return recipes.contains { recipe in
            recipe.isPostEdition == true || recipe.versions.contains { hasLinks($0.content) }
        }
    }

    var documentForSync: Self {
        var result = self
        if requiresLibrarySync, collection == nil { result.collection = RecipeCollection() }
        result.collection?.supportsRecipeActivity = true
        return result
    }
}

struct HomeRecipeWorkspaceService: HomeRecipeWorkspaceTransport {
    let client: SupabaseClient

    // Check the owner and capability before any new private media leaves
    // this device. A missing migration must not leave an orphaned upload.
    func requireLibraryWriter(ownerID: UUID) async throws {
        let unavailable = HomeRecipeWorkspaceError.invalid("Recipe library sync isn’t available yet.")
        do {
            let ready: Bool = try await client.rpc("home_recipe_library_ready_v1", params: ["p_owner_id": ownerID])
                .execute().value
            guard ready else { throw unavailable }
        } catch where SupabaseBackendCompatibility.isMissingFunction(error) {
            throw unavailable
        }
    }

    func uploadPhoto(_ data: Data, name: String, ownerID: UUID) async throws {
        try await HomeRecipeMediaService(client: client).upload(data, name: name, owner: ownerID)
    }
    func downloadPhoto(name: String, ownerID: UUID) async throws -> Data {
        try await HomeRecipeMediaService(client: client).download(name: name, owner: ownerID)
    }

    func attachRecipes(_ attachments: [HomeRecipePostAttachment], visitID: UUID, ownerID: UUID) async throws {
        try await client.rpc("set_home_post_recipes_v1", params: HomeRecipeAttachmentRequest(
            pVisitID: visitID, pOwnerID: ownerID, pAttachments: attachments)).execute()
    }

    func content(versionID: UUID) async throws -> HomeRecipeContent? {
        try await client.rpc("get_home_recipe_content_v1", params: ["p_version_id": versionID]).execute().value
    }
    func postRecipes(visitID: UUID) async throws -> [HomeSavedRecipeReference] {
        try await client.rpc("get_home_post_recipes_v1", params: ["p_visit_id": visitID]).execute().value
    }

    func fetch(ownerID: UUID) async throws -> HomeRecipeWorkspace {
        let response: HomeWorkspaceResponse = try await client.rpc("get_home_workspace_v1", params: ["p_owner_id": ownerID]).execute().value
        var result = response.document ?? HomeRecipeWorkspace()
        result.remoteRevision = response.revision
        result.pendingOperationID = nil
        return result
    }
    func synchronize(_ workspace: HomeRecipeWorkspace, ownerID: UUID) async throws -> HomeRecipeWorkspace {
        guard let operationID = workspace.pendingOperationID else { return try await fetch(ownerID: ownerID) }
        let document = workspace.documentForSync
        let writer = document.requiresLibrarySync ? "save_home_workspace_v2" : "save_home_workspace_v1"
        let response: HomeWorkspaceResponse
        do {
            response = try await client.rpc(writer, params:
                HomeWorkspaceRequest(pExpectedRevision: workspace.remoteRevision, pOperationID: operationID,
                                     pDocument: document, pOwnerID: ownerID)).execute().value
        } catch where document.requiresLibrarySync && SupabaseBackendCompatibility.isMissingFunction(error) {
            throw HomeRecipeWorkspaceError.invalid("Recipe library sync isn’t available yet.")
        }
        var saved = response.document ?? document
        if document.requiresLibrarySync, saved.collection == nil {
            throw HomeRecipeWorkspaceError.invalid("Couldn’t confirm the library update.")
        }
        saved.remoteRevision = response.revision
        saved.pendingOperationID = nil
        return saved
    }
}

private struct HomeRecipeAttachmentRequest: Encodable {
    let pVisitID: UUID
    let pOwnerID: UUID
    let pAttachments: [HomeRecipePostAttachment]
    enum CodingKeys: String, CodingKey {
        case pVisitID = "p_visit_id", pOwnerID = "p_owner_id", pAttachments = "p_attachments"
    }
}

private struct HomeWorkspaceRequest: Encodable {
    let pExpectedRevision: Int
    let pOperationID: UUID
    let pDocument: HomeRecipeWorkspace
    let pOwnerID: UUID
    enum CodingKeys: String, CodingKey {
        case pExpectedRevision = "p_expected_revision"
        case pOperationID = "p_operation_id"
        case pDocument = "p_document"
        case pOwnerID = "p_owner_id"
    }
}
private struct HomeWorkspaceResponse: Decodable {
    let revision: Int
    let document: HomeRecipeWorkspace?
}
