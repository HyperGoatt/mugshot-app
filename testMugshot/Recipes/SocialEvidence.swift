#if DEBUG
import Foundation

extension RecipePortion {
    /// A vessel's advertised capacity is not a drink ingredient.
    var isMeasuredVessel: Bool {
        amount != nil && name.recipeContains(#"\b(?:mugs?|tumblers?|pitchers?|glass(?:es)?|bottles?)\.?$"#)
    }
}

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
    var requiresLocationConfirmation: Bool?
    var tag: SocialCafeTag?
    var chosen: SocialMapPlace? { choices.first { $0.id == selectedID && $0.valid } }
    var query: String { [name, tag?.street ?? "", area, city].filter { !$0.recipeTrim.isEmpty }.joined(separator: ", ") }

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
        let town = city.placeWords, local = area.placeWords, expected = name.placeWords
        choices = Array(matches.filter { place in
            guard place.valid else { return false }
            if let tag { return tag.matches(place, for: self) && seen.insert(place.id).inserted }
            guard seen.insert(place.id).inserted else { return false }
            // A suburb can have a different postal city. Keep exact names for
            // manual review, but discard a fuzzy name with no local evidence.
            let candidate = place.name.placeWords
            if candidate == expected { return true }
            let named = " " + candidate + " "
            guard !expected.isEmpty, named.contains(" " + expected + " ") else { return false }
            if town.isEmpty { return true }
            let address = " " + place.address.placeWords + " "
            return address.contains(" " + town + " ") || (!local.isEmpty && address.contains(" " + local + " "))
        }.prefix(12))
        confirmedManually = false
        selectedID = nil
        guard tag == nil, requiresLocationConfirmation != true,
              !town.isEmpty, !local.isEmpty, local != town, !expected.isEmpty else { return }
        let inTown = choices.filter { place in
            let address = " " + place.address.placeWords + " "
            return place.name.placeWords == expected && address.contains(" " + town + " ") &&
                address.contains(" " + local + " ")
        }
        if inTown.count == 1, let single = inTown.first, single.coffeeCategory { selectedID = single.id }
    }

    /// A city-only roundup with a single named branch can hide the other
    /// addresses. Use the returned venue as the center, never the device.
    var branchAnchor: SocialMapPlace? {
        guard requiresLocationConfirmation == true, area.isEmpty, !confirmedManually,
              selectedID == nil, choices.count == 1, let anchor = choices.first,
              anchor.valid, anchor.coffeeCategory, (3...68).contains(name.count),
              name.recipeContains(#"^[\p{L}][\p{L}0-9 ’'&.-]+$"#),
              anchor.name.placeWords != name.placeWords,
              isLocalBranch(anchor.name, address: anchor.address) else { return nil }
        return anchor
    }

    func isLocalBranch(_ title: String, address: String) -> Bool {
        let base = name.placeWords, candidate = title.placeWords, town = city.placeWords
        guard !town.isEmpty, !base.isEmpty,
              address.split(separator: ",").dropFirst().contains(where: { String($0).placeWords == town })
        else { return false }
        return candidate == base || candidate.hasPrefix(base + " on ") || candidate.hasPrefix(base + " at ")
    }

    mutating func includeBranches(_ places: [SocialMapPlace], for original: Self) {
        guard self == original, branchAnchor != nil else { return }
        var seen = Set(choices.map(\.id))
        for place in places where choices.count < 4 {
            guard place.valid, place.coffeeCategory, isLocalBranch(place.name, address: place.address),
                  seen.insert(place.id).inserted else { continue }
            choices.append(place)
        }
    }

    /// Compare the short sign locally. Neither the text nor the ranking
    /// goes into the search, the selected place or a saved post.
    func branchMatching(_ sign: String?) -> SocialMapPlace? {
        guard let sign, let separator = sign.range(of: " · ") else { return nil }
        let lines = sign[separator.upperBound...].components(separatedBy: " / ")
        guard lines.count == 2, lines[0].placeWords == name.placeWords else { return nil }
        let suffix = lines[1].placeWords
        guard suffix.hasPrefix("on ") || suffix.hasPrefix("at ") else { return nil }
        let matches = choices.filter {
            $0.valid && $0.coffeeCategory && $0.name.placeWords == name.placeWords + " " + suffix
                && isLocalBranch($0.name, address: $0.address)
        }
        return matches.count == 1 ? matches.first : nil
    }

    mutating func choose(_ place: SocialMapPlace) {
        guard place.valid else { return }
        if !choices.contains(where: { $0.id == place.id }) { choices = [place] + Array(choices.prefix(11)) }
        selectedID = place.id
        confirmedManually = true
    }
}

