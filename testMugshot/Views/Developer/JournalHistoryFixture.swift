#if DEBUG
import Foundation

/// Local projections exercise the actual Journal routes without a session,
/// bookmark writes, remote photos or a dependency on one calendar date.
enum JournalHistoryFixture {
    static func entries(now: Date = .now, calendar: Calendar = .current) -> [JournalEntryProjection] {
        let sample = EditorialProfileFixture.sample
        let profile = sample.projection.profile
        let today = calendar.startOfDay(for: now)
        let yearAgo = calendar.date(byAdding: .year, value: -1, to: today) ?? today
        let previous = calendar.date(byAdding: .month, value: -1, to: today) ?? today
        let bag = UUID(uuidString: "D1000000-0000-4000-8010-000000000023")
        let contexts: [JournalEntryContext] = [.cafe, .home, .cafe, .elsewhere, .cafe, .cafe]
        let names = [
            "Orange blossom cortado", "Hand brew", "Orange blossom cortado",
            "Iced brown sugar and toasted sesame oat cortado", "Cold brew", "Cardamom latte"
        ]
        return contexts.enumerated().map { index, context in
            let sampleSip = sample.sips[index].summary(profile: profile)
            let cafe = context == .cafe ? sampleSip.cafe : nil
            let date = index == 5 ? yearAgo : index == 4 ? previous : today
            let timestamp = date.addingTimeInterval(Double(6 - index) * 60)
            let score = [4.6, 4.4, 4.1, 4.8, 4.0, 4.7][index]
            let visit = SupabaseVisitRow(
                id: sampleSip.id, userId: profile.id, cafeId: cafe?.id,
                drinkType: "Coffee", drinkTypeCustom: nil, drinkSubtype: names[index],
                caption: index == 0 ? "Rain at the window. The orange came through at the end." : "",
                notes: nil, visibility: ["private", "friends", "everyone"][index % 3],
                ratings: ["Taste": score], overallScore: score,
                posterPhotoURL: [0, 2, 5].contains(index) ? sampleSip.visit.posterPhotoURL : nil,
                contextType: context.rawValue,
                locationName: context == .elsewhere ? "On the ferry" : cafe?.name, cityState: cafe?.city,
                brewMethod: context == .home ? "Pour over" : nil,
                createdAt: ISO8601DateFormatter().string(from: timestamp),
                brewDetails: context == .home ? BrewDetails(beans: "Ferry blend") : nil,
                homeCoffeeBagID: context == .home ? bag : nil
            )
            return JournalEntryProjection(
                summary: RemoteVisitSummary(visit: visit, cafe: cafe, author: profile),
                privateNote: index == 0 ? "Window seat by the bookshelf" : nil,
                isBookmarked: index == 1,
                drinkAnalysis: index == 0 ? JournalDrinkAnalysis(
                    visitID: visit.id, processingStatus: "complete", preparation: "Cortado",
                    caffeineModifier: nil, estimatedCaffeineMilligrams: 80,
                    caffeineCalculationBasis: "Traditional preparation average",
                    caffeineCoverage: "estimated", caffeineReferenceVersion: "traditional-averages-1",
                    parserVersion: "local-1", confidence: 0.9
                ) : nil
            )
        }
    }
}
#endif
