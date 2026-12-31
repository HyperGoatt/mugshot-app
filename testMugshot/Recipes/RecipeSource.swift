import Foundation
#if DEBUG
import os
#endif

/// A reviewed recipe in transit. Only plain values cross the share extension boundary.
/// A portion belongs to its parent drink. A component has a separate batch and method.
struct RecipePortion: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var amount: Double?
    var unit = ""
    var componentID: UUID?
    var savedVersionID: UUID?

    var quantity: String {
        guard let amount else { return unit }
        return [amount.formatted(.number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never)
            .precision(.fractionLength(0...6))), unit].filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func parse(_ raw: String) -> Self {
        let text = raw.recipeTrim
        let fallback = Self(name: text)
        if text.ingredientKey == "ice to fill" { return Self(name: String(text.prefix(3)), unit: "to fill") }
        guard !text.isEmpty, text.count <= 512 else { return fallback }
        let vulgar = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125,
                      "⅜": 0.375, "⅝": 0.625, "⅞": 0.875]
        let match = text.recipeGroups(#"^((?:[0-9]{1,6}\s+)?[0-9]{1,5}/[0-9]{1,5}|[0-9]{0,5}\s*[½¼¾⅓⅔⅛⅜⅝⅞]|(?:[0-9]{1,6})?(?:[.,][0-9]{1,6})|[0-9]{1,6})\s*(.*)$"#)
        guard match.count == 2 else {
            let reversed = text.recipeGroups(#"^(.+?)\s*(?:·|:|\s[-–])\s*(\d.*|[½¼¾⅓⅔⅛⅜⅝⅞].*)$"#)
            if reversed.count == 2 {
                let parsed = parse(reversed[1] + " " + reversed[0])
                if parsed.amount != nil, parsed.name == reversed[0].recipeTrim { return parsed }
            }
            return fallback
        }
        var rest = match[1].recipeTrim
        guard !rest.isEmpty, !rest.recipeContains(#"^(?:[-–—+×/%.,0-9]|to\s+[0-9])"#) else { return fallback }
        let number = match[0].replacingOccurrences(of: ",", with: ".")
        var amount = Double(number)
        if let last = number.last, let fraction = vulgar[String(last)] {
            amount = (Double(String(number.dropLast()).recipeTrim) ?? 0) + fraction
        } else if number.contains("/") {
            let parts = number.split(whereSeparator: { $0 == " " || $0 == "/" })
            guard parts.count >= 2, let numerator = Double(parts[parts.count - 2]),
                  let denominator = Double(parts[parts.count - 1]), denominator > 0 else { return fallback }
            amount = (parts.count > 2 ? Double(parts[0]) ?? 0 : 0) + numerator / denominator
        }
        guard let amount, amount.isFinite, amount > 0 else { return fallback }
        let units = rest.recipeGroups(#"^(fl\.?\s*oz|tbsp|tsp|teaspoons?|tablespoons?|cups?|ml|millilit(?:er|re)s?|lit(?:er|re)s?|l|oz|ounces?|g|grams?|kg|mg|shots?|pumps?|scoops?|pinches|pinch|drops?|dashes|dash|slices?|sprigs?|sticks?|parts?|cubes?|bags?|pods?)\.?\s+(?:of\s+)?(.+)$"#)
        // A separated culinary C is a cup. Keep temperatures (including
        // "180 C") and words beginning with C out of this shorthand.
        if amount <= 32, rest.hasPrefix("C "), rest.count > 2 {
            let ingredient = String(rest.dropFirst(2)).recipeTrim
            if !ingredient.isEmpty && !ingredient.recipeContains(#"^(?:oven|degrees?|celsius|temperature)\b"#) {
                return Self(name: ingredient, amount: amount, unit: amount > 1 ? "cups" : "cup")
            }
        }
        var unit = ""
        if units.count == 2 { unit = units[0]; rest = units[1].recipeTrim }
        else if !text.recipeContains(#"\s"#) { return fallback }
        return Self(name: rest, amount: amount, unit: unit)
    }
}

/// A person can link a saved component. A name match is never consent to
/// replace an ingredient or merge recipes from separate sources.
struct RecipeComponentChoice: Identifiable, Equatable, Sendable {
    let id: UUID
    let version: UUID
    let name: String
    let credit: String

    func matches(_ item: RecipePortion) -> Bool {
        if let linked = item.componentID { return linked == id && version == item.savedVersionID }
        return !item.name.recipeTrim.isEmpty && item.name.ingredientKey == name.ingredientKey
    }

    func toggle(_ item: inout RecipePortion) {
        guard matches(item) else { return }
        if item.componentID == id {
            item.componentID = nil
            item.savedVersionID = nil
        } else {
            item.componentID = id
            item.savedVersionID = version
        }
    }
}

struct RecipePart: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    var name = ""
    var items: [RecipePortion] = []
    var steps: [String] = []
    var yield = ""
    var included = true
    var alternatives: [String]?
    var tools: [String]?
    var hasDetails: Bool { items.contains { !$0.name.recipeTrim.isEmpty } || steps.contains { !$0.recipeTrim.isEmpty } }
    var hasMethod: Bool { steps.contains { !$0.recipeTrim.isEmpty } }
}

struct RecipeImport: Identifiable, Equatable, Codable, Sendable {
    var id = UUID()
    var source = ""
    var creator = ""
    var drink = RecipePart()
    var components: [RecipePart] = []
    var asComponent = false
    var multipleFromPost: Bool?
    var warnings: [String] = []
    var cover: Data?
    var sourceText = ""
    // Private text awaiting an explicit preview. This exists only in the inbox.
    var pendingText: String?

    var reviewTitle: String {
        if !drink.name.recipeTrim.isEmpty { return drink.name }
        if !source.isEmpty { return source }
        if let first = pendingText?.split(whereSeparator: { $0.isNewline }).first {
            return String(first.prefix(120))
        }
        return "Unfinished recipe"
    }

    func forReview(input: String) throws -> Self {
        guard input.count <= RecipeReader.limit else { throw RecipeImportError.tooLarge }
        var review = self
        review.pendingText = input.recipeTrim.isEmpty ? nil : input
        return review
    }
    var canSave: Bool { !drink.name.recipeTrim.isEmpty && drink.hasDetails }
    var selected: [RecipePart] { components.filter { $0.included } }
    var sourceKey: String? { source.isEmpty ? nil : RecipeReader.canonical(source) }
    var hasEvidence: Bool { drink.hasDetails || !components.isEmpty }

    // Only merge facts from the same drink. Compare against earlier source text
    // as well as the edited rows so a second read cannot undo a deletion.
    func adding(_ evidence: String) -> Self {
        guard !evidence.recipeTrim.isEmpty else { return self }
        var incoming = RecipeReader.read(evidence, source: source)
        guard hasEvidence else {
            incoming.id = id
            incoming.cover = cover
            if !creator.isEmpty { incoming.creator = creator }
            if !drink.name.recipeTrim.isEmpty { incoming.drink.name = drink.name }
            incoming.drink.id = drink.id
            incoming.asComponent = asComponent
            return incoming
        }
        let fragments = sourceText.components(separatedBy: Self.sectionBreak)
        guard !fragments.contains(incoming.sourceText) else { return self }
        var result = self
        let combined = [sourceText, incoming.sourceText].filter { !$0.isEmpty }.joined(separator: Self.sectionBreak)
        guard combined.count <= RecipeReader.limit else {
            result.warn("That’s too much text. Add the missing details by hand.")
            return result
        }
        let previous = fragments.map { RecipeReader.read($0) }
        let name = incoming.drink.name.ingredientKey
        if !name.isEmpty && name != drink.name.ingredientKey && !previous.contains(where: { $0.drink.name.ingredientKey == name }) {
            if incoming.drink.hasMethod,
               drink.items.contains(where: { $0.name.ingredientKey == name && $0.componentID == nil }),
               !previous.flatMap(\.components).contains(where: { $0.name.ingredientKey == name }) {
                RecipeReader.link(incoming.drink, to: &result)
                result.sourceText = combined
            } else {
                result.warn("This looks like another recipe. Your changes are safe.")
            }
            return result
        }
        result.sourceText = combined
        let seen = Set(previous.flatMap(\.drink.items).map { $0.name.ingredientKey })
        for var item in incoming.drink.items {
            let key = item.name.ingredientKey
            if let old = result.drink.items.first(where: { $0.name.ingredientKey == key }) {
                if !old.quantity.isEmpty, !item.quantity.isEmpty, old.quantity != item.quantity {
                    result.warn("Kept \(old.quantity) for \(old.name). Check the new amount in Original text.")
                }
                continue
            }
            guard !seen.contains(key) else { continue }
            item.componentID = nil
            result.drink.items.append(item)
        }
        for part in incoming.components where !previous.flatMap(\.components).contains(where: { $0.name.ingredientKey == part.name.ingredientKey }) {
            guard result.drink.items.contains(where: { $0.name.ingredientKey == part.name.ingredientKey && $0.componentID == nil }) else { continue }
            RecipeReader.link(part, to: &result)
        }
        var steps = Set((previous.flatMap(\.drink.steps) + drink.steps).map(\.ingredientKey))
        for step in incoming.drink.steps where steps.insert(step.ingredientKey).inserted {
            result.drink.steps.append(step)
        }
        if result.drink.yield.isEmpty && !previous.contains(where: { !$0.drink.yield.isEmpty }) {
            result.drink.yield = incoming.drink.yield
        }
        if source.isEmpty { result.source = incoming.source }
        if creator.isEmpty { result.creator = incoming.creator }
        for warning in incoming.warnings { result.warn(warning) }
        return result
    }

    private static let sectionBreak = "\n\n— — —\n\n"

    mutating func warn(_ text: String) {
        if !warnings.contains(text) { warnings.append(text) }
    }
}

#if DEBUG
/// Compile a recurring grammar once while interpreting one post. Bound
/// the number and total size of patterns, including those built at runtime.
/// No source strings or results belong to this cache.
final class RecipeMatchers: Sendable {
    @TaskLocal private static var current: RecipeMatchers?
    private struct Key: Hashable {
        let bytes: Data
        let ignoreCase: Bool
    }
    private struct Store {
        var entries = [Key: NSRegularExpression]()
        var bytes = 0
    }
    private let store = OSAllocatedUnfairLock(initialState: Store())

    static func duringRead<T>(_ body: () -> T) -> T {
        if current != nil { return body() }
        return $current.withValue(RecipeMatchers(), operation: body)
    }

    static func cached(_ pattern: String, ignoreCase: Bool = true) -> NSRegularExpression? {
        guard let current, pattern.utf8.count <= 16_384 else { return nil }
        // Regexes can distinguish canonically equivalent Unicode forms.
        let key = Key(bytes: Data(pattern.utf8), ignoreCase: ignoreCase)
        return current.store.withLock { store in
            if let expression = store.entries[key] { return expression }
            guard store.entries.count < 384, store.bytes + key.bytes.count <= 96 * 1024,
                  let expression = try? NSRegularExpression(pattern: pattern, options: ignoreCase ? .caseInsensitive : [])
            else { return nil }
            store.entries[key] = expression
            store.bytes += key.bytes.count
            return expression
        }
    }
}

extension String {
    func recipeReplacing(_ pattern: String, with template: String) -> String {
        guard let regex = RecipeMatchers.cached(pattern, ignoreCase: false) else {
            return replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return regex.stringByReplacingMatches(in: self, range: NSRange(startIndex..., in: self), withTemplate: template)
    }
}
#endif

extension String {
    var recipeTrim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var ingredientKey: String {
        let normalized = folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        switch normalized {
        case "ground cinnamon", "cinnamon powder": return "cinnamon"
        case "vanilla extract": return "vanilla"
        case "espresso shots", "espresso shot": return "espresso"
        default: return normalized
        }
    }

    func recipeContains(_ pattern: String) -> Bool {
        #if DEBUG
        // A fraction can be a digit or a word character to String.range, but
        // not to NSRegularExpression. Keep the original matcher for these
        // inputs regardless of how many patterns the read has compiled.
        if let regex = RecipeMatchers.cached(pattern),
           !unicodeScalars.contains(where: {
               !$0.isASCII && ($0.properties.generalCategory == .otherNumber || $0.properties.generalCategory == .letterNumber)
           }) {
            return regex.rangeOfFirstMatch(in: self, range: NSRange(startIndex..., in: self)).location != NSNotFound
        }
        #endif
        return range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    func recipeGroups(_ pattern: String) -> [String] {
        #if DEBUG
        let prior = RecipeMatchers.cached(pattern)
        #else
        let prior: NSRegularExpression? = nil
        #endif
        guard let regex = prior ?? (try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])),
              let match = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self))
        else { return [] }
        return (1..<match.numberOfRanges).map { i in
            Range(match.range(at: i), in: self).map { String(self[$0]) } ?? ""
        }
    }
}

