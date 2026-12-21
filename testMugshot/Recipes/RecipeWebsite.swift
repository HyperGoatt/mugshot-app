import Foundation

extension RecipeReader {
    private typealias Object = [String: Any]

    /// Parse structured Recipe objects, preserving order and boundaries. Do not run
    /// page scripts or fetch media advertised by the page.
    static func website(_ html: String, source: String) -> [RecipeImport] {
        guard html.utf8.count <= 2_000_000 else { return [] }
        let pattern = #"(?is)<script\b[^>]*\btype\s*=\s*["']application/ld\+json(?:;[^"']*)?["'][^>]*>(.*?)</script\s*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var candidates: [RecipeImport] = []
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)).prefix(24) {
            guard let range = Range(match.range(at: 1), in: html),
                  let root = try? JSONSerialization.jsonObject(with: Data(html[range].utf8)) else { continue }
            var objects = (root as? [Object]) ?? [root as? Object ?? [:]]
            for object in objects { objects += (object["@graph"] as? [Object]) ?? [] }
            for node in objects.prefix(100) {
                let types = (node["@type"] as? [String]) ?? [node["@type"] as? String ?? ""]
                guard types.contains(where: { $0.lowercased().split(separator: "/").last == "recipe" }),
                      let name = node["name"] as? String else { continue }
                let author = (node["author"] as? [Object])?.first ?? node["author"] as? Object
                var recipe = RecipeImport(source: canonical(source) ?? "",
                                          creator: author?["name"] as? String ?? node["author"] as? String ?? "")
                recipe.drink.name = String(cleanRecipeText(name).prefix(120))
                let rawIngredients = (node["recipeIngredient"] as? [String])
                    ?? (node["recipeIngredient"] as? String)?.components(separatedBy: .newlines) ?? []
                recipe.drink.yield = node["recipeYield"] as? String ?? ""
                var groups: [(name: String, ingredients: [RecipePortion])] = []
                for item in rawIngredients.prefix(160) {
                    let value = cleanRecipeText(item)
                    guard !value.isEmpty else { continue }
                    if value.hasSuffix(":") {
                        let title = value.recipeGroups(#"^(?:for (?:the )?)?(.+):$"#).first ?? value
                        groups.append((title, []))
                    } else if groups.isEmpty {
                        recipe.drink.items.append(.parse(value))
                    } else {
                        groups[groups.count - 1].ingredients.append(.parse(value))
                    }
                }
                let steps = node["recipeInstructions"]
                let entries: [Any] = steps as? [Any] ?? [steps as Any]
                var batches: [Int: RecipePart] = [:]
                for entry in entries.prefix(160) {
                    let object = entry as? Object
                    let title = cleanRecipeText(object?["name"] as? String ?? "")
                        .replacingOccurrences(of: #"(?i)^(?:make|prepare|for)\s+(?:the\s+)?|:$"#,
                                              with: "", options: .regularExpression).recipeTrim
                    let lines = instructionLines(entry)
                    if let i = groups.firstIndex(where: { $0.name.ingredientKey == title.ingredientKey }),
                       !lines.isEmpty, title.recipeContains(#"\b(foam|syrup|cream|sauce|topping|puree|concentrate|compote|base)$"#) {
                        let group = groups[i]
                        batches[i, default: RecipePart(name: group.name, items: group.ingredients)].steps += lines
                    } else {
                        recipe.drink.steps += lines
                    }
                }
                // The serving amount can be in another group, before or after
                // the batch. Resolve links only after every drink row exists.
                for (i, group) in groups.enumerated() where batches[i] == nil {
                    recipe.drink.items += group.ingredients
                    if group.name.recipeContains(#"\b(foam|syrup|sauce|cream)$"#) {
                        recipe.warnings.append("Check which ingredients belong to \(group.name).")
                    }
                }
                for i in batches.keys.sorted() {
                    if let batch = batches[i] { link(batch, to: &recipe) }
                }
                guard recipe.canSave else { continue }
                recipe.sourceText = String(([name] + rawIngredients + instructionLines(steps)).joined(separator: "\n").prefix(limit))
                if !candidates.contains(where: { $0.sourceText == recipe.sourceText }) { candidates.append(recipe) }
                if candidates.count == 12 { return candidates }
            }
        }
        if candidates.isEmpty {
            let visible = html.replacingOccurrences(of: #"(?is)<(script|style|nav|footer|aside)\b[^>]*>.*?</\1\s*>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: #"(?s)<!--.*?-->"#, with: "", options: .regularExpression)
            let cards = markedRecipes(visible, source: source)
            if !cards.isEmpty { return cards }
            let article = visible.recipeGroups(#"(?is)<article\b[^>]*>(.*?)</article>"#).first ?? visible
            let readable = article.replacingOccurrences(of: #"(?i)</?(?:br|h[1-6]|div|li|p|ul|ol)\b[^>]*>"#, with: "\n", options: .regularExpression)
            let lines = cleanRecipeText(readable)
            if let block = lines.recipeGroups(#"(?ims)^ingredients\s*:?\s*\n(.{1,6000}?)\n(?:method|instructions|directions)\s*:?\s*\n(.{1,8000})"#).first,
               let title = visible.recipeGroups(#"(?is)<h1[^>]*>(.*?)</h1>"#).first {
                let steps = lines.recipeGroups(#"(?ims)^(?:method|instructions|directions)\s*:?\s*\n(.{1,8000})"#).first ?? ""
                var draft = read(cleanRecipeText(title) + "\nIngredients\n" + block + "\nSteps\n" + steps, source: source)
                draft.warnings.append("Check the ingredients and steps against the page.")
                if draft.canSave { candidates.append(draft) }
            }
        }
        return candidates
    }

    /// Read the Recipe properties visible in a page without executing a script.
    /// Bound both the scan and each property. An unfinished card never borrows
    /// another card's ingredients or instructions.
    private static func markedRecipes(_ html: String, source: String) -> [RecipeImport] {
        guard html.localizedCaseInsensitiveContains("schema.org/Recipe"),
              html.localizedCaseInsensitiveContains("recipeIngredient"),
              let tags = try? NSRegularExpression(pattern: #"<(/?)([a-zA-Z][a-zA-Z0-9:-]{0,64})\b[^>]{0,2048}>"#)
        else { return [] }
        let text = html as NSString
        var results: [RecipeImport] = []
        var recipe = RecipeImport()
        var root = "", level = 0, seen = 0
        var field: (key: String, tag: String, start: Int, depth: Int)?
        var original: [String] = []

        func add(_ key: String, _ raw: String) {
            let lines = key == "recipeinstructions"
                ? raw.replacingOccurrences(of: #"(?i)</?(?:br|li|p)\b[^>]*>"#, with: "\n", options: .regularExpression)
                    .components(separatedBy: .newlines) : [raw]
            for line in lines.prefix(160) {
                let value = cleanRecipeText(line).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !value.isEmpty, value.count <= 1024, original.count < 325 else { continue }
                switch key {
                case "name" where recipe.drink.name.isEmpty: recipe.drink.name = String(value.prefix(120))
                case "author" where recipe.creator.isEmpty: recipe.creator = String(value.prefix(120))
                case "recipeyield": recipe.drink.yield = value
                case "recipeingredient" where recipe.drink.items.count < 160: recipe.drink.items.append(.parse(value))
                case "recipeinstructions" where recipe.drink.steps.count < 160: recipe.drink.steps.append(value)
                default: continue
                }
                original.append(value)
            }
        }

        tags.enumerateMatches(in: html, range: NSRange(location: 0, length: text.length)) { match, _, stop in
            seen += 1
            guard let match, results.count < 12, seen < 40_000 else { stop.pointee = true; return }
            let tag = text.substring(with: match.range(at: 2)).lowercased()
            if match.range(at: 1).length > 0 {
                if let current = field, current.tag == tag {
                    if current.depth == 1 {
                        let count = match.range.location - current.start
                        if (1...limit).contains(count) {
                            add(current.key, text.substring(with: NSRange(location: current.start, length: count)))
                        }
                        field = nil
                    } else { field?.depth -= 1 }
                }
                guard tag == root else { return }
                level -= 1
                if level == 0 {
                    recipe.sourceText = String(original.joined(separator: "\n").prefix(limit))
                    if recipe.canSave, !recipe.drink.items.isEmpty,
                       !results.contains(where: { $0.sourceText == recipe.sourceText }) { results.append(recipe) }
                    root = ""
                    field = nil
                }
                return
            }

            let markup = text.substring(with: match.range)
            if markup.localizedCaseInsensitiveContains("itemtype"),
               markup.recipeContains(#"\sitemtype\s*=\s*["']https?://(?:www\.)?schema\.org/Recipe/?["']"#) {
                root = tag
                level = 1
                field = nil
                original = []
                recipe = RecipeImport(source: canonical(source) ?? "")
                return
            }
            guard !root.isEmpty else { return }
            if root == tag { level += 1 }
            if field?.tag == tag { field?.depth += 1 }
            guard field == nil, markup.localizedCaseInsensitiveContains("itemprop"),
                  let key = markup.recipeGroups(#"\sitemprop\s*=\s*["'](name|author|recipeYield|recipeIngredient|recipeInstructions)["']"#).first?.lowercased()
            else { return }
            if let value = markup.recipeGroups(#"\scontent\s*=\s*["']([^"']+)["']"#).first {
                add(key, value)
            } else if tag != "meta" && tag != "link" && !markup.hasSuffix("/>") {
                field = (key, tag, NSMaxRange(match.range), 1)
            }
        }
        return results
    }

    private static func instructionLines(_ item: Any?, depth: Int = 0) -> [String] {
        guard depth < 5 else { return [] }
        if let string = item as? String {
            return string.components(separatedBy: .newlines).map(cleanRecipeText).filter { !$0.isEmpty }
        }
        if let list = item as? [Any] {
            return list.prefix(160).flatMap { instructionLines($0, depth: depth + 1) }
        }
        guard let node = item as? Object else { return [] }
        return instructionLines(node["itemListElement"] ?? node["text"], depth: depth + 1)
    }

    private static func cleanRecipeText(_ text: String) -> String {
        text.replacingOccurrences(of: #"<[^>]{0,2000}>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&#39;", with: "’").replacingOccurrences(of: "&quot;", with: "“")
            .replacingOccurrences(of: "&frac12;", with: "½").replacingOccurrences(of: "&frac14;", with: "¼")
            .replacingOccurrences(of: "&frac34;", with: "¾").recipeTrim
    }
}
