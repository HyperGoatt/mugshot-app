#if DEBUG
import Foundation

/// The text recognizer returns one line per visual row. Recover only explicit
/// relationships. Never join a handle to a drink from another frame.
enum SocialVisualEvidence {
    static func isInterfaceLabel(_ line: String) -> Bool {
        line.recipeContains(#"^(?:(?:full |see )?recipe in (?:the )?(?:caption|description|comments)|swipe (?:left |right )?(?:for|to see) (?:the )?(?:recipe|ingredients|steps|method|measurements|amounts)\b|follow (?:me |us )?for\b|subscribe\b|link in bio\b)"#) ||
        line.recipeContains(#"^\d{1,2}:\d{2}(?:\s?[ap]m)?$"#) ||
        line.recipeContains(#"^\d+(?:[.,]\d+)?[km]?(?:\s+(?:likes?|comments?|shares?|views?|saves?|followers?))?$"#)
    }

    /// A vertical divider can separate a drink from a city or a measure
    /// from its equivalent. Only split columns that each name an ingredient.
    static func measuredColumns(_ line: String) -> [String] {
        guard line.contains("|") || line.contains("｜") else { return [line] }
        let fields = line.split(maxSplits: 8, omittingEmptySubsequences: false) { $0 == "|" || $0 == "｜" }
            .map { String($0).recipeTrim }
        guard (2...8).contains(fields.count), fields.allSatisfy({
            let item = RecipePortion.parse($0)
            return item.amount != nil && !item.unit.isEmpty && !item.isMeasuredVessel &&
                item.name.recipeContains(#"^[\p{L}][\p{L} ’'-]{0,69}[.]?$"#)
        }) else { return [line] }
        return fields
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
        guard SocialRecipeDrafts.canUseFormattedCaption(input) else { return nil }
        let rows = input.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
        guard (4...65).contains(rows.count), let first = rows.first,
              let title = first.recipeGroups(#"^Recipe for ([\p{L}][\p{L}0-9 '&’-]{0,65}\b(?:syrup|mix|foam|sauce|concentrate|latte|mocha|coffee|tea))\s*:$"#).first
        else { return nil }
        var section = Section(header: title)
        for row in rows.dropFirst() where !row.isEmpty && !row.hasPrefix("#") {
            guard row.count <= 512, !row.recipeContains(#"https?:|www\.|@"#) else { return nil }
            let value = row.replacingOccurrences(of: #"^[*•–-]\s*"#, with: "", options: .regularExpression)
            // A line break can separate portions just as clearly as a
            // bullet. Require a measured ingredient for an unmarked row
            // so a numbered direction cannot become a portion.
            let listed = row == value ? listedPortion(value) : RecipePortion.parse(value)
            if listed?.amount != nil {
                section.ingredients.append(value)
            } else if value.recipeContains(#"^(?:simmer|heat|whisk|combine|stir|mix|cool|bring|pour|brew|add|blend|store)\b"#) {
                section.steps.append(value)
            } else { return nil }
        }
        guard section.ingredients.count >= 2, !section.steps.isEmpty else { return nil }
        return section.lines
    }

    /// A mobile caption can flatten a titled ingredient list and a numbered
    /// method into one paragraph. Parse the two regions separately so decimals,
    /// second units and video subtitles cannot become extra steps or ingredients.
    static func numberedRecipe(_ input: String) -> RecipePart? {
        guard SocialRecipeDrafts.canUseFormattedCaption(input) else { return nil }
        let body = input.prefix { $0 != "#" }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let numbers = try? NSRegularExpression(pattern: #"(?i)\s+(?:step\s+)?([0-9]{1,2})[.)]\s+"#) else { return nil }
        let matches = numbers.matches(in: body, range: NSRange(body.startIndex..., in: body))
        guard (1...24).contains(matches.count), let first = matches.first,
              let start = Range(first.range, in: body)?.lowerBound else { return nil }
        let list = String(body[..<start])
            .replacingOccurrences(of: #"(?i)\s+(?:method|steps|directions|instructions)\s*:?$"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*[*•]\s*|\s+[-–—]\s+"#, with: "\n", options: .regularExpression)
            .components(separatedBy: "\n")
        guard (3...33).contains(list.count), let intro = list.first, intro.count <= 460,
              let name = drinkTitle(in: intro) else { return nil }
        var section = RecipePart(name: name)
        var names = Set<String>()
        for line in list.dropFirst() {
            guard let item = listedPortion(line), names.insert(item.name.ingredientKey).inserted else { return nil }
            section.items.append(item)
        }
        guard section.items.filter({ $0.amount != nil }).count >= 2 else { return nil }
        for (index, match) in matches.enumerated() {
            guard let number = Range(match.range(at: 1), in: body), Int(body[number]) == index + 1,
                  let marker = Range(match.range, in: body) else { return nil }
            let end = index + 1 < matches.count ? Range(matches[index + 1].range, in: body)?.lowerBound : body.endIndex
            guard let end else { return nil }
            var step = String(body[marker.upperBound..<end]).recipeTrim
            if index == matches.count - 1 {
                step = step.replacingOccurrences(of: #"(?i)\s+(?:follow (?:me |us )?for|save this (?:post|recipe)|tag (?:someone|a friend)|link in bio)\b.*$"#,
                                                 with: "", options: .regularExpression)
            }
            guard (3...512).contains(step.count), !isInterfaceLabel(step),
                  !step.recipeContains(#"(?:https?://|www\.|@|[•*]|\s[-–—]\s|\b(?:ingredients|method|recipe)\s*:)"#),
                  step.recipeContains(#"^(?:(?:then|next|now|finally),?\s+)?(?:mix|whisk|stir|add|combine|brew|pull|pour|steam|froth|blend|shake|serve|chill|top|garnish|finish|heat|simmer|boil|fill|hold|spoon|strain|sweeten|let|cool|drizzle|melt|dissolve|steep|bring|enjoy)\b"#)
            else { return nil }
            section.steps.append(step)
        }
        return section
    }

    private static func drinkTitle(in intro: String) -> String? {
        let lead = intro.recipeTrim.replacingOccurrences(
            of: #"(?i)^(?:recipe for |recipe:\s*|how to make )?(?:(?:a|an|the|my|this) )?(?:(?:cozy|easy|delicious|favorite|simple) )?"#,
            with: "", options: .regularExpression)
        let pattern = #"^((?:[\p{L}0-9'’&-]{1,24}\s+){0,5}?(?:latte|mocha|cold brew|coffee|tea|chai|matcha|cappuccino|espresso tonic|macchiato|syrup|foam|sauce))(?=\s*(?:$|[!?.:,\p{So}]|\b(?:that|for|is|recipe|ingredients|serves|makes)\b))"#
        guard let name = lead.recipeGroups(pattern).first, name.count <= 76,
              !name.recipeContains(#"\b(?:follow|link|save|try|make|best|and|or|vs|shop|shops)\b"#) else { return nil }
        return name == name.lowercased() || name == name.uppercased() ? name.capitalized : name
    }

    private static func listedPortion(_ raw: String) -> RecipePortion? {
        guard raw.count <= 220 else { return nil }
        var line = SocialRecipeDrafts.measureText(raw.recipeTrim)
        // An approximate equivalent is not another serving. Keep the primary
        // measure exactly as listed. Never infer an amount from the name.
        line = line.replacingOccurrences(of: #"(?i),\s*(?:about|around|approx(?:imately)?\.?)\s*\d+(?:[.,]\d+)?\s*(?:g|grams?|ml|fl\.?\s*oz|oz|ounces?|tsp|tbsp)\.?$"#,
                                         with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"(?i)\s*,\s*optional\.?$"#, with: " (optional)", options: .regularExpression)
        // Leave unrelated sentences out of a measured ingredient. A second
        // dose or an alternative in that sentence needs the fuller review.
        if let boundary = line.range(of: #"[.!?]\s+"#, options: .regularExpression) {
            let rest = String(line[boundary.upperBound...])
            guard !rest.recipeContains(#"\d|\b(?:or|instead|use|add|extra|more|less|optional|tsp|tbsp|ml|teaspoons?|tablespoons?)\b"#)
            else { return nil }
            line = String(line[..<boundary.lowerBound])
        }
        // A leading decimal point is part of the amount.
        line = line.replacingOccurrences(of: #"[. ]+$"#, with: "", options: .regularExpression)
        guard !isInterfaceLabel(line),
              !line.recipeContains(#"(?:https?://|@|[:!?;]|\b(?:follow|promo|caption|subscribe|recipe|instructions|instead)\b)"#)
        else { return nil }
        let unit = line.recipeGroups(#"^(?:a )?(splash|pinch|dash|drizzle|handful)\s+(?:of\s+)?(.+)$"#)
        var item: RecipePortion
        if unit.count == 2 {
            item = RecipePortion(name: unit[1], unit: unit[0].lowercased())
        } else if line.recipeContains(#"^(?:a )?(?:single|double) shot (?:of )?espresso$"#) {
            let double = line.recipeContains(#"\bdouble\b"#)
            item = RecipePortion(name: "espresso", amount: double ? 2 : 1, unit: double ? "shots" : "shot")
        } else {
            item = SocialRecipeDrafts.listedAmount(line) ?? RecipePortion.parse(line)
            guard (item.amount != nil && !item.unit.isEmpty) ||
                    line.recipeContains(#"(?:^ice(?: to fill)?$| \(optional\)$)"#) else { return nil }
        }
        guard item.name.count <= 80, item.name.recipeContains(#"^[\p{L}][\p{L} '\-’]*(?: \(optional\))?$"#),
              !item.name.recipeContains(#"\b(?:and|or|then|until|mix in)\b"#) else { return nil }
        return item
    }

    /// Some senders flatten bullet lists into one line. Only recover an
    /// explicitly titled drink with separate amounts and preparation steps.
    static func compactDrink(_ input: String) -> (lines: [String], skipped: Bool)? {
        guard SocialRecipeDrafts.canUseFormattedCaption(input) else { return nil }
        let body = input.prefix { $0 != "#" }
        let pieces = body.split(maxSplits: 65) { $0 == "*" || $0 == "•" || $0 == "∙" || $0 == "·" }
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
        var skipped = false
        var detachedNumber = false
        for item in pieces.dropFirst() {
            var row = String(item).recipeTrim
            guard row.count <= 512,
                  !row.recipeContains(#"\b(?:latte|cold brew|cappuccino|matcha|mocha|coffee|tea)\s*:$"#)
            else { return nil }
            // A dot can be a decimal point and a star can mean
            // multiplication. Never take only the right-hand dose.
            if row.recipeContains(#"^[\d.,/½¼¾⅓⅔⅛⅜⅝⅞]+$"#) {
                detachedNumber = true
                skipped = true
                continue
            }
            if detachedNumber {
                detachedNumber = false
                if row.recipeContains(#"^[\d½¼¾⅓⅔⅛⅜⅝⅞]"#) { continue }
            }
            if let batch = row.recipeGroups(#"(Homemade\s+[\p{L}0-9 '&’-]{1,62}\b(?:mix|syrup|foam|sauce|concentrate)\s*:)$"#).first {
                let previous = String(row.dropLast(batch.count)).recipeTrim
                if !previous.isEmpty { rows.append("* " + previous) }
                rows.append(batch)
                continue
            }
            row = row.replacingOccurrences(of: #"(?i)(?:\s*Enjoy!|\s+#\S+.*)$"#, with: "", options: .regularExpression)
            if !row.isEmpty { rows.append("* " + row) }
        }
        guard var result = interleaved(rows, skipped: { skipped = true }) else { return nil }
        // Only an explicit statement about equipment immediately before
        // the repeated heading. A negation or a brand mention is not a tool.
        let preface = String(intro.dropLast(drink.count)).recipeTrim
        let tool = preface.recipeGroups(#"\b(?:(?:i|you|we)(?:['’]ll)?\s+(?:use|need)|equipment:)\s+(?:an? |the |my )?((?:[\p{L}-]{2,16}\s+){0,2}(?:frother|whisk|blender|kettle|grinder|machine|press|pitcher|strainer|sieve|wand|pot|shaker|scale))[.!]?$"#).first
        if let tool {
            result.insert("Equipment: " + tool.prefix(1).uppercased() + tool.dropFirst(), at: 1)
        }
        return (result, skipped)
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

    private static func interfaceRow(_ line: String) -> Bool {
        isInterfaceLabel(line) || line.recipeContains(#"^(?:#|@|find related content|search$|add comment|https?://)"#)
    }

    /// A scrolling card is one document only when the bottom of each
    /// view actually reappears at the top of the next. A repeated prompt
    /// or one matching ingredient is insufficient. Do not fold decimal
    /// separators, strip punctuation or join speech to a visible row.
    static func scrollingCard(_ frames: [SocialEvidence]) -> [String]? {
        guard (2...SocialEvidence.blockLimit).contains(frames.count) else { return nil }
        var lines = [String]()
        var previous: Int?
        var advanced = false
        for frame in frames {
            guard frame.kind == .frame, frame.position >= 0, frame.text.utf8.count <= 3200 else { return nil }
            let rows = frame.text.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
                .filter { !$0.isEmpty && !interfaceRow($0) }
            guard rows.count >= 2, rows.allSatisfy({ $0.count <= 512 }) else { return nil }
            if let prior = previous {
                guard frame.position >= prior, frame.position - prior <= 10 else { return nil }
                let limit = min(rows.count, lines.count)
                guard let overlap = (2...limit).reversed().first(where: { lines.suffix($0).elementsEqual(rows.prefix($0)) }),
                      Set(rows.prefix(overlap)).count >= 2,
                      rows.prefix(overlap).contains(where: {
                          let row = $0.replacingOccurrences(of: #"^[*•–-]\s*"#, with: "", options: .regularExpression)
                          return SocialRecipeDrafts.beginsMeasurement(row) && row.contains(where: \.isLetter)
                      }) else { return nil }
                advanced = advanced || rows.count > overlap
                lines += rows.dropFirst(overlap)
            } else { lines = rows }
            guard lines.count <= 512 else { return nil }
            previous = frame.position
        }
        return advanced ? interleaved(lines) : nil
    }

    /// A scrolling caption can interleave instructions, ingredients, reuse
    /// amounts and a separate batch. Preserve original numerical spellings.
    static func interleaved(_ input: [String], skipped: (() -> Void)? = nil) -> [String]? {
        let title = #"^[\p{L}][\p{L}0-9 '&’-]{0,72}\b(?:latte|cold brew|cappuccino|matcha|mocha|coffee|tea)\s*:$"#
        guard let start = input.firstIndex(where: { $0.recipeContains(title) }) else { return nil }
        var section = Section(header: String(input[start].dropLast()))
        var output = [String]()
        var rows = [String]()
        for raw in input.dropFirst(start + 1) where raw.count <= 512 {
            if raw.recipeContains(title) { return nil } // Avoid merging different recipes.
            if interfaceRow(raw) { continue }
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
            let command = row.replacingOccurrences(of: #"(?i)^meanwhile,?\s+"#, with: "", options: .regularExpression)
            if SocialRecipeDrafts.isInstruction(command) || command.recipeContains(#"^give\b"#) {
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
            if skipped != nil, interfaceRow(row) || row.recipeContains(#"^(?:ingredients?|steps|method|instructions|directions):?$"#) { continue }
            guard row.recipeContains(#"^(?:[0-9½¼¾⅓⅔⅛⅜⅝⅞]|a pinch of |ice\b|double espresso)"#) ||
                    (skipped != nil && SocialRecipeDrafts.compactPortion(row) != nil) else {
                skipped?()
                continue
            }
            if !section.ingredients.contains(where: { $0.ingredientKey == row.ingredientKey }) {
                section.ingredients.append(row)
            }
        }
        output += section.lines
        guard output.contains("Method:"), output.count >= 5 else { return nil }
        return output
    }
}
#endif
