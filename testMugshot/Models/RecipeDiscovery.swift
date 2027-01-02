import Foundation

/// Saved and Add show the same plan. A later save must remain discoverable
/// without replacing that plan or duplicating either item in the photo strip.
struct RecipeFrontPage {
    let planned: HomeRecipeRecord?
    let latest: HomeRecipeRecord?
    let recent: [HomeRecipeRecord]
    let canChoose: Bool

    init(_ workspace: HomeRecipeWorkspace, fromAdd: Bool) {
        let items = workspace.libraryItems.filter { $0.reference != nil }
        let plan = items.first { !$0.isComponent && $0.id == workspace.library.nextUp }
        let lead = !fromAdd && plan != nil && items.first?.id != plan?.id ? items.first : nil
        planned = plan
        latest = lead
        recent = items.filter { $0.id != plan?.id && $0.id != lead?.id }
        canChoose = items.contains { !$0.isComponent }
    }
}

enum RecipeShelfFilter: String, CaseIterable, Identifiable {
    case all = "All", untried = "To try", favorites = "Favorites", friends = "From friends"
    case mine = "Mine", components = "Homemade", imported = "Imported", hot = "Hot", iced = "Iced"
    case improve = "With a tweak", highest = "Top rated", recent = "Recently made"
    case quick = "5 min or less", coffee = "Coffee", matcha = "Matcha"
    var id: Self { self }
}

extension HomeRecipeContent {
    var shelfCredit: String {
        let host = URL(string: sourceURL)?.host?.lowercased() ?? ""
        let site: String
        if host == "tiktok.com" || host.hasSuffix(".tiktok.com") { site = "TikTok" }
        else if host == "instagram.com" || host.hasSuffix(".instagram.com") { site = "Instagram" }
        else { site = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
        let text = [creatorCredit.recipeTrim, site].filter { !$0.isEmpty }.joined(separator: " · ")
        if !text.isEmpty { return text }
        if sourceVersionID != nil { return "From friends" }
        return sourceURL.isEmpty ? "My recipe" : "Saved recipe"
    }

    /// Only use an explicit preparation duration, never the length of a single
    /// timed extraction, preinfusion or steep as a proxy for a whole drink.
    var shelfMinutes: Double? {
        let names: Set<String> = ["prep time", "preparation time", "prep time (min)", "total time"]
        for field in fields where field.isVisible &&
            (field.stableKey == "mugshot.prep.minutes" || names.contains(field.label.ingredientKey)) {
            let value = field.value.ingredientKey
            let parts = value.split(separator: " ")
            guard let first = parts.first, let n = Double(first.replacingOccurrences(of: ",", with: ".")), n.isFinite, n > 0 else { continue }
            if parts.count == 2, ["min", "mins", "minute", "minutes"].contains(String(parts[1])) { return n }
            if parts.count == 1, field.stableKey == "mugshot.prep.minutes" || field.label.ingredientKey == "prep time (min)" { return n }
        }
        return nil
    }

    var shelfCaption: String {
        if let minutes = shelfMinutes { return "\(Self.number(minutes)) min · \(shelfCredit)" }
        return shelfCredit
    }
}

/// A read-only projection of one owner's library. It never modifies a recipe or
/// tracks quantities at home. Rebuild it when the owner or saved records change.
struct RecipeDiscoveryIndex {
    struct Suggestion: Identifiable {
        let recipe: HomeRecipeRecord
        var id: UUID { recipe.id }
        var exact = 0
        var missing = [String]()
        var via = [String]()
        var swaps = [String]()

        var summary: String {
            var detail = via.map { "Via \($0)" }
            if exact > 0 { detail.append("\(exact) exact") }
            if !missing.isEmpty { detail.append("Check " + missing.joined(separator: ", ")) }
            else if swaps.isEmpty { detail.append("No other items listed") }
            return (detail + swaps).joined(separator: " · ")
        }
    }

    private let items: [HomeRecipeRecord]
    private let favorites: Set<UUID>
    private let ingredients: RecipeIngredientIndex
    private let latest: [UUID: HomeAttemptRecord]
    private let best: [UUID: Double]
    private let searchable: [UUID: String]
    let options: [String]

    init(_ workspace: HomeRecipeWorkspace) {
        let items = workspace.libraryItems.filter { $0.reference != nil }
        self.items = items
        favorites = workspace.library.favorites
        var latest = [UUID: HomeAttemptRecord](), best = [UUID: Double]()
        for attempt in workspace.attempts {
            guard attempt.savedAt != nil, let id = attempt.recipe?.recipeID else { continue }
            if let prior = latest[id] {
                if (attempt.createdAt, attempt.id.uuidString) > (prior.createdAt, prior.id.uuidString) {
                    latest[id] = attempt
                }
            } else { latest[id] = attempt }
            if let score = attempt.resolvedRating, score > (best[id] ?? 0) { best[id] = score }
        }
        self.latest = latest
        self.best = best
        let index = RecipeIngredientIndex(workspace)
        ingredients = index
        var labels = [String: String]()
        for label in index.ingredients where !Self.omitted.contains(label.ingredientKey) {
            labels[label.ingredientKey] = label
        }
        if labels["milk"] != nil { labels["oat milk"] = labels["oat milk"] ?? "Oat milk" }
        if labels["strawberry syrup"] != nil { labels["strawberries"] = labels["strawberries"] ?? "Strawberries" }
        options = labels.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var text = [UUID: String]()
        for item in items {
            guard let cup = item.current?.content else { continue }
            let equipment = cup.fields.filter { $0.isVisible && $0.stableKey == "mugshot.equipment" }.map(\.value)
            text[item.id] = ([cup.searchText, cup.shelfCredit, cup.notes] + equipment).joined(separator: " ").ingredientKey
        }
        searchable = text
    }

