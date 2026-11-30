import Foundation

struct MugsyOccasionCatalog: Decodable {
    struct Occasion: Decodable, Identifiable {
        struct Rule: Decodable { let kind: String; let month: Int; let day: Int?; let weekday: Int?; let ordinal: Int? }
        let id: String
        let label: String
        let audience: String
        let regions: [String]
        let rule: Rule
    }
    let version: Int
    let occasions: [Occasion]

    static func load(bundle: Bundle = .main) -> Self? {
        guard let url = bundle.url(forResource: "mugsy-occasions-v1", withExtension: "json"),
              let data = try? Data(contentsOf: url), let value = try? JSONDecoder().decode(Self.self, from: data),
              value.version == 1, Set(value.occasions.map(\.id)).count == value.occasions.count else { return nil }
        return value
    }

    /// Explicit Gregorian date/region input. A timezone never implies a country.
    func matching(date: Date, regionCode: String?, timeZone: TimeZone = TimeZone(secondsFromGMT: 0)!) -> [Occasion] {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.month, .day, .weekday], from: date)
        guard let month = parts.month, let day = parts.day, let weekday = parts.weekday else { return [] }
        let isoWeekday = ((weekday + 5) % 7) + 1
        return occasions.filter { occasion in
            guard occasion.audience == "global" || (occasion.audience == "region" && regionCode.map { occasion.regions.contains($0.uppercased()) } == true),
                  occasion.rule.month == month else { return false }
            switch occasion.rule.kind {
            case "fixed": return occasion.rule.day == day
            case "nth_weekday": return occasion.rule.weekday == isoWeekday && occasion.rule.ordinal == ((day - 1) / 7 + 1)
            default: return false
            }
        }
    }
}
