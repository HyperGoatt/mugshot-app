#if DEBUG
import Foundation

/// A model may suggest facts. Only this app supplies record IDs, ownership,
/// creator credit, Maps choices and the link back to the user's post.
struct SocialReading: Decodable, Sendable {
    struct Cafe: Decodable, Sendable {
        let name, city, area, tip: String
        let refs: [Int]
    }

    struct Ingredient: Decodable, Sendable, Equatable {
        let name, quantity: String
        let ref: Int
    }

    struct Part: Decodable, Sendable, Equatable {
        let name, yield: String
        let ingredients: [Ingredient]
        let steps: [String]
        let alternatives, tools: [String]?
        let components: [Part]?
        let refs: [Int]?
    }

    let cafes: [Cafe]
    let recipes: [Part]
    let partial: Bool

    func findings(source: String, evidence: [SocialReadingInput]) throws -> SocialFindings {
        guard cafes.count <= 24, recipes.count <= 8, (1...24).contains(evidence.count) else {
            throw RecipeImportError.unreadable
        }
        func cited(_ ids: [Int]) throws -> String {
            guard !ids.isEmpty, ids.allSatisfy({ (1...evidence.count).contains($0) }) else {
                throw RecipeImportError.unreadable
            }
            return ids.map { evidence[$0 - 1].text }.joined(separator: "\n").ingredientKey
        }
        var result = SocialFindings(incomplete: partial)
        for cafe in cafes {
            let text = try cited(cafe.refs)
            let labels = [cafe.name, cafe.city, cafe.area, cafe.tip]
            guard !cafe.name.recipeTrim.isEmpty, labels.allSatisfy(Self.safe) else {
                throw RecipeImportError.unreadable
            }
            if !labels.allSatisfy({ $0.isEmpty || text.contains($0.ingredientKey) }) {
                result.incomplete = true
            }
            let place = SocialCafe(name: cafe.name, city: cafe.city, area: cafe.area, tip: cafe.tip)
            if !result.cafes.contains(where: { $0.query.ingredientKey == place.query.ingredientKey }) {
                result.cafes.append(place)
            }
        }
        var batches = [(Part, RecipePart)]()
        for recipe in recipes {
            let ids = recipe.refs ?? []
            let context = try cited(ids)
            var verified = !partial
            func convert(_ part: Part) throws -> RecipePart {
                let details = [part.name, part.yield] + part.steps + (part.alternatives ?? []) + (part.tools ?? [])
                guard !part.name.recipeTrim.isEmpty, (1...32).contains(part.ingredients.count),
                      (1...24).contains(part.steps.count), details.allSatisfy(Self.safe) else {
                    throw RecipeImportError.unreadable
                }
                if !details.allSatisfy({ $0.isEmpty || context.contains($0.ingredientKey) }) { verified = false }
                var items = [RecipePortion]()
                for line in part.ingredients {
                    guard ids.contains(line.ref), !line.name.recipeTrim.isEmpty, Self.safe(line.name),
                          Self.safe(line.quantity) else { throw RecipeImportError.unreadable }
                    let raw = (line.quantity + " " + line.name).recipeTrim
                    var portion = RecipePortion.parse(raw)
                    if line.quantity.isEmpty || portion.amount == nil ||
                        portion.name.ingredientKey != line.name.ingredientKey {
                        // Preserve an unfamiliar unit verbatim. Never guess a conversion.
                        portion = RecipePortion(name: line.name, unit: line.quantity)
                        verified = false
                    }
                    let lines = evidence[line.ref - 1].text.split(whereSeparator: \.isNewline)
                    if !lines.contains(where: { String($0).ingredientKey == raw.ingredientKey }) { verified = false }
                    if items.contains(where: { $0.name.ingredientKey == portion.name.ingredientKey }) {
                        verified = false
                    }
                    items.append(portion)
                }
                return RecipePart(name: part.name, items: items, steps: part.steps, yield: part.yield,
                                  alternatives: part.alternatives, tools: part.tools)
            }
            var draft = RecipeImport(source: SocialPostLink(source)?.url.absoluteString ?? "")
            draft.creator = URL(string: draft.source)?.pathComponents.first(where: { $0.hasPrefix("@") }) ?? ""
            draft.drink = try convert(recipe)
            draft.asComponent = recipe.name.recipeContains(#"\b(syrup|foam|mix|sauce|concentrate|cream|topping)$"#)
            guard (recipe.components?.count ?? 0) <= 8 else { throw RecipeImportError.unreadable }
            for component in recipe.components ?? [] {
                guard component.components == nil else { throw RecipeImportError.unreadable }
                let part = try convert(component)
                let batch = batches.first(where: { $0.0 == component })?.1 ?? part
                if part.id == batch.id { batches.append((component, part)) }
                if !draft.drink.items.contains(where: { $0.name.ingredientKey == batch.name.ingredientKey }) {
                    verified = false
                }
                RecipeReader.link(batch, to: &draft)
            }
            draft.multipleFromPost = recipes.count > 1 ? true : nil
            if !verified { draft.warn("Check the amounts and instructions from the video.") }
            result.recipes.append(draft)
        }
        return result
    }

    private static func safe(_ text: String) -> Bool {
        text.count <= 400 && !text.recipeContains(#"(?:\w+://|www\.|@|[\p{Cc}])"#)
    }
}
#endif
