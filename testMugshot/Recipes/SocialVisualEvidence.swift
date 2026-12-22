#if DEBUG
import Foundation

/// The text recognizer returns one line per visual row. Recover only explicit
/// relationships. Never join a handle to a drink from another frame.
enum SocialVisualEvidence {
    static func isInterfaceLabel(_ line: String) -> Bool {
        line.recipeContains(#"^\d{1,2}:\d{2}(?:\s?[ap]m)?$"#) ||
        line.recipeContains(#"^\d+(?:[.,]\d+)?[km]?(?:\s+(?:likes?|comments?|shares?|views?|saves?|followers?))?$"#)
    }

    static func overlays(in text: String) -> [SocialCafe] {
        guard text.utf8.count <= RecipeReader.limit else { return [] }
        let rows = text.split(whereSeparator: \.isNewline).prefix(100).map { String($0).recipeTrim }
        var result: [SocialCafe] = []
        for (order, line) in zip(rows, rows.dropFirst()) {
            guard order.count <= 76, line.count <= 84,
                  order.recipeContains(#"^[\p{L}][\p{L} '&’-]{1,64}\b(?:latte|matcha|mocha|espresso|cappuccino|cold brew|cortado)$"#),
                  !order.recipeContains(#"\b(?:recipe|how to|follow|make|buy|giveaway|link in)\b"#),
                  let name = line.recipeGroups(#"^@\s+([\p{L}][\p{L}\p{N} ’'&.-]{1,68})$"#).first
            else { continue }
            result.append(.init(name: name, tip: order))
        }
        return result
    }

    private struct Section {
        var header: String
        var ingredients = [String]()
        var steps = [String]()
        var yield = ""
        var lines: [String] {
            [header] + ingredients + (yield.isEmpty ? [] : [yield]) + (steps.isEmpty ? [] : ["Method:"] + steps)
        }
    }

    /// Preserve measured ingredients listed after a preparation instruction.
    /// Only restructure a single, explicitly titled list with no unknown rows.
    static func listedRecipe(_ input: String) -> [String]? {
        guard input.utf8.count <= 8_192 else { return nil }
        let rows = input.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
        guard (4...65).contains(rows.count), let first = rows.first,
              let title = first.recipeGroups(#"^Recipe for ([\p{L}][\p{L}0-9 '&’-]{0,65}\b(?:syrup|mix|foam|sauce|concentrate|latte|mocha|coffee|tea))\s*:$"#).first
        else { return nil }
        var section = Section(header: title)
        for row in rows.dropFirst() where !row.isEmpty && !row.hasPrefix("#") {
            guard row.count <= 512, !row.recipeContains(#"https?:|www\.|@"#) else { return nil }
            let value = row.replacingOccurrences(of: #"^[*•–-]\s*"#, with: "", options: .regularExpression)
            if row != value, RecipePortion.parse(value).amount != nil {
                section.ingredients.append(value)
            } else if value.recipeContains(#"^(?:simmer|heat|whisk|combine|stir|mix|cool|bring|pour|brew|add|blend|store)\b"#) {
                section.steps.append(value)
            } else { return nil }
        }
        guard section.ingredients.count >= 2, !section.steps.isEmpty else { return nil }
        return section.lines
    }

    /// Some senders flatten bullet lists into one line. Only recover an
    /// explicitly titled drink with separate amounts and preparation steps.
    static func compactDrink(_ input: String) -> [String]? {
        guard input.utf8.count <= 8_192 else { return nil }
        let body = input.prefix { $0 != "#" }
        let pieces = body.split(maxSplits: 65) { $0 == "*" || $0 == "•" }
        guard (4...65).contains(pieces.count), let first = pieces.first else { return nil }
        let title = #"^([\p{L}][\p{L}0-9 '&’-]{0,72}\b(?:latte|cold brew|cappuccino|matcha|mocha|coffee|tea)\s*:)$"#
        let intro = String(first).recipeTrim
        guard let header = intro.split(whereSeparator: \.isNewline).last else { return nil }
        let heading = String(header).recipeTrim
        let wholeIntro = intro.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let repeated = #"^([\p{L}][\p{L}0-9 '&’-]{0,72}\b(?:latte|cold brew|cappuccino|matcha|mocha|coffee|tea))\b.{1,450}\1\s*:$"#
        guard let drink = wholeIntro.recipeGroups(repeated).first.map({ $0 + ":" }) ??
                heading.recipeGroups(title).first else { return nil }
        var rows = [drink]
        for item in pieces.dropFirst() {
            var row = String(item).recipeTrim
            guard row.count <= 512,
                  !row.recipeContains(#"\b(?:latte|cold brew|cappuccino|matcha|mocha|coffee|tea)\s*:$"#)
            else { return nil }
            if let batch = row.recipeGroups(#"(Homemade\s+[\p{L}0-9 '&’-]{1,62}\b(?:mix|syrup|foam|sauce|concentrate)\s*:)$"#).first {
                let previous = String(row.dropLast(batch.count)).recipeTrim
                if !previous.isEmpty { rows.append("* " + previous) }
                rows.append(batch)
                continue
            }
            row = row.replacingOccurrences(of: #"(?i)(?:\s*Enjoy!|\s+#\S+.*)$"#, with: "", options: .regularExpression)
            if !row.isEmpty { rows.append("* " + row) }
        }
        guard var result = interleaved(rows) else { return nil }
        if String(intro.dropLast(drink.count)).recipeContains(#"\bmilk frother\b"#) {
            result.insert("Equipment: Milk frother", at: 1)
        }
        return result
    }

    /// Keep a city and names only when a coffee heading is followed by
    /// multiple distinct, explicitly separated recommendations. A tagged
    /// business can suggest a name for review. Never pass handles to Maps.
    static func inlineRoundup(_ input: String) -> [SocialCafe] {
        guard input.utf8.count <= 8_192 else { return [] }
        let rows = input.split(maxSplits: 26) { character in
            character.unicodeScalars.contains { $0.properties.isEmojiPresentation }
        }
        guard (3...26).contains(rows.count), let heading = rows.first, heading.count <= 180 else { return [] }
        let lead = String(heading).recipeTrim
        let city = lead.recipeGroups(#"^(?:my (?:favorite|favourite) )?(?:coffee shops|coffee spots|cafes|coffee crawl) in ([\p{L} .’'-]{2,54}?)[.!?]*$"#).first
            ?? lead.recipeGroups(#"\bliving in ([\p{L} .’'-]{2,54}?) and .{0,50}\b(?:coffee shops|coffee spots|cafes)\b"#).first
        guard let city, !city.recipeTrim.isEmpty else { return [] }
        var seen = Set<String>()
        var results = [SocialCafe]()
        for row in rows.dropFirst() {
            let body = row.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard body.utf8.count <= 720 else { continue }
            let parts = body.recipeGroups(#"^(@?[\p{L}][\p{L}0-9 ’'&.-]{1,66})\s+[-–—]\s+(.{2,400})$"#)
            guard parts.count == 2, !parts[1].recipeContains(#"https?:|www\.|@"#) else { continue }
            var name = parts[0].recipeTrim
            if name.hasPrefix("@") {
                let words = name.recipeGroups(#"^@([a-z]{3,18})and([a-z]{3,18})(?:cafe|coffee(?:roasters)?|roasters)$"#)
                if words.count == 2 {
                    name = words.map(\.capitalized).joined(separator: " & ")
                } else if name.recipeContains(#"^@[\p{L}][\p{L}0-9 ’'&.-]+ (?:coffee|cafe|roasters)$"#) {
                    name.removeFirst()
                } else { continue }
            }
            guard !name.recipeContains(#"\b(?:hotel|bar|restaurant|follow|discount|link|promo)\b"#),
                  seen.insert(name.ingredientKey).inserted else { continue }
            let area = parts[1].recipeGroups(#"\b(?:a|an)\s+((?-i:[A-Z][\p{L}]+(?:\s+[A-Z][\p{L}]+){0,3}))\s+staple\b"#).first
            var stop = SocialCafe(name: name, city: city.recipeTrim, area: area ?? "",
                                  tip: String(parts[1].prefix(220)))
            stop.requiresLocationConfirmation = true
            results.append(stop)
        }
        return (2...24).contains(results.count) ? results : []
    }

    /// A scrolling caption can interleave instructions, ingredients, reuse
    /// amounts and a separate batch. Preserve original numerical spellings.
    static func interleaved(_ input: [String]) -> [String]? {
        let title = #"^[\p{L}][\p{L}0-9 '&’-]{0,72}\b(?:latte|cold brew|cappuccino|matcha|mocha|coffee|tea)\s*:$"#
        guard let start = input.firstIndex(where: { $0.recipeContains(title) }) else { return nil }
        var section = Section(header: String(input[start].dropLast()))
        var output = [String]()
        var rows = [String]()
        for raw in input.dropFirst(start + 1) where raw.count <= 512 {
            if raw.recipeContains(title) { return nil } // Avoid merging different recipes.
            if isInterfaceLabel(raw) || raw.recipeContains(#"^(?:#|@|find related content|search$|add comment|https?://)"#) { continue }
            let bullet = raw.recipeContains(#"^[*•–-]"#)
            let line = raw.replacingOccurrences(of: #"^[*•–-]\s*"#, with: "", options: .regularExpression)
            if !bullet, let last = rows.last,
               (last.recipeContains(#"\b(?:of|to the|add\.?|for)$"#) || last.recipeContains(#"\([^)]*$"#)),
               last.count + line.count < 512, !line.hasSuffix("mix:") {
                let prefix = last.recipeContains(#"\badd\.$"#) ? String(last.dropLast()) : last
                rows[rows.endIndex - 1] = prefix + " " + line
            } else { rows.append(line) }
        }
        var seen = Set<String>()
        for raw in rows {
            var row = raw
            if let header = row.recipeGroups(#"^(?:homemade\s+|for (?:the )?)?(.{2,65}\b(?:mix|syrup|foam|sauce|concentrate))\s*:$"#).first {
                guard seen.insert(header.ingredientKey).inserted else { continue }
                output += section.lines
                section = Section(header: header + ":")
                continue
            }
            let yield = row.recipeGroups(#"\s*\((?:enough for|makes)\s*(~?[0-9]{1,4}\s+[\p{L} ]{2,30})\)$"#)
            if let amount = yield.first {
                section.yield = "Makes " + amount
                row = String(row.prefix(while: { $0 != "(" })).recipeTrim
            }
            if row.recipeContains(#"^(?:meanwhile,?\s+)?(?:brew|pull|mix|stir|give|pour|whisk|shake|add|froth|fill|combine|heat|blend)\b"#) {
                section.steps.append(row)
                if row.recipeContains(#"\bdouble shot of espresso\b"#) {
                    section.ingredients.append("2 shots espresso")
                }
                if row.recipeContains(#"\bover ice\b"#), !section.ingredients.contains(where: { $0.recipeContains(#"^ice\b"#) }) {
                    section.ingredients.append("Ice")
                }
                guard let embedded = row.recipeGroups(#"\badd(?: to)?\s+([\d½¼¾].+)$"#).first else { continue }
                row = embedded.replacingOccurrences(of: #"(?i)\s+so (?:it|they)\b.*$"#, with: "", options: .regularExpression)
            }
            let variation = row.recipeGroups(#"^(.+?)\s+\((?:use\s+)?([0-9½¼¾].*(?:milder|sweeter|stronger|optional|less sweet).*)\):?$"#)
            if variation.count == 2 { row = variation[0] + " (" + variation[1] + ")" }
            if row.recipeContains(#"^(?:[0-9½¼¾⅓⅔⅛]|a pinch of |ice\b|double espresso)"#),
               !section.ingredients.contains(where: { $0.ingredientKey == row.ingredientKey }) {
                section.ingredients.append(row)
            }
        }
        output += section.lines
        guard output.contains("Method:"), output.count >= 5 else { return nil }
        return output
    }
}
#endif
