import SwiftUI

/// A card shows the recorded scores independently. A missing cafe rating
/// must not be inferred from a rounded Mugshot score or a cafe's average.
struct SipCardRatings: Equatable {
    let sip: Double
    let cafe: Double?

    init(visit: Visit) {
        let reflection = visit.v3Reflection.flatMap { $0.visitID == visit.id ? $0 : nil }
        sip = reflection?.sipScore ?? visit.overallScore
        cafe = visit.context == .cafe ? reflection?.contextScore : nil
    }

    init(entry: JournalEntryProjection) {
        self.init(summary: entry.summary, cafeScore: entry.cafeRating)
    }

    init(summary: RemoteVisitSummary, cafeScore: Double? = nil) {
        sip = summary.visit.overallScore
        cafe = summary.visit.journalContext == .cafe ? cafeScore : nil
    }
}

/// Feed's bulk projection includes only the combined score. Resolve the
/// optional independent rating for on-screen cafe posts, without loading
/// journal text or sharing data between accounts.
struct SipCardRatingsView<Content: View>: View {
    let summary: RemoteVisitSummary
    @ViewBuilder let content: (SipCardRatings) -> Content
    @EnvironmentObject private var auth: AppAuthModel
    @Environment(\.isMugshotTabActive) private var active
    @State private var loaded: (key: Request, score: Double?)?

    private struct Request: Equatable {
        let viewer: UUID
        let visit: UUID
        let sip: Double
        let combined: Double
    }

    private var request: Request? {
        guard active, summary.visit.journalContext == .cafe,
              let viewer = auth.authenticatedUser?.id,
              let projection = summary.v3FeedProjection,
              projection.visitID == summary.id else { return nil }
        return Request(viewer: viewer, visit: summary.id, sip: summary.visit.overallScore,
                       combined: projection.mugshotScore)
    }

    var body: some View {
        let key = request
        let score = loaded?.key == key ? loaded?.score : nil
        content(SipCardRatings(summary: summary, cafeScore: score))
            .task(id: key) {
                guard let key, let client = try? SupabaseClientProvider.shared.client() else { return }
                do {
                    let rating = try await V3VisitReflectionService(client: client)
                        .fetchVisibleCafeRating(visitID: key.visit)
                    guard !Task.isCancelled, key == request else { return }
                    loaded = (key, rating)
                } catch {
                    // A legacy visit or an offline card still has a valid sip rating.
                    guard !Task.isCancelled, key == request else { return }
                    loaded = nil
                }
            }
    }
}