extension String {
    var placeWords: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"['’]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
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
    enum DraftSource: String, Codable, Sendable { case photos, narration, collection }
    var recipes: [RecipeImport] = []
    var cafes: [SocialCafe] = []
    var incomplete = false
    var credit: SocialPreviewCredit?
    var captionRecipe: UUID?
    var draftSource: DraftSource?
    var isEmpty: Bool { recipes.isEmpty && cafes.isEmpty }
}

extension RecipeImport {
    var isCompleteForSocialSave: Bool {
        warnings.isEmpty && hasMeasuredParts
    }

    var hasMeasuredParts: Bool {
        let parts = [drink] + selected
        guard canSave, parts.allSatisfy({ part in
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
    static func labelledTitle(_ title: String?) -> String {
        guard let title, title.utf8.count <= 1_024 else { return "" }
        let line = title.recipeTrim
        if line.recipeContains(#"^(?:📍|cafe\s*:|coffee shop\s*:).{2,80}[|,·—–]\s*[\p{L}]"#) ||
            (line.recipeContains(#"^(?:drink|recipe)\s*:"#) && line.contains("\n")) {
            return line
        }
        return ""
    }

    static func read(source: String, caption: String, supplemental: [SocialEvidence] = []) -> SocialFindings {
        let link = SocialPostLink(source)?.url.absoluteString ?? ""
        var findings = SocialFindings()
        if !link.isEmpty, let drafts = SocialRecipeDrafts.read(source: link, caption: caption, evidence: supplemental) {
            findings.recipes = drafts
            findings.draftSource = supplemental.first?.kind == .slide ? .photos :
                drafts.count > 1 ? .collection : .narration
            if drafts.count > 1 { shareBatches(&findings.recipes) }
            return findings
        }
        if let part = SocialVisualEvidence.numberedRecipe(caption) {
            let handle = URL(string: link)?.pathComponents.first { $0.hasPrefix("@") } ?? ""
            var draft = RecipeImport(source: link, creator: handle, drink: part)
            draft.asComponent = part.name.recipeContains(#"\b(?:syrup|foam|sauce)$"#)
            draft.warn("Check the amounts and steps from the post.")
            findings.recipes = [draft]
            findings.captionRecipe = draft.id
            return supplemental.isEmpty ? findings : compare(findings, with: supplemental, source: source)
        }
        var lines: [String] = []
        var context = ""
        var inRoundup = false
        var lastCafe: Int?
        var total = 0
        var seen: Set<String> = []
        var text: [(line: String, fromMedia: Bool)] = []
        var drinkUsesMedia = false
        let structured = SocialVisualEvidence.listedRecipe(caption) ?? SocialVisualEvidence.compactDrink(caption)
        if structured != nil, !supplemental.isEmpty {
            // A complete written recipe has its own end. A subtitle from the
            // next scene must never become its last step or start a new batch.
            let written = read(source: source, caption: caption)
            if written.captionRecipe != nil, written.recipes.count == 1 {
                return compare(written, with: supplemental, source: source)
            }
        }
        let blocks = [structured?.joined(separator: "\n") ?? caption] + supplemental.prefix(80).map { part in
            part.kind == .speech ? spoken(part.text) : part.text
        }
        if supplemental.count > 80 { findings.incomplete = true }
        for (blockIndex, block) in blocks.enumerated() {
            for sourceLine in block.split(whereSeparator: \.isNewline) {
                let line = String(sourceLine).recipeTrim
                if line.isEmpty { continue }
                if line.utf8.count > 900 || text.count >= 200 || total + line.utf8.count > RecipeReader.limit {
                    findings.incomplete = true
                    continue
                }
                if blockIndex != 0, SocialVisualEvidence.isInterfaceLabel(line) { continue }
                // Drop only repeated lines across evidence sources. Repeated
                // ingredients inside a drink and its own batch are meaningful.
                if line.recipeContains(#"^(?:recipe|drink)\s*:\s*\S"#) && !seen.contains(line.ingredientKey) {
                    seen.removeAll()
                }
                if seen.contains(line.ingredientKey) { continue }
                total += line.utf8.count
                text.append((line, blockIndex != 0))
            }
            if blocks.count > 1 { seen.formUnion(text.map { $0.line.ingredientKey }) }
        }

        func finishDrink() {
            defer { lines = []; drinkUsesMedia = false }
            guard !lines.isEmpty else { return }
            guard findings.recipes.count < 8 else { findings.incomplete = true; return }
            guard var draft = drink(from: lines, link: link) else { return }
            if drinkUsesMedia,
               !draft.drink.items.contains(where: { $0.amount != nil && !$0.unit.isEmpty }) { return }
            if let match = findings.recipes.firstIndex(where: {
                $0.drink.name.ingredientKey == draft.drink.name.ingredientKey
            }) {
                let prior = findings.recipes[match]
                if prior.sourceText != draft.sourceText {
                    findings.recipes[match].warn("More than one set of directions uses this name. Check the original.")
                }
                return
            }
            if drinkUsesMedia {
                draft.warn("Check the amounts read from the shared media.")
            }
            if structured != nil && findings.recipes.isEmpty {
                if supplemental.isEmpty && draft.isCompleteForSocialSave { findings.captionRecipe = draft.id }
                draft.warn("Check the amounts and steps from the post.")
            }
            findings.recipes.append(draft)
        }

        for (raw, fromMedia) in text {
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
            drinkUsesMedia = drinkUsesMedia || fromMedia
            lines.append(line.replacingOccurrences(of: #"(?i)^(recipe|drink)\s*:\s*"#, with: "", options: .regularExpression))
        }
        finishDrink()
        if findings.isEmpty {
            let cafes = SocialVisualEvidence.inlineRoundup(caption)
            if !cafes.isEmpty {
                findings.cafes = cafes
                findings.incomplete = true
            }
        }
        if findings.recipes.isEmpty,
           let lines = SocialVisualEvidence.interleaved(text.map(\.line)),
           var draft = drink(from: lines, link: link) {
            draft.warn("Check the amounts and steps from the post.")
            findings.recipes.append(draft)
        }
        for part in supplemental.prefix(80) where part.kind != .speech {
            for place in SocialVisualEvidence.overlays(in: part.text) {
                if let index = findings.cafes.firstIndex(where: { $0.name.ingredientKey == place.name.ingredientKey }) {
                    if findings.cafes[index].tip.isEmpty,
                       findings.cafes.filter({ $0.name.ingredientKey == place.name.ingredientKey }).count == 1 {
                        findings.cafes[index].tip = place.tip
                    }
                } else if findings.cafes.count < 24 {
                    findings.cafes.append(place)
                }
                findings.incomplete = true
            }
        }
        if findings.recipes.count > 1 {
            shareBatches(&findings.recipes)
        }
        return findings
    }

    private static func unitKey(_ unit: String) -> String {
        switch unit.ingredientKey {
        case "teaspoon", "teaspoons": return "tsp"
        case "tablespoon", "tablespoons": return "tbsp"
        case "milliliter", "milliliters", "millilitre", "millilitres": return "ml"
        case "gram", "grams": return "g"
        case "ounces", "ounce": return "oz"
        case "shots", "drops", "cups": return String(unit.ingredientKey.dropLast())
        default: return unit.ingredientKey
        }
    }

    private static func measureName(_ name: String) -> String {
        name.replacingOccurrences(
            of: #"(?i)^\(\s*\d+(?:[.,]\d+)?\s*(?:g|grams?|ml|fl\.?\s*oz|oz)\s*\)\s+"#,
            with: "", options: .regularExpression
        ).ingredientKey
    }

    private static func compare(_ written: SocialFindings, with media: [SocialEvidence], source: String) -> SocialFindings {
        var result = written
        let original = written.recipes[0]
        let portions = ([original.drink] + original.selected).flatMap(\.items)
        let byName = Dictionary(grouping: portions, by: { $0.name.ingredientKey })
        func agrees(_ item: RecipePortion) -> Bool {
            byName[measureName(item.name)]?.contains {
                $0.amount == item.amount && unitKey($0.unit) == unitKey(item.unit)
            } == true
        }
        let separate = read(source: source, caption: "", supplemental: media)
        result.incomplete = result.incomplete || separate.incomplete
        result.cafes = separate.cafes
        for other in separate.recipes where other.hasMeasuredParts {
            if other.drink.name.ingredientKey == original.drink.name.ingredientKey {
                // Subtitles can repeat just the measured ingredients in the
                // caption. Extra or incompatible amounts still require review.
                let amounts = ([other.drink] + other.selected).flatMap(\.items).filter { $0.amount != nil }
                if amounts.isEmpty || !amounts.allSatisfy(agrees) {
                    result.recipes[0].warn("Check the two versions of this recipe.")
                }
            } else if result.recipes.count < 8 {
                result.recipes.append(other)
            } else { result.incomplete = true }
        }
        // Check even a single spoken amount without a title. Preserve both
        // the written serving and any different dose in its homemade batch.
        var remaining = RecipeReader.limit
        for item in media.prefix(80) {
            guard item.text.utf8.count <= remaining else { result.incomplete = true; break }
            remaining -= item.text.utf8.count
            if item.kind == .speech {
                finishBatch(&result.recipes[0], speech: item.text)
            }
            let text = item.kind == .speech ? spoken(item.text) : item.text
            for line in text.split(whereSeparator: \.isNewline) {
                let observed = RecipePortion.parse(String(line))
                guard observed.amount != nil,
                      let first = byName[measureName(observed.name)]?.first, !agrees(observed) else { continue }
                result.recipes[0].warn("Check the amount of \(first.name) against the video.")
            }
        }
        if result.incomplete || !result.cafes.isEmpty || result.recipes.count != 1 || result.recipes[0].warnings.count > 1 {
            result.captionRecipe = nil
        }
        return result
    }

    /// A written batch may end at "let cool" with measured ingredients
    /// still to use. Only carry the spoken order across when the complete
    /// addition agrees with the existing written portions.
    private static func finishBatch(_ recipe: inout RecipeImport, speech: String) {
        guard recipe.asComponent, recipe.components.isEmpty,
              let last = recipe.drink.steps.last, last.recipeContains(#"\bcool(?:ing)?\b"#),
              !last.recipeContains(#"\b(?:not|never|don't|skip)\b"#) else { return }
        let pattern = #"\b(?:let (?:it|this|the syrup) cool(?: down)? before (?:you )?|once (?:it is )?cool,? )(?:add|stir in|mix in|go in with) (.{1,160})$"#
        let sentences = speech.components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
        for line in sentences where line.count <= 360 {
            guard !line.recipeContains(#"\b(?:never|not|don['’]t|skip|or|without|instead|optional|if|no)\b"#),
                  let additions = line.recipeTrim.recipeGroups(pattern).first else { continue }
            let parts = additions.lowercased().components(separatedBy: " and ")
            guard (1...3).contains(parts.count) else { continue }
            var names = [String]()
            for clause in parts {
                let measured = RecipePortion.parse(numberWords(clause))
                let matches = recipe.drink.items.filter { $0.name.ingredientKey == measured.name.ingredientKey }
                guard matches.count == 1, let written = matches.first,
                      let amount = measured.amount, !measured.unit.isEmpty, !names.contains(written.name) else { break }
                guard written.amount == amount, unitKey(written.unit) == unitKey(measured.unit) else {
                    recipe.warn("Check the amount of \(written.name) against the video.")
                    return
                }
                if last.localizedCaseInsensitiveContains(written.name) { break }
                names.append(written.name)
            }
            if names.count == parts.count {
                recipe.drink.steps.append("Once cool, add " + names.joined(separator: " and ") + ".")
                return
            }
        }
    }

    private static func numberWords(_ phrase: String) -> String {
        var amount = phrase
        for (word, number) in [("one", "1"), ("two", "2"), ("three", "3"), ("half a", "1/2"), ("a quarter of a", "1/4")] {
            amount = amount.replacingOccurrences(of: "(?i)^" + word + " ", with: number + " ", options: .regularExpression)
        }
        return amount
    }

    /// Speech results usually contain sentences, not line-separated amounts.
    /// Recognize only named drinks, explicitly measured additions and named
    /// stops. Keep the spoken instructions in order and always require review.
    private static func spoken(_ input: String) -> String {
        guard input.utf8.count <= RecipeReader.limit else { return input }
        let sentences = input.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression)
        var output: [String] = []
        var ingredients: [String] = []
        var steps: [String] = []
        func flush() {
            output += ingredients
            if !steps.isEmpty { output += ["Method:"] + steps }
            ingredients = []
            steps = []
        }
        for sentence in sentences.split(whereSeparator: \.isNewline) {
            let original = String(sentence).recipeTrim
            let line = original.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            if let title = line.recipeGroups(#"^(?:let['’]s make|today (?:i['’]m|we['’]re) making|here['’]s how to make)\s+(?:an?\s+|my\s+)?(.{1,90}\b(?:latte|mocha|matcha|tea|cold brew|cappuccino|syrup|foam))$"#).first {
                flush()
                output.append("Recipe: " + title)
                continue
            }
            let stop = line.recipeGroups(#"^(?:(?:our |the )?(?:first|next|second|third|last|final) stop (?:is|was)|we (?:visited|tried)|we went to)\s+(.{1,80}?\b(?:coffee|cafe|roasters|coffeehouse|tea)) in (.{1,80})$"#)
            if stop.count == 2, !isCafeCommentary(stop[0]) {
                flush()
                output.append("Cafe: " + stop[0] + " | " + stop[1])
                continue
            }
            let step = line.recipeGroups(#"^(?:then |next |now )?(?:start with|finish with|add|pour in|use|combine|stir in|mix in|whisk in|brew|pull)\s+(.{1,155})$"#)
            if let raw = step.first {
                let amount = numberWords(raw)
                let portion = RecipePortion.parse(amount)
                if portion.amount != nil, !portion.unit.isEmpty,
                   !portion.name.recipeContains(#"(?:\b(?:and|then|or|with|into|over)\b|[,;])"#) {
                    ingredients.append(amount)
                }
                steps.append(original)
            } else if !steps.isEmpty && line.hasRecipeAction {
                steps.append(original)
            } else {
                flush()
                output.append(original)
            }
        }
        flush()
        return output.joined(separator: "\n")
    }

    private static func shareBatches(_ recipes: inout [RecipeImport]) {
        let groups = Dictionary(grouping: recipes.flatMap(\.components), by: { $0.name.ingredientKey })
        let checkBatches = Set(recipes.filter { !$0.warnings.isEmpty }.flatMap(\.components).map(\.id))
        for index in recipes.indices {
            recipes[index].multipleFromPost = true
            let drink = recipes[index].drink
            for item in drink.items where item.amount != nil && item.componentID == nil {
                guard let matches = groups[item.name.ingredientKey], matches.count == 1, let original = matches.first,
                      !recipes[index].components.contains(where: { $0.id == original.id }) else { continue }
                RecipeReader.link(original, to: &recipes[index])
                if checkBatches.contains(original.id) {
                    recipes[index].warn("Check the shared component before saving this drink.")
                }
            }
        }
    }

    /// Old shares could mistake commentary before a comma or "in" for a
    /// business. Explicit stops are parsed separately from ordinary prose.
    static func isCafeCommentary(_ label: String) -> Bool {
        let words = label.placeWords
        return words.recipeContains(#"^(?:i |we |you |they |it |this |that |here |more than |just |such |what a |there |have you |if |(?:one of )?the (?:most |best |cutest |dreamiest |prettiest ))"#) ||
            words.recipeContains(#"\b(?:found|visited|discovered|feels?|felt|loved|amazing|prettiest|dreamiest|favorite|favourite)\b"#)
    }

    private static func cafe(line: String, city: String, inRoundup: Bool) -> SocialCafe? {
        let line = line.asciiCafe
        let marker = #"^(?:📍\s*|(?:cafe|coffee shop|coffee spot|location)\s*:\s*)"#
        let numbered = #"^\s*\d{1,2}[.)]\s+"#
        let explicit = line.recipeContains(marker)
        let listItem = inRoundup && line.recipeContains(numbered)
        var clue = line
        if !explicit && !listItem {
            clue = String(line.prefix { $0 != "#" && $0 != "@" }).recipeTrim
            if let end = clue.range(of: #"(?i)\s+(?:is|was|has|had|feels|felt|offers|serves|makes|opened|opens|where|which)\s+|[.!?]\s+"#,
                                    options: .regularExpression) {
                clue = String(clue[..<end.lowerBound])
            }
            clue = clue.trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
        }
        let namedShop = clue.recipeContains(#"^.{1,70}\b(?:cafe|coffee(?: shop| house)?|roasters|coffeehouse)\s*(?:[|·—–,]| in )\s*.{2,72}$"#)
        guard explicit || listItem || namedShop, !line.recipeContains(#"^\d+\s*(?:ml|oz|g|tsp|tbsp|shots?)\b"#) else { return nil }
        let body = clue.replacingOccurrences(of: numbered, with: "", options: .regularExpression)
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
        if !explicit && !listItem {
            guard !isCafeCommentary(name), name.split(separator: " ").count <= 7,
                  !location.isEmpty, location.split(separator: " ").count <= 6,
                  !location.recipeContains(#"\b(?:it|we|i|they|you|like|my|also|went|could|would|and then)\b"#)
            else { return nil }
        }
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
            if item.isMeasuredVessel { continue }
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
