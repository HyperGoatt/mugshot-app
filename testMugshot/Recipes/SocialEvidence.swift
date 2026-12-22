#if DEBUG
import Foundation

struct SocialMapPlace: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var coffeeCategory: Bool

    var valid: Bool {
        !id.recipeTrim.isEmpty && !name.recipeTrim.isEmpty && !address.recipeTrim.isEmpty &&
            id.utf8.count <= 1024 && name.utf8.count <= 512 && address.utf8.count <= 1200 &&
            (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

struct SocialCafe: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var name: String
    var city = ""
    var area = ""
    var tip = ""
    var choices: [SocialMapPlace] = []
    var selectedID: String?
    var confirmedManually = false
    var chosen: SocialMapPlace? { choices.first { $0.id == selectedID && $0.valid } }
    var query: String { [name, area, city].filter { !$0.recipeTrim.isEmpty }.joined(separator: ", ") }

    init(name: String, city: String = "", area: String = "", tip: String = "") {
        self.id = UUID()
        self.name = name
        self.city = city
        self.area = area
        self.tip = tip
    }

    /// Text from a post is only a search clue. A nearby point of interest,
    /// name alone or two matching branches never suffice for a selection.
    mutating func resolve(_ matches: [SocialMapPlace]) {
        var seen: Set<String> = []
        choices = Array(matches.filter { $0.valid && seen.insert($0.id).inserted }.prefix(12))
        confirmedManually = false
        selectedID = nil
        let town = city.placeWords, local = area.placeWords
        guard !town.isEmpty, !local.isEmpty, local != town, !name.placeWords.isEmpty else { return }
        let inTown = choices.filter { place in
            let address = " " + place.address.placeWords + " "
            return place.name.placeWords == name.placeWords && address.contains(" " + town + " ") &&
                address.contains(" " + local + " ")
        }
        if inTown.count == 1, let single = inTown.first, single.coffeeCategory { selectedID = single.id }
    }

    mutating func choose(_ place: SocialMapPlace) {
        guard place.valid else { return }
        if !choices.contains(where: { $0.id == place.id }) { choices = [place] + Array(choices.prefix(11)) }
        selectedID = place.id
        confirmedManually = true
    }
}

private extension String {
    var placeWords: String {
        ingredientKey.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct SocialEvidence: Sendable {
    enum Kind: String, Sendable { case slide, speech, frame }
    let kind: Kind
    /// 1-based slide number, or elapsed whole seconds for speech and frames.
    let position: Int
    let text: String
}

struct SocialFindings: Equatable, Codable, Sendable {
    var recipes: [RecipeImport] = []
    var cafes: [SocialCafe] = []
    var incomplete = false
    var isEmpty: Bool { recipes.isEmpty && cafes.isEmpty }
}

extension RecipeImport {
    var isCompleteForSocialSave: Bool {
        let parts = [drink] + selected
        guard canSave, warnings.isEmpty, parts.allSatisfy({ part in
            !part.name.recipeTrim.isEmpty && part.hasMethod && !part.items.isEmpty &&
                part.items.contains { $0.amount != nil } && part.items.allSatisfy { !$0.name.recipeTrim.isEmpty }
        }) else { return false }
        return selected.allSatisfy { component in
            drink.items.contains { $0.componentID == component.id && $0.amount != nil }
        }
    }
}

/// Conservative extraction for material actually supplied to Mugshot. Never
/// invokes a resolver. A mention or an attractive photo is not a recipe.
enum SocialReader {
    static func read(source: String, caption: String, supplemental: [SocialEvidence] = []) -> SocialFindings {
        let link = SocialPostLink(source)?.url.absoluteString ?? ""
        var findings = SocialFindings()
        var lines: [String] = []
        var context = ""
        var inRoundup = false
        var lastCafe: Int?
        var total = 0
        var seen: Set<String> = []
        var text = [String]()
        let blocks = [caption] + supplemental.prefix(80).map(\.text)
        if supplemental.count > 80 { findings.incomplete = true }
        for block in blocks {
            for sourceLine in block.split(whereSeparator: \.isNewline) {
                let line = String(sourceLine).recipeTrim
                if line.isEmpty { continue }
                if line.utf8.count > 900 || text.count >= 200 || total + line.utf8.count > RecipeReader.limit {
                    findings.incomplete = true
                    continue
                }
                // Drop only repeated lines across evidence sources. Repeated
                // ingredients inside a drink and its own batch are meaningful.
                if seen.contains(line.ingredientKey) { continue }
                total += line.utf8.count
                text.append(line)
            }
            if blocks.count > 1 { seen.formUnion(text.map(\.ingredientKey)) }
        }

        func finishDrink() {
            defer { lines = [] }
            guard !lines.isEmpty else { return }
            guard findings.recipes.count < 8 else { findings.incomplete = true; return }
            guard var draft = drink(from: lines, link: link) else { return }
            if let match = findings.recipes.firstIndex(where: {
                $0.drink.name.ingredientKey == draft.drink.name.ingredientKey
            }) {
                let prior = findings.recipes[match]
                if prior.sourceText != draft.sourceText {
                    findings.recipes[match].warn("More than one set of directions uses this name. Check the original.")
                }
                return
            }
            if !supplemental.isEmpty {
                draft.warn("Check the amounts read from the shared media.")
            }
            findings.recipes.append(draft)
        }

        for raw in text {
            let line = raw.replacingOccurrences(of: #"(?i)https?://\S+"#, with: "", options: .regularExpression).recipeTrim
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("@") { continue }
            if let town = line.recipeGroups(#"^(?:coffee crawl|coffee shops|cafes|coffee spots|where to get coffee|matcha spots)(?:\s+in|\s*:|\s+·)\s+(.{2,75})$"#).first {
                finishDrink()
                context = town
                inRoundup = true
                lastCafe = nil
                continue
            }
            if line.recipeContains(#"^(?:restaurant|bar|hotel|cocktails?)\s*[:—-]"#) {
                lastCafe = nil
                continue
            }
            if let place = cafe(line: line, city: context, inRoundup: inRoundup) {
                finishDrink()
                guard findings.cafes.count < 24 else { findings.incomplete = true; continue }
                if let old = findings.cafes.firstIndex(where: { $0.query.ingredientKey == place.query.ingredientKey }) {
                    lastCafe = old
                } else {
                    lastCafe = findings.cafes.count
                    findings.cafes.append(place)
                }
                continue
            }
            if let index = lastCafe, line.recipeContains(#"^(?:order|try|ask for|my order|recommend|we got|i got|don't miss)\b"#) {
                findings.cafes[index].tip = String(line.prefix(220))
                continue
            }
            let namedDrink = line.recipeContains(#"^(?:recipe|drink)\s*:\s*\S"#)
            let drinkTitle = !line.recipeContains(#"^[\d½¼¾]"#) &&
                line.recipeContains(#"^.{0,64}\b(latte|cappuccino|cold brew|mocha|espresso tonic|frappe|tea|matcha|americano|macchiato)\s*:?$"#)
            if namedDrink || (drinkTitle && (inRoundup || lastCafe != nil || lines.contains(where: { $0.hasRecipeAction }))) {
                finishDrink()
                lastCafe = nil
                inRoundup = false
            }
            if lastCafe != nil || inRoundup { continue }
            lines.append(line.replacingOccurrences(of: #"(?i)^(recipe|drink)\s*:\s*"#, with: "", options: .regularExpression))
        }
        finishDrink()
        if findings.recipes.count > 1 {
            for index in findings.recipes.indices { findings.recipes[index].multipleFromPost = true }
        }
        return findings
    }

    private static func cafe(line: String, city: String, inRoundup: Bool) -> SocialCafe? {
        let marker = #"^(?:📍\s*|(?:cafe|coffee shop|coffee spot|location)\s*:\s*)"#
        let numbered = #"^\s*\d{1,2}[.)]\s+"#
        let explicit = line.recipeContains(marker)
        let listItem = inRoundup && line.recipeContains(numbered)
        let namedShop = line.recipeContains(#"^.{1,70}\b(?:cafe|coffee(?: shop| house)?|roasters|coffeehouse)\s*(?:[|·—–,]| in )\s*.{2,72}$"#)
        guard explicit || listItem || namedShop, !line.recipeContains(#"^\d+\s*(?:ml|oz|g|tsp|tbsp|shots?)\b"#) else { return nil }
        let body = line.replacingOccurrences(of: numbered, with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)" + marker, with: "", options: .regularExpression)
        var pieces = body.components(separatedBy: CharacterSet(charactersIn: "|·—–,"))
            .map(\.recipeTrim).filter { !$0.isEmpty }
        if pieces.count == 1 {
            let split = body.recipeGroups(#"^(.{1,80}?)\s+(?:in|[-])\s+(.{2,72})$"#)
            if !split.isEmpty { pieces = split }
        }
        guard !pieces.isEmpty, pieces.count <= 4, pieces.allSatisfy({ $0.count <= 90 }),
              pieces[0].contains(where: \.isLetter), !pieces[0].hasRecipeAction,
              !pieces[0].recipeContains(#"\b(cocktail|hotel|restaurant|nightclub|bar|pub)\b"#),
              explicit || listItem || pieces.count >= 2 else { return nil }
        let name = pieces.removeFirst()
        let location = city.isEmpty ? pieces.popLast() ?? "" : city
        if pieces.last?.ingredientKey == location.ingredientKey { pieces.removeLast() }
        return .init(name: name, city: location, area: pieces.joined(separator: ", "))
    }

    private static func drink(from lines: [String], link: String) -> RecipeImport? {
        var normalized: [String] = []
        var equipment: [String] = []
        var alternatives: [String] = []
        var observed: [String: String] = [:]
        var conflicts: [String] = []
        var part = 0
        for raw in lines {
            var line = raw
            if line.recipeContains(#"^(?:tools?|equipment)\s*:"#) {
                if let tool = line.recipeGroups(#"^(?:tools?|equipment)\s*:\s*(.+)$"#).first {
                    equipment.append(String(tool.prefix(100)))
                }
                continue
            }
            if line.recipeContains(#"^(?:or |variation|alternativ|for a (?:sweeter|milder))"#) {
                alternatives.append(String(line.prefix(180)))
                continue
            }
            let alternative = line.recipeGroups(#"^(.+?)\s*[(]((?:or\s+)?[0-9½¼¾].*(?:milder|sweeter|stronger|optional|less sweet).*)[)]$"#)
            if alternative.count == 2 {
                line = alternative[0]
                alternatives.append(alternative[1])
            }
            let measures = line.recipeGroups(#"^([0-9.]+)\s*(?:fl\s*)?oz\s*[/ (]\s*(\d+)\s*ml[)]?\s+(.+)$"#)
            if measures.count == 3, let ounces = Double(measures[0]), let ml = Double(measures[1]),
               abs(ounces * 29.5735 - ml) <= max(2, ml * 0.04) {
                line = measures[1] + " ml " + measures[2]
            }
            if line.hasSuffix(":"), line.recipeContains(#"(?:syrup|foam|sauce|mix|topping|cream|base|concentrate)\s*:$"#) { part += 1 }
            let item = RecipePortion.parse(line)
            if item.amount != nil {
                let key = String(part) + "|" + item.name.ingredientKey
                if let previous = observed[key], previous != item.quantity {
                    conflicts.append("Check \(item.name). The post mentions \(previous) and \(item.quantity).")
                    continue
                }
                observed[key] = item.quantity
            }
            normalized.append(line)
        }
        var draft = RecipeReader.read(normalized.joined(separator: "\n"), source: link)
        guard draft.canSave, !draft.drink.items.isEmpty,
              draft.drink.name.recipeContains(#"\b(latte|iced coffee|coffee|tea|matcha|espresso|chai|cappuccino|cold brew|brew|smoothie|mocha|drink|americano|cortado|macchiato|syrup|foam|mix|sauce|concentrate|cream|topping|frappe|lemonade|tonic)\b"#),
              draft.drink.items.contains(where: { $0.amount != nil }) || (draft.drink.hasMethod && draft.drink.items.count > 1)
        else { return nil }
        draft.asComponent = draft.drink.name.recipeContains(#"\b(syrup|foam|mix|sauce|concentrate|cream|topping)$"#)
        draft.drink.alternatives = alternatives.isEmpty ? nil : Array(alternatives.prefix(8))
        draft.drink.tools = equipment.isEmpty ? nil : Array(equipment.prefix(8))
        for i in draft.components.indices {
            draft.components[i].yield = draft.components[i].yield.replacingOccurrences(
                of: #"(?i)^(makes|yield)\s*:?\s*"#, with: "", options: .regularExpression)
        }
        for conflict in conflicts { draft.warn(conflict) }
        if !draft.drink.hasMethod { draft.warn("The preparation steps are missing.") }
        return draft
    }
}

private extension String {
    var hasRecipeAction: Bool {
        recipeContains(#"^(?:mix|add|pour|stir|heat|simmer|steep|whisk|brew|combine|fill|blend|melt|serve|shake)\b"#)
    }
}
#endif
