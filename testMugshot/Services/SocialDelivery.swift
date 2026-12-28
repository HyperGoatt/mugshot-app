#if DEBUG
import Foundation
import Supabase

/// Only the containing app can commit a result. The account lock is held
/// during each synchronous library write and its receipt, never across await.
@MainActor
struct SocialDelivery {
    let inbox: RecipeInbox
    let recipes: HomeRecipeWorkspaceStore
    let data: DataManager

    @discardableResult
    func apply(_ ticket: SocialTicket, owner: LocalAccountScope, automatic: Bool) throws -> SocialTicket {
        guard ticket.owner == owner.defaultsComponent, recipes.scope == owner else { throw RecipeImportError.changedAccount }
        return try inbox.socialDirectory(owner: ticket.owner, fromShare: true) { directory in
            var current = try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner)
            guard current == ticket, !SocialFiles.expired(current, now: Date()) else {
                throw RecipeImportError.changedAccount
            }
            let ready = current.readyIDs(automatic: automatic)
            var hadProblem = false
            for draft in ticket.findings.recipes where ready.contains(draft.id) {
                do {
                    if let saved = recipes.workspace.savedSource(draft) {
                        guard !saved.isArchived else { throw RecipeImportError.duplicate }
                        let parts = saved.current?.content.ingredients.filter { $0.recipe != nil }.map(\.name) ?? []
                        current.complete(draft.id, record: saved.id, savedName: saved.displayName, savedParts: parts)
                    } else {
                        let identifier = try recipes.accept(draft, owner: owner)
                        current.complete(draft.id, record: identifier)
                    }
                } catch { hadProblem = true; continue }
                current = try SocialFiles.write(current, in: directory)
            }
            for cafe in ticket.findings.cafes where ready.contains(cafe.id) {
                guard let place = cafe.chosen else { continue }
                do {
                    let id = try data.keepSocialCafe(place, owner: owner, operation: cafe.id)
                    current.complete(cafe.id, record: id)
                } catch { hadProblem = true; continue }
                current = try SocialFiles.write(current, in: directory)
                if owner == .guest { data.acknowledgeSocialCafes([cafe.id], owner: owner) }
            }
            if hadProblem { throw RecipeImportError.unavailable }
            return current
        }
    }
}

/// The social import owns only the want-to-try flag. Avoid the normal
/// full-state upsert, which would also send a favorite and discovery note.
struct SocialCafeMembership: Encodable, Equatable {
    let userID: UUID
    let cafeID: UUID
    let wantToTry = true
    enum CodingKeys: String, CodingKey {
        case userID = "user_id", cafeID = "cafe_id", wantToTry = "want_to_try"
    }
}

@MainActor
enum SocialCafeSync {
    static func submit(_ cafe: Cafe, owner: UUID) async throws {
        let client = try SupabaseClientProvider.shared.client()
        guard client.auth.currentUser?.id == owner, cafe.wantToTry,
              let place = cafe.appleMapsPlaceID, !place.isEmpty else { throw RecipeImportError.changedAccount }
        let remote = try await CafeService(client: client).findOrCreateCafe(from: cafe)
        try Task.checkCancellation()
        guard client.auth.currentUser?.id == owner, remote.appleMapsPlaceID == place else {
            throw RecipeImportError.unavailable
        }
        try await client.from("user_cafe_states")
            .upsert(SocialCafeMembership(userID: owner, cafeID: remote.id), onConflict: "user_id,cafe_id")
            .execute()
    }
}
#endif
