#if DEBUG
import Foundation
import Supabase

/// The signed-in app is the only network client. Neither a share extension
/// nor the phone receives the provider credential or the service role.
struct SocialAnalysisClient {
    let eligible: @MainActor (UUID) async throws -> Bool
    let analyze: @MainActor (UUID, UUID, [SocialReadingInput]) async throws -> SocialReading

    private struct Check: Encodable {
        let owner: UUID
        let check = true
    }
    private struct Eligibility: Decodable { let allowed: Bool }
    private struct Request: Encodable {
        let owner: UUID
        let job: UUID
        let consent = true
        let evidence: [SocialReadingInput]
    }

    @MainActor
    private static func client(for owner: UUID) throws -> SupabaseClient {
        try Task.checkCancellation()
        guard SocialTicket.analysisPilot else { throw RecipeImportError.unavailable }
        let client = try SupabaseClientProvider.shared.client()
        guard client.auth.currentUser?.id == owner else { throw RecipeImportError.changedAccount }
        return client
    }

    static let configured = Self(eligible: { owner in
        let api = try client(for: owner)
        let response: Eligibility = try await api.functions.invoke(
            "read-social-post", options: FunctionInvokeOptions(body: Check(owner: owner))
        )
        _ = try client(for: owner)
        return response.allowed
    }, analyze: { owner, job, input in
        guard !input.isEmpty else { throw RecipeImportError.unreadable }
        let api = try client(for: owner)
        let response: SocialReading = try await api.functions.invoke(
            "read-social-post", options: FunctionInvokeOptions(body: Request(owner: owner, job: job, evidence: input))
        )
        _ = try client(for: owner)
        return response
    })
}
#endif
