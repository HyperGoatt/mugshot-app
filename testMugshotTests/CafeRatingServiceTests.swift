import Foundation
import Testing
@testable import testMugshot

private final class RatingSource: CafeRatingSource {
    var accountID: UUID? = UUID()
    var posts: [CafeRatingService.Post] = []
    var reflections: [CafeRatingService.Reflection] = []
    var pulses: [CafeRatingService.Pulse] = []
    var requested: [[UUID]] = []
    var legacyRequested: [[UUID]] = []
    var failOnPage: Int?
    var switchAccount = false
    var repeatPage = false

    enum Failure: Error { case unavailable }

    func page(cafeIDs: Set<UUID>, after: UUID?, limit: Int, viewerID: UUID) async throws -> [CafeRatingService.Post] {
        if failOnPage == requested.count + 1 { throw Failure.unavailable }
        return Array(posts.filter { post in
            repeatPage || (after.map { $0.uuidString < post.id.uuidString } ?? true)
        }.prefix(limit))
    }

    func scores(visitIDs: [UUID], viewerID: UUID) async throws -> [CafeRatingService.Reflection] {
        requested.append(visitIDs)
        if switchAccount { accountID = UUID() }
        return reflections.filter { visitIDs.contains($0.visit_id) }
    }

    func legacy(visitIDs: [UUID], viewerID: UUID) async throws -> [CafeRatingService.Pulse] {
        legacyRequested.append(visitIDs)
        return pulses
    }
}

struct CafeRatingServiceTests {
    private let cafe = UUID()
    private let secondID = UUID()

    private func post(
        _ id: UUID, at cafeID: UUID? = nil, visibility: String = "everyone",
        status: String = "complete", context: String? = "Cafe", session: UUID? = nil, primary: Bool = true
    ) -> CafeRatingService.Post {
        .init(id: id, cafe_id: cafeID ?? cafe, visibility: visibility, upload_state: status,
              context_type: context, cafe_session_id: session,
              cafe_session_role: session == nil ? nil : (primary ? "primary" : "secondary"))
    }

    private func load(_ source: RatingSource) async throws -> VisibleCafeRating? {
        let viewer = try #require(source.accountID)
        source.posts.sort { $0.id.uuidString < $1.id.uuidString }
        return try await CafeRatingService(source: source)
            .fetchVisibleRating(cafeIDs: [cafe, secondID], viewerID: viewer)
    }

    @Test func sharedCafeScoresOnlyAcrossEquivalentIDs() async throws {
        let source = RatingSource()
        let first = UUID(), second = UUID(), hidden = UUID(), unrated = UUID(), invalid = UUID()
        source.posts = [
            post(first, visibility: "friends"), post(second, at: secondID, context: nil),
            post(hidden), post(unrated), post(invalid),
            post(UUID(), visibility: "private"), post(UUID(), status: "uploading"),
            post(UUID(), at: UUID()), post(UUID(), context: "Home")
        ]
        source.reflections = [
            .init(visit_id: first, context_score: 4.7, share_context_rating: true),
            .init(visit_id: second, context_score: 4.6, share_context_rating: nil),
            .init(visit_id: hidden, context_score: 5, share_context_rating: false),
            .init(visit_id: unrated, context_score: nil, share_context_rating: nil),
            .init(visit_id: invalid, context_score: 5.1, share_context_rating: nil)
        ]
        let result = try await load(source)
        #expect(result == VisibleCafeRating(average: 4.65, count: 2))
        #expect(Set(source.requested.flatMap { $0 }) == [first, second, hidden, unrated, invalid])
        #expect(source.legacyRequested.isEmpty)
    }

    @Test func noRatingDoesNotSubstituteSipOrBlendedScores() async throws {
        let id = UUID(), source = RatingSource()
        let payload = """
        {"visit_id":"\(id)","sip_score":4.9,"mugshot_score":4.6,"context_score":null}
        """
        source.posts = [post(id)]
        source.reflections = [try JSONDecoder().decode(CafeRatingService.Reflection.self, from: Data(payload.utf8))]
        let result = try await load(source)
        #expect(result == nil)
    }

    @Test func aSessionCountsOnceAndLegacyCannotRestoreAWithheldScore() async throws {
        let source = RatingSource()
        let session = UUID(), primary = UUID(), hidden = UUID(), missing = UUID(), mismatch = UUID()
        source.posts = [
            post(primary, session: session), post(UUID(), session: session, primary: false),
            post(hidden, session: UUID()), post(missing, session: UUID()), post(mismatch, session: UUID())
        ]
        source.reflections = [
            .init(visit_id: hidden, context_score: 4, share_context_rating: false),
            .init(visit_id: missing, context_score: nil, share_context_rating: nil)
        ]
        source.pulses = try source.posts.map {
            let sessionID = try #require($0.cafe_session_id)
            return .init(session_id: $0.id == mismatch ? UUID() : sessionID,
                  primary_visit_id: $0.id, cafe_id: cafe, includes_cafe_rating: true, cafe_rating: 3.5)
        }
        let result = try await load(source)
        #expect(result == VisibleCafeRating(average: 3.5, count: 1))
        #expect(Set(source.legacyRequested.flatMap { $0 }) == [primary, mismatch])
    }

    @Test func duplicateProjectionsCannotInflateTheCount() async {
        let source = RatingSource()
        let id = UUID()
        source.posts = [post(id)]
        source.reflections = Array(repeating: .init(visit_id: id, context_score: 4, share_context_rating: nil), count: 2)
        await #expect(throws: CafeRatingService.InvalidPage.self) { try await load(source) }
    }

    @Test func matchingAccountRequiredBeforeReadingAnyScores() async {
        let source = RatingSource()
        source.posts = [post(UUID())]
        await #expect(throws: CancellationError.self) {
            try await CafeRatingService(source: source).fetchVisibleRating(cafeIDs: [cafe], viewerID: UUID())
        }
        #expect(source.requested.isEmpty)
    }

    @Test func failureOnLatePageDoesNotPublishPartialMeanAndRetryStartsFresh() async throws {
        let source = RatingSource()
        source.posts = (0..<201).map { _ in post(UUID()) }.sorted { $0.id.uuidString < $1.id.uuidString }
        source.reflections = source.posts.enumerated().map { index, post in
            .init(visit_id: post.id, context_score: index == 200 ? 5 : 2, share_context_rating: nil)
        }
        source.failOnPage = 3
        await #expect(throws: RatingSource.Failure.self) { try await load(source) }
        source.failOnPage = nil
        source.requested = []
        let result = try await load(source)
        #expect(result == VisibleCafeRating(average: 405.0 / 201, count: 201))
        #expect(source.requested.map(\.count) == [100, 100, 1])
    }

    @Test func accountChangeAndNonadvancingPageDiscardResults() async {
        let source = RatingSource()
        source.posts = (0..<100).map { _ in post(UUID()) }
        source.switchAccount = true
        await #expect(throws: CancellationError.self) { try await load(source) }
        source.switchAccount = false
        source.repeatPage = true
        await #expect(throws: CafeRatingService.InvalidPage.self) { try await load(source) }
    }
}
