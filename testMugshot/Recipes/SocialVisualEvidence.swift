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
                    section.ingredients.append("Double espresso")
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
