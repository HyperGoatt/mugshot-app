import Foundation
import Supabase

/// A viewer-specific mean of shared cafe reviews. Never persist it on Cafe,
/// where a later viewer or a different score source could reuse it.
struct VisibleCafeRating: Equatable {
    let average: Double
    let count: Int
}

protocol CafeRatingSource {
    var accountID: UUID? { get }
    func page(cafeIDs: Set<UUID>, after: UUID?, limit: Int, viewerID: UUID) async throws -> [CafeRatingService.Post]
    func scores(visitIDs: [UUID], viewerID: UUID) async throws -> [CafeRatingService.Reflection]
    func legacy(visitIDs: [UUID], viewerID: UUID) async throws -> [CafeRatingService.Pulse]
}

struct CafeRatingService {
    private let source: any CafeRatingSource
    private static let pageSize = 100 // Maximum IDs accepted by the caller-bound feed projection.
    struct InvalidPage: Error {}

    init(client: SupabaseClient) {
        self.init(source: SupabaseCafeRatingSource(client: client))
    }

    init(source: any CafeRatingSource) {
        self.source = source
    }

    /// Only standalone sips and the unique primary sip can represent a cafe session.
    struct Post: Decodable {
        let id: UUID
        let cafe_id: UUID
        let visibility: String
        let upload_state: String
        let context_type: String?
        let cafe_session_id: UUID?
        let cafe_session_role: String?

        var eligible: Bool {
            (visibility == "everyone" || visibility == "friends") &&
                upload_state == "complete" &&
                (context_type == nil || context_type?.lowercased() == "cafe") &&
                (cafe_session_id == nil ? cafe_session_role == nil : cafe_session_role == "primary")
        }
    }

    struct Reflection: Decodable {
        let visit_id: UUID
        let context_score: Double?
        let share_context_rating: Bool?
    }

    struct Pulse: Decodable {
        let session_id: UUID
        let primary_visit_id: UUID
        let cafe_id: UUID
        let includes_cafe_rating: Bool
        let cafe_rating: Double?
    }

    private func checkViewer(_ viewerID: UUID) throws {
        try Task.checkCancellation()
        guard source.accountID == viewerID else { throw CancellationError() }
    }

    /// Stream all matching IDs independently of the shorter list of recent sips.
    /// Keep only a page in memory and never publish a partial result on error.
    func fetchVisibleRating(cafeIDs: Set<UUID>, viewerID: UUID) async throws -> VisibleCafeRating? {
        guard !cafeIDs.isEmpty else { return nil }
        var cursor: UUID?
        var count = 0
        var tenths = 0
        while true {
            try checkViewer(viewerID)
            let posts = try await source.page(
                cafeIDs: cafeIDs, after: cursor, limit: Self.pageSize, viewerID: viewerID
            )
            try checkViewer(viewerID)
            guard posts.count <= Self.pageSize else { throw InvalidPage() }
            var eligible: [UUID: Post] = [:]
            for post in posts {
                if let cursor, post.id.uuidString <= cursor.uuidString { throw InvalidPage() }
                cursor = post.id
                if cafeIDs.contains(post.cafe_id), post.eligible { eligible[post.id] = post }
            }
            let ratings = try await pageRatings(eligible, viewerID: viewerID)
            for value in ratings where (0.5...5.0).contains(value) {
                tenths += Int((value * 10).rounded())
                count += 1
            }
            if posts.count < Self.pageSize { break }
        }
        try checkViewer(viewerID)
        guard count > 0 else { return nil }
        return VisibleCafeRating(average: Double(tenths) / Double(10 * count), count: count)
    }

    private func pageRatings(_ posts: [UUID: Post], viewerID: UUID) async throws -> [Double] {
        guard !posts.isEmpty else { return [] }
        let reflections = try await source.scores(visitIDs: Array(posts.keys), viewerID: viewerID)
        try checkViewer(viewerID)
        var remaining = posts
        var values: [Double] = []
        for row in reflections {
            // The server masks other users' withheld scores and returns a nil
            // sharing flag. Owners can still read their private original.
            guard remaining.removeValue(forKey: row.visit_id) != nil else { throw InvalidPage() }
            if row.share_context_rating != false, let value = row.context_score { values.append(value) }
        }

        // Only sessions predating reflections can contribute a public Pulse.
        // A nil or withheld V3 rating has already consumed its primary ID.
        let legacyIDs = remaining.values.filter { $0.cafe_session_id != nil }.map(\.id)
        guard !legacyIDs.isEmpty else { return values }
        let pulses = try await source.legacy(visitIDs: legacyIDs, viewerID: viewerID)
        try checkViewer(viewerID)
        for row in pulses {
            guard let post = remaining.removeValue(forKey: row.primary_visit_id),
                  post.cafe_session_id == row.session_id, post.cafe_id == row.cafe_id,
                  row.includes_cafe_rating, let value = row.cafe_rating else { continue }
            values.append(value)
        }
        return values
    }
}

private struct SupabaseCafeRatingSource: CafeRatingSource {
    let client: SupabaseClient
    var accountID: UUID? { client.auth.currentUser?.id }

    func page(cafeIDs: Set<UUID>, after: UUID?, limit: Int, viewerID: UUID) async throws -> [CafeRatingService.Post] {
        let request = client.from("visits")
            .select("id,cafe_id,visibility,upload_state,context_type,cafe_session_id,cafe_session_role")
            .in("cafe_id", values: cafeIDs.map(\.uuidString))
            .in("visibility", values: ["friends", "everyone"])
            .eq("upload_state", value: "complete")
            .or("context_type.ilike.cafe,context_type.is.null")
        if let after { _ = request.gt("id", value: after.uuidString) }
        return try await request.order("id", ascending: true).limit(limit)
            .setHeader(name: "x-mugshot-account-id", value: viewerID.uuidString.lowercased())
            .execute().value
    }

    // V1 has no independent cafe score or owner opt-out flag. A missing or
    // failed V2 read must not degrade to the older combined rating.
    func scores(visitIDs: [UUID], viewerID: UUID) async throws -> [CafeRatingService.Reflection] {
        try await client.rpc("get_visit_v3_feed_projections_v2", params: ["p_visit_ids": visitIDs])
            .select("visit_id,context_score,share_context_rating")
            .setHeader(name: "x-mugshot-account-id", value: viewerID.uuidString.lowercased())
            .execute().value
    }

    func legacy(visitIDs: [UUID], viewerID: UUID) async throws -> [CafeRatingService.Pulse] {
        try await client.from("cafe_experience_public_projections")
            .select("session_id,primary_visit_id,cafe_id,includes_cafe_rating,cafe_rating")
            .in("primary_visit_id", values: visitIDs.map(\.uuidString))
            .eq("includes_cafe_rating", value: true)
            .setHeader(name: "x-mugshot-account-id", value: viewerID.uuidString.lowercased())
            .execute().value
    }
}
