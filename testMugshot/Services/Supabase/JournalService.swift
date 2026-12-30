import Foundation
import Supabase

final class JournalService {
    private let client: SupabaseClient
    private let visitService: VisitService

    init(client: SupabaseClient) {
        self.client = client
        self.visitService = VisitService(client: client)
    }

    func fetchEntries(userID: UUID, limit: Int = 500) async throws -> [JournalEntryProjection] {
        async let summariesRequest = visitService.fetchRecentVisits(
            userId: userID,
            limit: limit,
            includeSocialState: false
        )
        async let notesRequest: [JournalPrivateNoteRow] = client
            .from("visit_private_notes")
            .select("visit_id, note")
            .eq("user_id", value: userID.uuidString)
            .execute()
            .value
        async let bookmarksRequest: [JournalBookmarkRow] = client
            .from("visit_bookmarks")
            .select("visit_id")
            .eq("user_id", value: userID.uuidString)
            .execute()
            .value
        async let analysesRequest: [JournalDrinkAnalysis] = client
            .from("visit_drink_analyses")
            .select("visit_id,processing_status,preparation,caffeine_modifier,estimated_caffeine_mg,caffeine_calculation_basis,caffeine_coverage,caffeine_reference_version,parser_version,confidence")
            .eq("user_id", value: userID.uuidString)
            .execute()
            .value
        async let ownerBrewRequest = visitService.fetchOwnerBrewDetails(limit: limit)

        let (summaries, notes, bookmarks, analyses, ownerBrews) = try await (
            summariesRequest,
            notesRequest,
            bookmarksRequest,
            analysesRequest,
            ownerBrewRequest
        )
        let reflections = try await ownerReflections(
            userID: userID, visits: summaries.filter { $0.visit.userId == userID }.map(\.id)
        )
        let notesByVisit = Dictionary(uniqueKeysWithValues: notes.map { ($0.visitID, $0.note) })
        let bookmarkedIDs = Set(bookmarks.map(\.visitID))
        let analysesByVisit = Dictionary(uniqueKeysWithValues: analyses.map { ($0.visitID, $0) })
        let ownerBrewsByVisit = Dictionary(uniqueKeysWithValues: ownerBrews.map { ($0.id, $0) })
        return summaries.map { summary in
            let enrichedSummary = summary.attachingOwnerBrewDetails(
                ownerBrewsByVisit[summary.id]
            )
            return JournalEntryProjection(
                summary: enrichedSummary,
                privateNote: notesByVisit[summary.id],
                isBookmarked: bookmarkedIDs.contains(summary.id),
                drinkAnalysis: analysesByVisit[summary.id],
                reflection: reflections[summary.id]
            )
        }
    }

    /// Owner-only RLS plus an explicit account and visit scope. A missing
    /// projection on an older server must not hide the entire Journal.
    private func ownerReflections(userID: UUID, visits: [UUID]) async throws -> [UUID: JournalReflectionFields] {
        var result: [UUID: JournalReflectionFields] = [:]
        for batch in VisitService.v3ProjectionBatches(visitIDs: visits) {
            try Task.checkCancellation()
            do {
                let rows: [JournalReflectionFields] = try await client
                    .from("visit_v3_reflections")
                    .select("visit_id,user_id,context_score,sip_raw_note,context_raw_note")
                    .eq("user_id", value: userID.uuidString)
                    .in("visit_id", values: batch.map(\.uuidString))
                    .execute()
                    .value
                for row in rows where row.userID == userID && batch.contains(row.visitID) {
                    result[row.visitID] = row
                }
            } catch {
                try Task.checkCancellation()
                break
            }
        }
        return result
    }

    func setBookmarked(_ bookmarked: Bool, visitID: UUID, userID: UUID) async throws {
        if bookmarked {
            try await client
                .from("visit_bookmarks")
                .insert(JournalBookmarkInsert(userID: userID, visitID: visitID))
                .execute()
        } else {
            try await client
                .from("visit_bookmarks")
                .delete()
                .eq("user_id", value: userID.uuidString)
                .eq("visit_id", value: visitID.uuidString)
                .execute()
        }
    }

    func fetchPeopleCounts(
        startAt: Date,
        endAt: Date,
        limit: Int = 3
    ) async throws -> [JournalPeopleCount] {
        try await client.rpc(
            "get_journal_people_counts_v1",
            params: JournalPeopleCountParameters(
                startAt: startAt.ISO8601Format(),
                endAt: endAt.ISO8601Format(),
                limit: min(max(limit, 1), 25)
            )
        ).execute().value
    }
}

private extension RemoteVisitSummary {
    func attachingOwnerBrewDetails(_ ownerBrew: OwnerVisitBrewRow?) -> RemoteVisitSummary {
        guard let ownerBrew else { return self }
        let enrichedVisit = visit.attachingOwnerBrewDetails(
            brewMethod: ownerBrew.brewMethod,
            equipment: ownerBrew.equipment,
            brewDetails: ownerBrew.brewDetails
        )
        return RemoteVisitSummary(
            visit: enrichedVisit,
            cafe: cafe,
            author: author,
            socialState: socialState,
            rankingScore: rankingScore,
            recommendationReason: recommendationReason,
            recommendationReasonType: recommendationReasonType,
            sessionSipCount: sessionSipCount,
            cafePulseProjection: cafePulseProjection,
            v3FeedProjection: v3FeedProjection,
            photoURLs: photoURLs
        )
    }
}

private struct JournalPeopleCountParameters: Encodable {
    let startAt: String
    let endAt: String
    let limit: Int

    enum CodingKeys: String, CodingKey {
        case startAt = "p_start_at"
        case endAt = "p_end_at"
        case limit = "p_limit"
    }
}

private struct JournalBookmarkInsert: Encodable {
    let userID: UUID
    let visitID: UUID

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case visitID = "visit_id"
    }
}
