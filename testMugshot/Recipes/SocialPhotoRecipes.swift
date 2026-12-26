#if DEBUG
import Foundation

/// Keep the boundaries between pictures. A recipe card can have a method
/// on the following slide. An ingredient-by-ingredient story is a separate
/// format, with its own title, finish and order.
enum SocialPhotoRecipes {
    private struct Slide {
        let number: Int
        let rows: [String]

        init(_ evidence: SocialEvidence) {
            number = evidence.position
            rows = evidence.text.split(whereSeparator: \.isNewline).prefix(60).compactMap { line in
                let text = String(line).recipeTrim
                guard !text.isEmpty, text.count <= 180, !SocialVisualEvidence.isInterfaceLabel(text) else { return nil }
                return text.replacingOccurrences(of: #"^[•·–—-]\s*"#, with: "", options: .regularExpression)
            }
        }
    }

    static func read(_ caption: String, slides: [SocialEvidence]) -> [RecipeImport] {
        guard !slides.isEmpty, slides.count <= 10, slides.allSatisfy({ $0.text.utf8.count <= 3200 }),
              zip(slides, slides.dropFirst()).allSatisfy({ $0.position < $1.position }) else { return [] }
        let pages = slides.map(Slide.init)
        let intro = caption + "\n" + (pages.first?.rows.joined(separator: " ") ?? "")
        let syrup = intro.recipeContains(#"\bsyrups?\b"#)
        var parts: [RecipePart] = []
        for (index, slide) in pages.enumerated() {
            guard var part = card(slide.rows, syrup: syrup) else { continue }
            if index + 1 < pages.count, pages[index + 1].number == slide.number + 1 {
                let next = pages[index + 1].rows
                if let first = next.first, isAction(first), card(next, syrup: syrup) == nil {
                    part.steps += method(next)
                }
            }
            if syrup, part.hasMethod, caption.recipeContains(#"\bstrain after cooling\b"#),
               !part.steps.contains(where: { $0.recipeContains(#"\bstrain\b"#) }) {
                let storage = part.steps.last?.recipeGroups(#"^(.*?\bcool.*?)\s+and\s+(store .*)$"#) ?? []
                if storage.count == 2 {
                    part.steps.removeLast()
                    part.steps.append(sentence(storage[0]))
                    part.steps.append(sentence("Strain and " + storage[1]))
                } else {
                    part.steps.append("Strain after cooling.")
                }
            }
            guard !parts.contains(where: { $0.name.ingredientKey == part.name.ingredientKey }) else { continue }
            parts.append(part)
            if parts.count == 8 { break }
        }
        if !parts.isEmpty {
            return parts.map { part in
                var item = RecipeImport(drink: part)
                item.asComponent = part.name.recipeContains(#"\b(?:syrup|sauce|foam|mix)$"#)
                item.warn(part.hasMethod ? "Check the amounts and steps from the photos." : "The photos didn’t show clear steps. Check the ingredients.")
                return item
            }
        }
        if let recipe = sequence(caption, pages: pages) { return [recipe] }
        return []
    }

    private static func portion(_ raw: String) -> RecipePortion? {
        let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ,;™®©"))
            .replacingOccurrences(of: #"(?i)(\d|[½¼¾⅛⅓⅔])\s*c\.?\s+"#, with: "$1 cup ", options: .regularExpression)
        let item = RecipePortion.parse(line)
        guard item.amount != nil, !item.isMeasuredVessel, item.name.count <= 70,
              item.name.recipeContains(#"^[\p{L}][\p{L}\p{M} '’.-]{1,69}$"#),
              !item.name.recipeContains(#"^(?:minutes?|mins?|seconds?|hours?|degrees?|servings?|steps?)\b"#)
        else { return nil }
        return item
    }

    private static func card(_ rows: [String], syrup: Bool) -> RecipePart? {
        guard rows.count >= 3 else { return nil }
        for start in 1..<(rows.count - 1) {
            let heading = rows[start - 1]
            guard heading.recipeContains(#"^[\p{L}][\p{L} '&’.-]{1,49}$"#),
                  !heading.recipeContains(#"\b(?:ingredients?|method|directions|serves|www|https?)\b"#),
                  syrup || heading.recipeContains(#"\b(?:syrup|foam|latte|sauce|mocha|coffee|tea|matcha)$"#)
            else { continue }
            var items: [RecipePortion] = []
            for line in rows.dropFirst(start).prefix(24) {
                guard let item = portion(line) else { break }
                items.append(item)
            }
            guard items.count >= 2, items.contains(where: { !$0.unit.isEmpty }) else { continue }
            let suffix = syrup && !heading.recipeContains(#"\bsyrup$"#) ? " Syrup" : ""
            return RecipePart(name: heading.capitalized + suffix, items: items,
                              steps: method(Array(rows.dropFirst(start + items.count))))
        }
        return nil
    }

    private static func isAction(_ line: String) -> Bool {
        line.recipeContains(#"^(?:bring|heat|combine|stir|mix|add|simmer|boil|turn|bake|roast|toast|cook|grind|remove|mash|strain|steep|cool|let|keep|store|pour|brew|serve|blend|whisk|shake)\b"#)
    }

    private static func sentence(_ text: String) -> String {
        let phrase = text.recipeTrim
        guard !phrase.isEmpty else { return "" }
        let end = phrase.last.map { ".?!".contains($0) } == true ? "" : "."
        return phrase.prefix(1).uppercased() + phrase.dropFirst() + end
    }

    private static func method(_ rows: [String]) -> [String] {
        var steps = [String]()
        for line in rows.prefix(20) {
            let phrase = line.replacingOccurrences(of: #"(\d)(mins?\b)"#, with: "$1 $2", options: .regularExpression)
            if isAction(phrase) {
                steps.append(phrase)
            } else if let previous = steps.last, previous.count + phrase.count < 320 {
                if phrase.recipeContains(#"^(?:at \d|for \d|until |stirring |over |then |and )"#) {
                    let prior = previous.replacingOccurrences(of: #"\s+(?:il|in|at)$"#, with: "", options: .regularExpression)
                    steps[steps.count - 1] = prior + (phrase.recipeContains("^stirring ") ? ", " : " ") + phrase
                } else if phrase.recipeContains(#"^preheated oven\.?$"#), previous.recipeContains(#"^bake .+ at \d"#) {
                    steps[steps.count - 1] = previous.replacingOccurrences(of: " at ", with: " in a preheated oven at ")
                }
            }
        }
        return steps.map(sentence)
    }

    private static func sequence(_ caption: String, pages: [Slide]) -> RecipeImport? {
        guard pages.count >= 3, let title = caption.split(whereSeparator: \.isNewline).first.map(String.init)?.recipeTrim,
              title.recipeContains(#"^[\p{L}][\p{L} '&’.-]{1,59}\b(?:latte|coffee|frappe|mocha|matcha|tea|cold brew)$"#),
              let last = pages.last, last.rows.joined(separator: " ").ingredientKey.hasSuffix(title.ingredientKey)
        else { return nil }
        var part = RecipePart(name: title.capitalized)
        var hasAction = false
        var gaps = false
        for (index, slide) in pages.dropLast().enumerated() {
            if slide.number != index + 1 { gaps = true }
            // A brand printed on a container is often above the recipe text.
            let rows = slide.rows.filter { !($0.count <= 10 && $0.count > 1 && $0 == $0.uppercased() && $0.recipeContains("^[A-Z]+$")) }
            guard (1...5).contains(rows.count) else { gaps = true; continue }
            let actions = rows.filter { $0.recipeContains(#"^(?:blend|shake|whisk|stir|mix|froth)\.?$"#) }
            let field = rows.filter { !actions.contains($0) }.joined(separator: " ")
                .replacingOccurrences(of: #"(?i)^(?:if you |then )?(?:add|pour in|use|top with)\s+"#, with: "", options: .regularExpression)
            if let item = storyItem(field) {
                part.items.append(item)
                let verb = item.name.recipeContains(#"\bfoam$"#) && hasAction ? "Top with " : "Add "
                let name = field.lowercased()
                let description: String
                switch item.unit {
                case "pinch", "dash": description = "a " + item.unit + " of " + item.name
                default: description = item.amount == nil && !item.unit.isEmpty ? item.name : name
                }
                part.steps.append(sentence(verb + description))
            } else if !field.isEmpty { gaps = true }
            if !actions.isEmpty {
                part.steps += actions.map(sentence)
                hasAction = true
            }
        }
        guard hasAction, part.items.count >= 3, part.items.contains(where: { $0.amount != nil }),
              part.items.contains(where: { $0.name.recipeContains(#"\b(?:coffee|espresso|matcha|tea|cold brew)\b"#) })
        else { return nil }
        var result = RecipeImport(drink: part)
        result.warn(gaps ? "Check the order and any missing ingredients in the photos." :
                        "Check the order. Some amounts weren’t shown clearly in the photos.")
        return result
    }

    private static func storyItem(_ field: String) -> RecipePortion? {
        var line = field.lowercased()
        guard line.count <= 85, line.recipeContains(#"\b(?:salt|milk|coffee|espresso|cream|syrup|honey|butter|matcha|tea|ice|cinnamon|vanilla|sugar|foam|water|cold brew|cocoa|chocolate)\b"#),
              !line.recipeContains(#"\b(?:follow|sponsored|shop|comment|discount|link|brand)\b"#) else { return nil }
        if let item = portion(line) { return item }
        if line.recipeContains(#"^double (?:shot of )?espresso$"#) {
            return RecipePortion(name: "espresso", amount: 2, unit: "shots")
        }
        let units = line.recipeGroups(#"^(?:a )?(tbsp|tsp|pinch|dash|cup|oz|ml) (?:of )?(.+)$"#)
        if units.count == 2 { line = units[1] }
        guard line.recipeContains(#"^[a-z][a-z ’'-]{1,55}$"#) else { return nil }
        return RecipePortion(name: line, unit: units.first ?? "")
    }
}
#endif
