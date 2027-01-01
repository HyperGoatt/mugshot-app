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
            var place = SocialCafe(name: cafe.name, city: cafe.city, area: cafe.area, tip: cafe.tip)
            let citations = cafe.refs.map { evidence[$0 - 1] }.filter { $0.kind != "description" }
            if !place.permitsDirectoryLookup(citations: citations, post: evidence, single: cafes.count == 1) {
                place.requiresLocationConfirmation = true
                place.directoryChecked = true
                result.incomplete = true
            }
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

private extension SocialCafe {
    /// Keep the creator's locality as an independent constraint. An exact
    /// city + region hashtag can corroborate a single stop, never name it.
    func permitsDirectoryLookup(citations: [SocialReadingInput], post: [SocialReadingInput], single: Bool) -> Bool {
        let primary = citations.map { " " + $0.text.placeWords + " " }
        func mentions(_ label: String) -> Bool {
            let words = label.placeWords
            return !words.isEmpty && primary.contains { $0.contains(" " + words + " ") }
        }
        guard area.isEmpty || mentions(area) else { return false }
        let town = sheetTown
        let local = mentions(city) || mentions(directoryTown)
        let taggedTown: Bool = {
            guard single, let region = town.region, !town.name.isEmpty else { return false }
            let key = town.name.placeWords.replacingOccurrences(of: " ", with: "") + region.lowercased()
            return post.contains { item in
                guard item.kind == "caption" else { return false }
                return item.text.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "#" }).contains {
                    $0.first == "#" && String($0.dropFirst()).placeWords == key
                }
            }
        }()
        guard city.isEmpty || local || taggedTown else { return false }
        if mentions(name) { return true }
        guard single, !town.name.isEmpty, SocialCafeTag.localityLabel(town.name) != nil,
              SocialCafeTag.businessLabel(name, corroborated: true) != nil,
              !SocialCafeTag.hasPrivateAddress(post.map(\.text).joined(separator: "\n"), evidence: [])
        else { return false }
        if shorterCafeNames.contains(where: mentions) { return true }
        // The reader can see a storefront in a cited frame that local OCR
        // missed. Only send a named coffee business with a corroborated town.
        // A model suggestion can never select the Maps result.
        return SocialCafeTag.isShopName(name) && !shorterCafeNames.isEmpty &&
            citations.contains { ($0.kind == "frame" || $0.kind == "slide") && $0.jpeg?.isEmpty == false }
    }
}

