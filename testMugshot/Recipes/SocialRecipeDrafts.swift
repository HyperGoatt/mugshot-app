#if DEBUG
import Foundation

/// Explicit recipe structures that can be recovered without guessing missing
/// values. These are review drafts even when some measurements are clear.
enum SocialRecipeDrafts {
    static func read(source: String, caption: String, evidence: [SocialEvidence]) -> [RecipeImport]? {
        guard caption.utf8.count <= 8192, evidence.count <= 80 else { return nil }
        var drafts = [RecipeImport]()
        if evidence.first?.kind == .slide, evidence.allSatisfy({ $0.kind == .slide }) {
            drafts = SocialPhotoRecipes.read(caption, slides: evidence)
        }
        if drafts.isEmpty, caption.recipeContains(#"\brecipe\b"#), caption.contains("-") {
            drafts = collection(caption)
        }
        if drafts.isEmpty, caption.count <= 240, let syrup = spokenBatch(evidence) {
            drafts = [syrup]
        }
        guard !drafts.isEmpty else { return nil }
        let handle = URL(string: source)?.pathComponents.first { $0.hasPrefix("@") } ?? ""
        for i in drafts.indices {
            drafts[i].source = source
            drafts[i].creator = handle
        }
        return drafts
    }

    /// On a collapsed post only an explicit section header followed by a
    /// list may start a new drink. Keep numeric ranges inside the prior step.
    private static func collection(_ text: String) -> [RecipeImport] {
        let pattern = #"(?i)(?<![\p{L}\d])((?:[\p{L}][\p{L}'’-]{1,21}\h+){0,4}(?:latte|mocha|coffee|affogato|matcha|cold brew|americano|cappuccino|espresso tonic|frappe|tea|macchiato))[\p{Z}\p{S}\p{M}\s]{1,18}(?:simple\s+)?recipe[\p{Z}\p{S}\p{M}\s]{0,18}:\s*(?=[-•–])"#
        guard let titles = try? NSRegularExpression(pattern: pattern) else { return [] }
        let headers = titles.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard (2...8).contains(headers.count) else { return [] }
        var recipes = [RecipeImport]()
        for (index, header) in headers.enumerated() {
            guard let name = Range(header.range(at: 1), in: text),
                  let begin = Range(header.range, in: text)?.upperBound else { return [] }
            let end = index + 1 == headers.count ? text.endIndex :
                Range(headers[index + 1].range, in: text)?.lowerBound ?? text.endIndex
            let body = String(text[begin..<end])
                .replacingOccurrences(of: #"(?is)(?:\s+(?:that['’]s it\b|enjoy\b|sounds crazy\b|follow (?:me|for)\b)|\s*#).*"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)\bhalf\s*[-–]\s*(?=1\s*oz)"#, with: "½–", options: .regularExpression)
                .replacingOccurrences(of: #"\(\s*-\s*([^()]+)\)"#, with: " • Optional, $1", options: .regularExpression)
                .replacingOccurrences(of: #"(?:^|\s+)[-•–]\s*(?=[\p{L}\d½¼¾])"#, with: "\n", options: .regularExpression)
            let lines = body.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }.filter { !$0.isEmpty }
            guard (2...24).contains(lines.count), lines.allSatisfy({ $0.count <= 500 }),
                  let draft = serving(String(text[name]).capitalized, rows: lines),
                  !recipes.contains(where: { $0.drink.name.ingredientKey == draft.drink.name.ingredientKey }) else { return [] }
            recipes.append(draft)
        }
        return recipes
    }

    private static func sentence(_ phrase: String) -> String {
        let cleaned = phrase.recipeTrim
        return cleaned.prefix(1).uppercased() + cleaned.dropFirst() +
            (cleaned.last.map { ".!?".contains($0) } == true ? "" : ".")
    }

    /// Two printed units for the same portion describe a single ingredient.
    /// Keep the first unit in the list and both in the original instruction.
    private static func measured(_ field: String) -> RecipePortion? {
        let line = field
            .replacingOccurrences(of: #"(?i)\b(ml|oz|g|cups?|tbsp)\s*/\s*[\d.]+\s*(?:ml|oz|g|cups?|tbsp)\b"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bof your\s+"#, with: "of ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " .,!"))
        let item = RecipePortion.parse(line)
        guard item.amount != nil, item.name.recipeContains(#"^[\p{L}][\p{L} '’-]{1,48}$"#),
              !item.name.recipeContains(#"^(?:minutes?|hours?|seconds?|min|cycles|times|steps?|days?)\b"#) else { return nil }
        return item
    }

    private static func serving(_ title: String, rows: [String]) -> RecipeImport? {
        var part = RecipePart(name: title)
        var batch: RecipePart?
        var sawAction = false
        func include(_ item: RecipePortion) {
            guard !part.items.contains(where: { $0.name.ingredientKey == item.name.ingredientKey }) else { return }
            part.items.append(item)
        }

        // A named preparation made before the espresso belongs to the batch,
        // while its serving range belongs to the drink.
        var first = 0
        if let citrus = rows.first?.recipeGroups(#"^peel (?:an?|one) ([a-z]+) and cover the peels .*\b1:1\b.*\bsugar\b"#).first,
           let index = rows.firstIndex(where: { $0.recipeContains(#"^brew .+\bover .+\boleo saccharum\b"#) }), index > 0 {
            let item = RecipePart(name: citrus.capitalized + " Oleo Saccharum",
                                  items: [.init(name: citrus + " peels", amount: 1, unit: "part"),
                                          .init(name: "sugar", amount: 1, unit: "part")],
                                  steps: rows.prefix(index).map(sentence))
            let range = rows[index].recipeGroups(#"over ([\d½¼¾.]+(?:[–-][\d.]+)?\s*(?:oz|ml)) of oleo saccharum"#).first
            include(.init(name: item.name, unit: range ?? "", componentID: item.id))
            batch = item
            first = index
        } else if let list = rows.first?.recipeGroups(#"^(?:add to (?:a |the )?blender|blend):\s*(.+)$"#).first,
                  let finish = rows.firstIndex(where: { $0.recipeContains(#"^blend\b"#) }), finish == 1,
                  let last = rows.dropFirst(2).compactMap({ $0.recipeGroups(#"^top (?:it )?with (?:your |the )?([\p{L} '’-]{2,36} (?:cream|foam))\b"#).first }).first {
            let items = list.split(separator: ",").compactMap { measured(String($0)) }
            if items.count >= 2 {
                let item = RecipePart(name: last.capitalized, items: items, steps: rows.prefix(2).map(sentence))
                include(.init(name: item.name, componentID: item.id))
                batch = item
                first = 2
            }
        }

        for row in rows.dropFirst(first) {
            let plain = row.replacingOccurrences(of: #"(?i)^optional,\s*"#, with: "", options: .regularExpression)
            if let item = measured(plain) {
                include(item)
                part.steps.append(sentence("Add " + plain))
                continue
            }
            let double = plain.recipeContains(#"\bdouble (?:shot of )?espresso\b"#)
            if double { include(.init(name: "espresso", amount: 2, unit: "shots")) }
            if plain.recipeContains(#"\bice\b(?! cream)"#) { include(.init(name: "ice")) }
            if let fruit = plain.recipeGroups(#"^cover ([\p{L} ]{2,30} peels) with sugar"#).first {
                include(.init(name: fruit))
                include(.init(name: "sugar"))
            }
            let action = plain.recipeContains(#"^(?:peel|cover|let|brew|pour|add|blend|mix|torch|blow torch|stir|shake|garnish|serve|top|whisk|steam|froth)\b"#)
            guard action || double else { continue }
            sawAction = true
            let fields = plain.replacingOccurrences(of: #"(?i)^(?:add to (?:a |the )?blender:\s*|add |pour in |garnish with )"#,
                                                    with: "", options: .regularExpression)
                .components(separatedBy: CharacterSet(charactersIn: ",&"))
            for field in fields {
                let value = field.components(separatedBy: "pour in ").last?.recipeTrim ?? ""
                if let item = measured(value) { include(item) }
                else if value.recipeContains(#"^(?:flaky |sea )?salt$|^(?:ground )?cinnamon(?: powder)?$"#) { include(.init(name: value)) }
            }
            part.steps.append(sentence(action ? row : "Add " + row))
        }
        guard sawAction, part.items.count >= 2, part.items.contains(where: { $0.amount != nil }),
              part.hasMethod else { return nil }
        var result = RecipeImport(drink: part, components: batch.map { [$0] } ?? [])
        result.warn("Check this recipe’s amounts and steps from the caption.")
        return result
    }

    /// A frame title alone is not evidence of a recipe. Require the narrator
    /// to name that same batch, report a time and say the sugar measure.
    private static func spokenBatch(_ evidence: [SocialEvidence]) -> RecipeImport? {
        let frames = evidence.filter { $0.kind == .frame && (0...10).contains($0.position) && $0.text.utf8.count <= 160 }
        guard !frames.isEmpty else { return nil }
        let words = evidence.filter { $0.kind == .speech && $0.text.utf8.count <= 8192 }.map(\.text).joined(separator: " ")
        let normalized = words.ingredientKey.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " coffee syrup", with: " syrup")
        guard words.utf8.count <= 8192,
              let title = frames.map({ $0.text.ingredientKey }).first(where: {
                  $0.recipeContains(#"^[\p{L} '’-]{2,58} syrup$"#) && normalized.contains($0)
              }),
              let time = words.recipeGroups(#"\bsimmer\b[^.!?\d]{0,56}\b([1-9]\d? minutes?)\b"#).first,
              let sugar = words.recipeGroups(#"\badd ((?:a|one|two|\d{1,2}(?:/\d)?) cups?) of (?:brown |white |cane )?sugar\b"#).first,
              words.recipeContains(#"\bdissolve\b"#)
        else { return nil }
        let kind = ["brown sugar", "cane sugar", "white sugar"].first { title.contains($0) && words.recipeContains($0) } ?? "sugar"
        let amount = sugar.lowercased()
            .replacingOccurrences(of: #"^(?:a|one)\s"#, with: "1 ", options: .regularExpression)
            .replacingOccurrences(of: #"^two\s"#, with: "2 ", options: .regularExpression)
        let sweetener = RecipePortion.parse(amount + " " + kind)
        guard sweetener.amount != nil else { return nil }
        var part = RecipePart(name: title.capitalized)
        let flavor = title.dropLast(" syrup".count).description
            .replacingOccurrences(of: kind, with: "").replacingOccurrences(of: #"\bvanilla\b"#, with: "", options: .regularExpression).recipeTrim
        guard !flavor.isEmpty, flavor.split(separator: " ").count <= 3 else { return nil }
        part.items = [.init(name: flavor)]
        let water = words.recipeContains(#"(?:^|[.!?]\s+|add |with )water[.!?,]"#)
        if water { part.items.append(.init(name: "water")) }
        part.items.append(sweetener)
        let fruit = water ? " the \(flavor) mixture with water" : ""
        part.steps = ["Simmer\(fruit) for about \(time)."]
        if words.recipeContains(#"\bmashing\b"#) { part.steps.append("Mash the mixture.") }
        part.steps.append("Add the \(kind) and let it dissolve.")
        if words.recipeContains(#"simmer[^.!?]{0,36}thicken"#) { part.steps.append("Simmer until thickened.") }
        if title.contains("vanilla") && words.recipeContains(#"\badd a dash of vanilla\b"#) {
            part.items.append(.init(name: "vanilla", unit: "a dash"))
            part.steps.append("Add a dash of vanilla.")
        }
        if let juice = words.recipeGroups(#"\b(?:a little |a )squeeze of (lemon|lime|orange) juice\b"#).first {
            part.items.append(.init(name: juice + " juice", unit: "a squeeze"))
            part.steps.append("Add a squeeze of \(juice) juice.")
        }
        if words.recipeContains(#"\b(?:let|leave)\b[^.!?]{0,12}\bcool\b"#) { part.steps.append("Let cool.") }
        var draft = RecipeImport(drink: part, asComponent: true)
        draft.warn(water ? "Check the fruit and water amounts in the original video." :
                    "Check the amount of \(flavor) and any missing ingredients against the video.")
        return draft
    }
}
#endif