enum RecipeReader {
    static let limit = 32_768

    static func canonical(_ raw: String) -> String? {
        guard raw.utf8.count <= 4096, var url = URLComponents(string: raw.recipeTrim),
              url.scheme?.lowercased() == "https", url.port == nil, url.user == nil, url.password == nil,
              let host = url.host?.lowercased(), host.contains(".") else { return nil }
        url.scheme = "https"
        url.host = host
        url.fragment = nil
        if isSocial(host) {
            url.query = nil
            if url.path.count > 1, url.path.hasSuffix("/") { url.path.removeLast() }
            if ["instagram.com", "m.instagram.com", "tiktok.com", "m.tiktok.com"].contains(host) {
                url.host = "www." + (host.hasPrefix("m.") ? String(host.dropFirst(2)) : host)
            }
        } else if let items = url.queryItems {
            let kept = items.filter { !$0.name.lowercased().hasPrefix("utm_") && !["fbclid", "gclid"].contains($0.name.lowercased()) }
            if kept.count != items.count { url.queryItems = kept.isEmpty ? nil : kept }
        }
        return url.url?.absoluteString
    }

    static func isSocial(_ host: String) -> Bool {
        ["instagram.com", "tiktok.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    // Break only at explicit headings, quantities, and action phrases. Keep
    // decimal commas, ranges and the creator's unmodified text for review.
    private static func withoutPictureBullet(_ line: String) -> String {
        // A standalone image may be the whole ingredient. Only skip separated
        // pictographs when the line still has words or an amount after them.
        let text = line.recipeTrim
        var rest = text[...]
        while let first = rest.first, first.unicodeScalars.first?.properties.isEmojiPresentation == true {
            rest = rest.dropFirst()
        }
        guard rest.startIndex != text.startIndex, rest.first?.isWhitespace == true,
              rest.contains(where: { $0.isLetter || $0.isNumber }) else { return text }
        return String(rest).recipeTrim
    }

    private static func captionLines(_ text: String) -> [String] {
        var value = text.replacingOccurrences(of: #"https?://[^\s<>]+"#, with: "", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?i)^([^\n:]{1,100}\b(?:latte|matcha|tea|coffee|brew|mocha|americano|cappuccino|drink|smoothie))\s*:\s+(?=[0-9½¼¾⅓⅔⅛⅜⅝⅞])"#,
                                           with: "$1\n", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?im)^\s*(ingredients?|instructions?|steps?|directions?|method|assembly|to serve|to assemble)\s*:\s+(?=\S)"#,
                                           with: "$1:\n", options: .regularExpression)
        value = value.replacingOccurrences(of: #",\s+(?=[0-9½¼¾⅓⅔⅛⅜⅝⅞])"#, with: "\n", options: .regularExpression)
        value = value.replacingOccurrences(of: #"(?i)(?<!\d)\.\s+(?=(?:stir|pour|add|top|whisk|mix|heat|simmer|cool|shake|froth|serve|blend|combine)\b)"#,
                                           with: ".\n", options: .regularExpression)
        return value.components(separatedBy: CharacterSet(charactersIn: "\n\r;•"))
            .map {
                withoutPictureBullet($0).replacingOccurrences(of: #"^[-*–]\s*"#, with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"\s+#[\p{L}\p{N}_]+.*$"#, with: "", options: .regularExpression)
            }.filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("@") }
    }

    static func read(_ input: String, source: String = "", recognizesStep: (String) -> Bool = { _ in false }) -> RecipeImport {
        let text = String(input.prefix(limit))
        let detectedURL = text.recipeGroups(#"(https://[^\s<>]+)"#).first
        var result = RecipeImport()
        result.source = canonical(source) ?? detectedURL.flatMap { canonical($0) } ?? ""
        result.sourceText = text
        if let url = URL(string: result.source), isSocial(url.host ?? "") {
            result.creator = url.pathComponents.first(where: { $0.hasPrefix("@") }) ?? ""
        }
        if result.creator.isEmpty {
            result.creator = text.recipeGroups(#"(?:^|\s)(@[a-z0-9._]{2,64})(?:\s|$)"#).first ?? ""
        }
        let lines = captionLines(text)
        var sections = [RecipePart()]
        var method = false
        var explicitIngredients = false
        var warning = text.count < input.count || lines.count > 160
        for line in lines.prefix(160) {
            guard line.count <= 512 else { warning = true; continue }
            if line.recipeContains(#"^(?:ingredients?|what you need|you(?:’|')ll need)\s*:?$"#) {
                method = false; explicitIngredients = true; continue
            }
            if sections.count > 1, line.recipeContains(#"^(?:assembly|to serve|to assemble|assemble|finish the drink)\s*:?$"#) {
                sections.append(RecipePart(name: sections[0].name))
                method = true; explicitIngredients = false
                continue
            }
            if line.recipeContains(#"^(?:instructions?|method|preparation|steps?|directions?|how to make(?: it)?|assembly|to serve|to assemble|assemble)\s*:?$"#) {
                method = true; explicitIngredients = false; continue
            }
            if line.recipeContains(#"^(?:serves|makes|yield)\b"#) {
                sections[sections.count - 1].yield = line
                continue
            }
            let clean = line.replacingOccurrences(of: #"(?i)^(?:for (?:the )?|how to make (?:the )?|recipe\s*:\s*)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            let partHeader = clean.recipeContains(#"(?i)\b(syrup|cold foam|foam|cream|sauce|puree|topping|compote|concentrate|base|drizzle|whip|butter|mix)(?: recipe)?$"#)
                && !line.recipeContains(#"^[\d½¼¾⅓⅔⅛⅜⅝⅞]"#) && clean.count < 80
            // An unpunctuated instruction can end in a batch name such as "cold foam".
            let action = line.recipeContains(#"^(?:\d+[\).]\s|step\s*\d|stir|add|steep|combine|mix|pour|whisk|heat|let|simmer|boil|blend|froth|grind|brew|serve|fill|strain|chill|shake|top|pull|dissolve|place|cool|warm|muddle|steam|bring|remove|scoop|drizzle|garnish|(?:(?:then|next|now)\s+)?finish\s+with(?=\s+\S))\b"#)
            let index = sections.count - 1
            // A source may supply a more specific cooking vocabulary.
            // A method cannot name a batch or a new ingredient just
            // because the object of the action is a syrup or sauce.
            let direction = action || (!explicitIngredients && !sections[index].name.isEmpty && recognizesStep(line))
            if !direction, !explicitIngredients || line.hasSuffix(":") || line.lowercased().hasPrefix("for "),
               partHeader, sections[index].hasDetails, line.hasSuffix(":") || line != clean || method {
                sections.append(RecipePart(name: clean.replacingOccurrences(of: "(?i) recipe$", with: "", options: .regularExpression)))
                method = false; explicitIngredients = true
            } else if sections.count > 1, line.hasSuffix(":"), clean.ingredientKey == sections[0].name.ingredientKey || clean.recipeContains(#"\b(latte|drink|tea|assembly)$"#) {
                sections.append(RecipePart(name: sections[0].name))
                method = false; explicitIngredients = true
            } else if direction || method {
                method = true; explicitIngredients = false
                let step = line.replacingOccurrences(of: #"(?i)^(?:step\s*)?\d+[.):]\s*"#, with: "", options: .regularExpression)
                if !step.isEmpty { sections[index].steps.append(step) }
            } else if sections[index].name.isEmpty && !explicitIngredients && !line.recipeContains(#"^[\d½¼¾⅓⅔⅛⅜⅝⅞]"#) {
                sections[index].name = String(clean.prefix(120))
            } else {
                let item = RecipePortion.parse(line)
                if item.amount == nil && line.recipeContains(#"^[\d½¼¾⅓⅔⅛⅜⅝⅞]"#) { warning = true }
                var row = item
                if row.amount != nil, row.name.last == "." { row.name.removeLast() }
                if let previous = sections[index].items.first(where: { $0.name.ingredientKey == row.name.ingredientKey }),
                   let old = previous.amount, let new = row.amount, old != new || row.unit != previous.unit {
                    result.warnings.append("Check both amounts for \(row.name).")
                }
                sections[index].items.append(row)
            }
        }
        result.drink = sections.removeFirst()
        for section in sections {
            if section.name.ingredientKey == result.drink.name.ingredientKey {
                result.drink.items += section.items
                result.drink.steps += section.steps
            } else if section.hasMethod {
                link(section, to: &result)
            } else {
                warning = true
                if !result.drink.items.contains(where: { $0.name.ingredientKey == section.name.ingredientKey }) {
                    result.drink.items.append(RecipePortion(name: section.name))
                }
            }
        }
        // Hosts often send a title, promotional copy and a URL in separate
        // attachments. None of those lines alone is proof of ingredients.
        if !result.source.isEmpty && !result.drink.hasMethod && result.components.isEmpty &&
            !result.drink.items.contains(where: { $0.amount != nil }) &&
            !text.recipeContains(#"(?m)^\s*(?:ingredients?|what you need|you(?:’|')ll need)\s*:?"#) {
            result.drink = RecipePart()
        }
        if !result.hasEvidence && !result.source.isEmpty { result.drink.name = "" }
        if warning { result.warnings.append("Check the original text for uncertain amounts or missing steps.") }
        return result
    }

    static func link(_ component: RecipePart, to result: inout RecipeImport) {
        let key = component.name.ingredientKey
        guard !key.isEmpty else { return }
        if let i = result.drink.items.firstIndex(where: { $0.name.ingredientKey == key && $0.componentID == nil }) {
            result.drink.items[i].componentID = component.id
        } else {
            result.drink.items.append(RecipePortion(name: component.name, componentID: component.id))
        }
        result.components.append(component)
    }
}

enum RecipeShareDestination: Equatable {
    case recipe, place, ask

    // The pause switch can turn off recipe intake without forwarding a
    // recipe caption or screenshot to the existing place search.
    func whenPaused(hasImage: Bool) -> Self {
        if self == .recipe || (self == .ask && hasImage) { return .recipe }
        return .place
    }

    static func decide(_ draft: RecipeImport, offeredURL: URL?, screenshot: Bool) -> Self {
        let link = offeredURL ?? URL(string: draft.source)
        let host = link?.host?.lowercased() ?? ""
        if host == "maps.apple.com" || host == "maps.app.goo.gl" || host == "goo.gl"
            || host.hasPrefix("maps.google.") || (host.contains("google.") && (link?.path.hasPrefix("/maps") == true)) {
            return .place
        }
        if draft.drink.items.contains(where: { $0.amount != nil }) && (draft.drink.hasMethod ||
            draft.drink.name.recipeContains(#"\b(latte|matcha|tea|coffee|brew|mocha|americano|cappuccino|drink|smoothie|syrup|foam)\b"#)) ||
            draft.sourceText.recipeContains(#"\b(recipe|ingredients|tbsp|tablespoons?|teaspoons?|tsp|how to make)\b"#) ||
            link?.path.recipeContains(#"/recipes?/"#) == true {
            return .recipe
        }
        if !screenshot && offeredURL == nil && draft.source.isEmpty && !draft.sourceText.contains("\n") { return .place }
        return .ask
    }
}