    func results(_ query: String, filter: RecipeShelfFilter) -> [HomeRecipeRecord] {
        let tokens = query.ingredientKey.split(separator: " ").map(String.init)
        let results = items.filter { item in
            guard let cup = item.current?.content, matches(item, cup: cup, filter: filter) else { return false }
            return tokens.allSatisfy { token in
                searchable[item.id]?.contains(token) == true || ingredients.matches(token, in: item.id)
            }
        }
        switch filter {
        case .highest: return results.sorted { (best[$0.id] ?? 0) > (best[$1.id] ?? 0) }
        case .recent: return results.sorted { (latest[$0.id]?.createdAt ?? .distantPast) > (latest[$1.id]?.createdAt ?? .distantPast) }
        default: return results
        }
    }

    func caption(_ item: HomeRecipeRecord, query: String, filter: RecipeShelfFilter) -> String {
        if let via = ingredients.via(query, in: item.id) { return "Via \(via)" }
        if filter == .highest, let score = best[item.id] { return "Best · " + score.formatted(.number.precision(.fractionLength(1))) }
        if filter == .recent, let date = latest[item.id]?.createdAt { return date.formatted(date: .abbreviated, time: .omitted) }
        return item.current?.content.shelfCaption ?? ""
    }

    private func matches(_ item: HomeRecipeRecord, cup: HomeRecipeContent, filter: RecipeShelfFilter) -> Bool {
        switch filter {
        case .all: return true
        case .favorites: return favorites.contains(item.id)
        case .untried: return !item.isComponent && latest[item.id] == nil && item.lastUsedAt == nil
        case .recent: return latest[item.id] != nil
        case .highest: return best[item.id] != nil
        case .mine: return cup.sourceVersionID == nil && cup.sourceURL.isEmpty && cup.creatorCredit.isEmpty
        case .friends: return cup.sourceVersionID != nil
        case .components: return item.isComponent
        case .imported: return !cup.sourceURL.isEmpty && cup.sourceVersionID == nil
        case .improve: return latest[item.id]?.makeAgain == .withATweak
        case .quick: return cup.shelfMinutes.map { $0 <= 5 } ?? false
        case .iced, .hot:
            guard !item.isComponent else { return false }
            let tags = Set(cup.tags.map(\.ingredientKey))
            if tags.contains("hot") || tags.contains("iced") { return tags.contains(filter.rawValue.ingredientKey) }
            let words = Set(cup.name.ingredientKey.split(separator: " ").map(String.init))
            let cold = !words.isDisjoint(with: ["iced", "ice", "frozen", "cold"]) ||
                [.icedTea, .coldBrew, .coldBrewTea, .blendedFrozen, .flashBrew].contains(cup.method) ||
                cup.ingredients.contains { ["ice", "ice cubes"].contains($0.name.ingredientKey) }
            if filter == .iced { return cold }
            return !cold && (words.contains("hot") || words.contains("warm") ||
                [.coffee, .tea, .hojicha, .matcha].contains(cup.method.family))
        case .coffee, .matcha:
            guard !item.isComponent else { return false }
            let tags = Set(cup.tags.map(\.ingredientKey))
            if !tags.isDisjoint(with: ["coffee", "matcha", "tea", "chocolate", "other"]) {
                return tags.contains(filter.rawValue.ingredientKey)
            }
            if filter == .coffee { return cup.method.family == .coffee || cup.name.ingredientKey.contains("coffee") }
            return cup.method.family == .matcha || cup.name.ingredientKey.contains("matcha")
        }
    }

    private static let omitted: Set<String> = ["water", "ice", "ice cubes"]

    func suggestions(_ selection: Set<String>) -> [Suggestion] {
        guard !selection.isEmpty else { return [] }
        let keys = Set(selection.map(\.ingredientKey))
        var results = [Suggestion]()
        for item in items {
            guard let content = item.current?.content else { continue }
            var result = Suggestion(recipe: item), checked = Set<String>()
            for row in content.ingredients {
                let key = row.name.ingredientKey
                guard !key.isEmpty, !Self.omitted.contains(key), checked.insert(key).inserted else { continue }
                if keys.contains(key) { result.exact += 1 }
                else if key == "milk" && keys.contains("oat milk") { result.swaps.append("Try oat milk") }
                else if key == "strawberry syrup" && keys.contains("strawberries") { result.swaps.append("Try fresh strawberries") }
                else { result.missing.append(row.name) }
            }
            let links = selection.compactMap { ingredients.via($0, in: item.id) }
            result.via = Set(links).sorted()
            if result.exact > 0 || !result.swaps.isEmpty || !result.via.isEmpty { results.append(result) }
        }
        return results.sorted { a, b in
            if a.recipe.isComponent != b.recipe.isComponent { return !a.recipe.isComponent }
            if a.exact != b.exact { return a.exact > b.exact }
            return a.missing.count < b.missing.count
        }
    }
}