extension SocialFindings {
    /// A remote proposal never owns a Maps ID or replaces a native quantity,
    /// manual choice, recipe ID or resolved batch. Attach review requirements
    /// to the affected draft so other verified discoveries can still file.
    func reconciling(_ suggestions: SocialFindings) -> Self {
        var output = self
        for proposal in suggestions.cafes {
            guard let query = proposal.directoryQuery, !query.isEmpty else { continue }
            let sameName = output.cafes.indices.filter {
                output.cafes[$0].name.placeWords == proposal.name.placeWords
            }
            let compatible = sameName.filter { i in
                let local = output.cafes[i]
                let proposed = proposal.sheetTown
                let region = local.tag?.regionCode ?? local.sheetTown.region
                if let region, let other = proposed.region, region != other { return false }
                let sameTown = local.city.townKey == proposal.city.townKey ||
                    (local.sheetTown.name.townKey == proposed.name.townKey && region != nil)
                return (proposal.city.isEmpty || local.city.isEmpty || sameTown) &&
                    (proposal.area.isEmpty || local.area.isEmpty || local.area.townKey == proposal.area.townKey)
            }
            if !compatible.isEmpty {
                // A model can add a tip to a single identified storefront.
                // Keep the local row, tag, address constraints and approval.
                if compatible.count == 1, let i = compatible.first,
                   output.cafes[i].tag != nil, output.cafes[i].tip.isEmpty,
                   !output.cafes[i].confirmedManually, !proposal.city.isEmpty,
                   output.cafes[i].sheetTown.name.townKey == proposal.sheetTown.name.townKey {
                    output.cafes[i].tip = proposal.tip
                }
                continue
            }
            // Two descriptions might be separate stops or a disagreement.
            // Do not choose which branch to save from a model response.
            for i in sameName where proposal.directoryChecked != true && !output.cafes[i].confirmedManually {
                output.cafes[i].selectedID = nil
                output.cafes[i].requiresLocationConfirmation = true
            }
            guard output.cafes.count < 24 else { output.incomplete = true; continue }
            var pending = SocialCafe(name: proposal.name, city: proposal.city, area: proposal.area, tip: proposal.tip)
            pending.requiresLocationConfirmation = true
            pending.directoryChecked = proposal.directoryChecked
            output.cafes.append(pending)
        }
        for var draft in suggestions.recipes {
            let key = draft.drink.name.ingredientKey
            guard !key.isEmpty else { continue }
            // Keep an alternate version of a required batch attached to
            // its parent drink for review. It must not file independently.
            var alreadyLinked = false
            for i in output.recipes.indices where output.recipes[i].source == draft.source {
                let batches = output.recipes[i].components.filter { $0.name.ingredientKey == key }
                guard !batches.isEmpty else { continue }
                alreadyLinked = true
                if batches.contains(where: { !Self.sameMethod($0, draft.drink) }) {
                    output.recipes[i].warn("Check the homemade components against the original post.")
                    if output.captionRecipe == output.recipes[i].id { output.captionRecipe = nil }
                }
            }
            if alreadyLinked { continue }
            if let i = output.recipes.firstIndex(where: { $0.drink.name.ingredientKey == key }) {
                guard draft.source == output.recipes[i].source else { continue }
                let original = output.recipes[i]
                if original.asComponent == draft.asComponent, Self.sameMethod(original.drink, draft.drink),
                   original.components.count == draft.components.count,
                   zip(original.components, draft.components).allSatisfy({ Self.sameMethod($0, $1) }) { continue }
                var checked = original
                // A required batch can be missing from an otherwise complete
                // serving. Link only to an existing, unbound dose by name.
                for batch in draft.selected where checked.components.count < 8 {
                    let positions = checked.drink.items.indices.filter {
                        checked.drink.items[$0].name.ingredientKey == batch.name.ingredientKey
                    }
                    guard !checked.components.contains(where: { $0.name.ingredientKey == batch.name.ingredientKey }),
                          positions.count == 1, let position = positions.first,
                          checked.drink.items[position].componentID == nil,
                          checked.drink.items[position].savedVersionID == nil else { continue }
                    RecipeReader.link(batch, to: &checked)
                }
                if checked.drink.steps.isEmpty { checked.drink.steps = draft.drink.steps }
                checked.warn("Check the amounts and instructions against the original post.")
                output.recipes[i] = checked
                if output.captionRecipe == checked.id { output.captionRecipe = nil }
                continue
            }
            guard output.recipes.count < 8 else { output.incomplete = true; continue }
            draft.warn("Check the ingredients and steps from this post.")
            if let credit = output.credit { draft.creator = credit.handle }
            output.recipes.append(draft)
        }
        if output.recipes.count > 1 {
            for index in output.recipes.indices { output.recipes[index].multipleFromPost = true }
            output.captionRecipe = nil
        }
        return output
    }

    /// Ignore casing, optional empty lists and sentence punctuation while
    /// preserving ingredient order, precise quantities and method details.
    private static func sameMethod(_ local: RecipePart, _ proposal: RecipePart) -> Bool {
        func words(_ text: String) -> String {
            text.lowercased().recipeTrim.trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
        }
        return local.name.ingredientKey == proposal.name.ingredientKey &&
            local.items.count == proposal.items.count && zip(local.items, proposal.items).allSatisfy { a, b in
                a.name.ingredientKey == b.name.ingredientKey && a.amount == b.amount && words(a.unit) == words(b.unit)
            } && local.steps.map(words) == proposal.steps.map(words) && words(local.yield) == words(proposal.yield) &&
            (local.alternatives ?? []).map(words) == (proposal.alternatives ?? []).map(words) &&
            (local.tools ?? []).map(words) == (proposal.tools ?? []).map(words)
    }
}
#endif
