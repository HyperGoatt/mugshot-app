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
                guard !text.isEmpty, text.count <= 180, !SocialVisualEvidence.isInterfaceLabel(text),
                      !text.recipeContains(SocialRecipeDrafts.listHeading),
                      !text.recipeContains(#"^(?:directions|steps|method|instructions|preparación)\s*:?$"#)
                else { return nil }
                return text.replacingOccurrences(of: #"^[•·–—-]\s*"#, with: "", options: .regularExpression)
            }.flatMap(SocialVisualEvidence.measuredColumns)
        }
    }

    /// The subject of a collection is the named preparation. Drinks after
    /// "for" are suggestions for how to use it, not competing card titles.
    static func collectionKind(_ caption: String, cover: String) -> String? {
        let first = caption.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let heading = cover.split(whereSeparator: \.isNewline).prefix(5).joined(separator: " ")
        for line in [first, heading] {
            let topic = String(line.prefix(200)).recipeTrim
            let terms = topic.recipeGroups(#"^(.{0,60}?)\b(syrup|sauce|foam|concentrate|topping|mix)(s|es)?\b(?:\h+(?:recipes?|ideas|collection|flavou?rs?))?(?=\h+for\b|\h*[.!?#,:]|\h*$)"#)
            guard terms.count == 3, !terms[0].recipeContains(#"\b(?:with|using|plus|instead|and|without|buy|store|shop|order|sale|discount)\b"#),
                  !terms[2].isEmpty || topic.recipeContains(#"\b(?:recipes?|ideas|collection|flavou?rs?|for)\b"#)
            else { continue }
            return terms[1].capitalized
        }
        return nil
    }

    static func read(_ caption: String, slides: [SocialEvidence]) -> [RecipeImport] {
        guard !slides.isEmpty, slides.count <= 10, slides.allSatisfy({ $0.text.utf8.count <= 3200 }),
              zip(slides, slides.dropFirst()).allSatisfy({ $0.position < $1.position }) else { return [] }
        let pages = slides.map(Slide.init)
        let kind = collectionKind(caption, cover: slides.first?.text ?? "")
        var cards = pages.flatMap { Self.cards(on: $0, kind: kind) }
        // A separate named preparation may be the only self-contained
        // card. Preserve the drink that introduces it without inferring a
        // serving dose, or borrowing that preparation's directions.
        if kind == nil, slides.allSatisfy({ $0.kind == .slide }),
           cards.contains(where: { $0.part?.name.recipeContains(servingLabel) == false }) {
            var capacity = 8 - cards.compactMap(\.part).count
            for i in cards.indices.dropFirst() {
                guard cards[i].part?.name.recipeContains(servingLabel) != false,
                      capacity > 0 || cards[i].part != nil,
                      cards[i].page.number > 1, cards[i].page.number - 1 == cards[i - 1].page.number,
                      let serving = separateServing(on: cards[i].page, after: cards[i - 1].page) else { continue }
                if cards[i].part == nil { capacity -= 1 }
                cards[i].part = serving
            }
        }
        var drafts = [RecipeImport]()
        for index in cards.indices {
            guard var part = cards[index].part else { continue }
            // Only an uninterrupted sequence of method pages belongs to a
            // card. An unrelated page ends the method, even when later
            // pages contain perfectly good cooking instructions.
            for next in cards.indices.dropFirst(index + 1) {
                let page = cards[next].page
                guard slides.first?.kind == .slide, cards[next].part == nil, page.number == cards[next - 1].page.number + 1,
                      let first = page.rows.first, isAction(first) else { break }
                let extra = method(page.rows)
                guard !extra.isEmpty, part.steps.count + extra.count <= 32 else { break }
                part.steps += extra
            }
            // Caption advice has no implicit scope across a carousel. An
            // explicit heading can attach a note to one named recipe only.
            for step in captionSteps(caption, for: part.name) where !part.steps.contains(step) && part.steps.count < 32 {
                part.steps.append(step)
            }
            guard kind != nil || SocialRecipeDrafts.supportsCardName(part) else { continue }
            if let old = drafts.firstIndex(where: { $0.drink.name.ingredientKey == part.name.ingredientKey }) {
                SocialRecipeDrafts.compareCard(part, to: &drafts[old])
                continue
            }
            guard drafts.count < 8 else { break }
            var item = RecipeImport(drink: part)
            item.asComponent = part.name.recipeContains(#"\b(?:syrup|sauce|foam|mix|concentrate|topping)$"#)
            if slides.first?.kind == .frame { item.warn("Check the amounts and steps from the video.") }
            else { item.warn(part.hasMethod ? "Check the amounts and steps from the photos." : "The photos didn’t show clear steps. Check the ingredients.") }
            drafts.append(item)
        }
        if !drafts.isEmpty { return drafts }
        if let recipe = sequence(caption, pages: pages) { return [recipe] }
        return []
    }

    private static let servingLabel = #"^(?:recipe|(?:for\h+)?(?:(?:a|the|your|each|one|1)\h+)?"# +
        #"(?:glass|cup|drink|serving|mug)(?:\h+(?:recipe|ingredients|base))?)\h*:?$"#

    private static func separateServing(on page: Slide, after prior: Slide) -> RecipePart? {
        guard prior.rows.count == 1,
              let title = SocialRecipeDrafts.separateServingTitle(prior.rows[0]),
              let first = page.rows.first else { return nil }
        let labelled = first.recipeContains(servingLabel)
        guard labelled || SocialRecipeDrafts.beginsMeasurement(first) else { return nil }
        let rows = page.rows.dropFirst(labelled ? 1 : 0)
        let list = rows.prefix { !isAction($0) }
        guard (2...24).contains(list.count) else { return nil }
        let items = list.compactMap(SocialRecipeDrafts.compactPortion)
        guard items.count == list.count, !items.contains(where: { $0.isMeasuredVessel || SocialRecipeDrafts.isNutrient($0) }),
              items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2 else { return nil }
        return RecipePart(name: title, items: items, steps: method(Array(rows.dropFirst(list.count))))
    }

    /// A single close sequence may show a title, a measured serving,
    /// and an independent preparation. Require the complete frame track,
    /// an identical or empty caption and a self-contained method on the
    /// preparation itself. Separate cards confer no serving amount.
    static func separateVideoCards(_ caption: String, frames: [SocialEvidence]) -> [RecipeImport]? {
        guard (3...10).contains(frames.count),
              frames.allSatisfy({ $0.kind == .frame && (1...Int(SocialPublicPost.maxSeconds)).contains($0.position) &&
                  $0.text.utf8.count <= 3200 && !$0.text.recipeTrim.isEmpty }),
              zip(frames, frames.dropFirst()).allSatisfy({ (1...3).contains($1.position - $0.position) }),
              let first = frames.first, let last = frames.last, last.position - first.position <= 10 else { return nil }
        var cards = [SocialEvidence]()
        for frame in frames where cards.last?.text != frame.text { cards.append(frame) }
        guard cards.count == 3, let serving = separateServing(on: Slide(cards[1]), after: Slide(first)),
              SocialRecipeDrafts.supportsCardName(serving),
              caption.recipeTrim.isEmpty || SocialRecipeDrafts.separateServingTitle(caption)?.placeWords == serving.name.placeWords
        else { return nil }
        let preparations = read("", slides: [last])
        guard preparations.count == 1, let preparation = preparations.first,
              preparation.asComponent, preparation.hasMeasuredParts,
              preparation.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2 else { return nil }
        var drink = RecipeImport(drink: serving)
        drink.warn("Check the amounts and steps from the video.")
        return [drink, preparation]
    }

    private static func captionSteps(_ caption: String, for title: String) -> [String] {
        guard caption.utf8.count <= 8192, caption.contains(":") else { return [] }
        let directions = caption.split(whereSeparator: \.isNewline).prefix(32).compactMap { row -> String? in
            let pair = String(row).recipeTrim.recipeGroups(#"^(?:for (?:the )?)?([^:]{2,70}):\h*(.{2,240})$"#)
            guard pair.count == 2, pair[0].ingredientKey == title.ingredientKey,
                  isAction(pair[1]), !pair[1].contains(":") else { return nil }
            return pair[1]
        }
        return method(directions)
    }

    private static func portion(_ raw: String) -> RecipePortion? {
        let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: " ,;™®©"))
        guard let item = SocialRecipeDrafts.listedAmount(line),
              !item.isMeasuredVessel, !SocialRecipeDrafts.isNutrient(item), item.name.count <= 70,
              item.name.recipeContains(#"^[\p{L}][\p{L}\p{M} '’.-]{1,69}$"#),
              !item.name.recipeContains(#"^(?:minutes?|mins?|seconds?|hours?|degrees?|servings?|steps?)\b"#)
        else { return nil }
        return item
    }

    // Prefer an independent title to a sentence-case subtitle directly
    // below it. Case alone cannot disqualify a standalone card name.
    static func isCardNote(_ text: String, afterTitle: Bool) -> Bool {
        guard text.count <= 80 else { return false }
        if text.recipeContains(#"^(?:only )?\d{1,2} (?:ingredients?|minutes? prep)[.!]?$"#) { return true }
        guard !text.contains(where: \.isNumber), !text.contains("?"), !isAction(text),
              !text.recipeContains(#"\b"# + SocialRecipeDrafts.preparation + #"[.!?]*$"#),
              !SocialRecipeDrafts.beginsMeasurement(text) else { return false }
        let words = text.split(separator: " ")
        let sentence = words.count >= 2 && words.dropFirst().allSatisfy { $0.first?.isLowercase == true }
        if text.recipeContains(#"^(?:i|we|you|every(?:one|body)|this is|save|try|remember)\b"#) { return true }
        if text.recipeContains(#"\bfavou?rites?(?:[.!]*$| for\b)"#) {
            return afterTitle || sentence || words.count >= 3
        }
        // A loose measure or a pair of ingredients can have the same
        // grammar. Never discard either as a subtitle.
        guard sentence, !text.recipeContains(#"\bof\b"#),
              !words.contains(where: { SocialRecipeDrafts.isIngredientLabel(String($0)) }) else { return false }
        if text.recipeContains(#"\bfor (?:an? |\p{L}+ing[.!]*$)|\b(?:you|it|this)\b"#) { return true }
        return afterTitle && text.recipeContains(#"^(?:an?|the|my|our|for)\b|\h(?:and|for|like|to|with)\h|!$"#)
    }

    /// A short card can inherit its category from a collection heading.
    /// Use the same identity for extracting and withdrawing a preparation.
    static func cardTitle(_ heading: String, kind: String?) -> String? {
        guard heading.recipeContains(#"^[\p{L}][\p{L} '&’.-]{1,49}$"#),
              !heading.recipeContains(#"\b(?:ingredients?|method|directions|serves|www|https?|visit|save|store|buy|available|shop|online|sale|discount|subscribe|follow|flavou?rs?|recipes?)\b|\.[a-z]{2,8}$"#),
              heading.split(separator: " ").count <= 6, !isAction(heading),
              !heading.recipeContains(#"^(?:makes|yields?|sponsored)\b"#),
              !heading.recipeContains(SocialRecipeDrafts.cardYield), !heading.recipeContains(servingLabel),
              !isCardNote(heading, afterTitle: false)
        else { return nil }
        if let kind, !heading.recipeContains(#"\b(?:syrup|sauce|foam|mix|concentrate|topping)$"#) {
            return heading.capitalized + " " + kind
        }
        return heading.capitalized
    }

    /// A creator can put multiple recipes on one picture. Only a named
    /// heading with a measured list can open a new card. Never scan past
    /// the next such heading while collecting preparation instructions.
    private static func cards(on page: Slide, kind: String?) -> [(page: Slide, part: RecipePart?)] {
        let rows = page.rows
        var cards: [(page: Slide, part: RecipePart?)] = []
        guard rows.count >= 3 else { return [(page, nil)] }
        var methodStart = 0
        for title in 0..<(rows.count - 2) {
            guard title >= methodStart else { continue }
            guard let heading = cardTitle(rows[title], kind: kind) else { continue }
            // A heading may own one yield and one short note immediately
            // before the list. Never scan across another heading or item.
            var start = title + 1
            var yield = ""
            var hasNote = false
            for row in rows.dropFirst(start).prefix(2) {
                if yield.isEmpty && row.recipeContains(SocialRecipeDrafts.cardYield) { yield = row }
                else if !hasNote && isCardNote(row, afterTitle: true) { hasNote = true }
                else { break }
                start += 1
            }
            var items: [RecipePortion] = []
            var heldFraction = false
            var informal = false
            for line in rows.dropFirst(start).prefix(24) {
                // A garnish can sit between doses but cannot establish
                // a recipe card by itself or lend a quantity to a neighbor.
                if let garnish = SocialRecipeDrafts.informalPortion(line) {
                    items.append(garnish)
                    informal = true
                    continue
                }
                // Keep a legible ingredient without its amount. Do not
                // let the missing number establish a card or cut it short.
                if let held = SocialRecipeDrafts.heldVisualAmount(line) ??
                    (line.hasPrefix("?") ? SocialRecipeDrafts.compactPortion(line) : nil),
                   held.amount != nil || !held.unit.isEmpty {
                    items.append(held)
                    heldFraction = true
                    continue
                }
                guard !line.recipeContains(SocialRecipeDrafts.cardYield), let item = portion(line) else { break }
                items.append(item)
            }
            guard items.count >= 2, items.contains(where: { !$0.unit.isEmpty }) else { continue }
            if heldFraction || informal, items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count < 2 { continue }
            if let last = cards.indices.last {
                cards[last].part?.steps = method(Array(rows[methodStart..<title]))
            }
            cards.append((page, RecipePart(name: heading, items: items, yield: yield)))
            methodStart = start + items.count
        }
        guard let last = cards.indices.last else { return [(page, nil)] }
        cards[last].part?.steps = method(Array(rows.dropFirst(methodStart)))
        return cards
    }

    private static func isAction(_ line: String) -> Bool {
        SocialRecipeDrafts.isInstruction(line) ||
            line.recipeContains(#"^(?:turn|bake|roast|toast|cook|grind|remove|mash|let|keep|store|top)\b"#)
    }

    private static func method(_ rows: [String]) -> [String] {
        var steps = [String]()
        for line in rows.prefix(20) {
            guard let text = SocialRecipeDrafts.methodText(line) else { continue }
            let phrase = text.replacingOccurrences(of: #"(?i)(\d)(mins?|minutes?|secs?|seconds?)\b"#,
                                                   with: "$1 $2", options: .regularExpression)
            if isAction(phrase) {
                steps.append(phrase)
            } else if let previous = steps.last, previous.count + phrase.count < 320,
                      !previous.recipeContains(#"[.!?]$"#),
                      phrase.recipeContains(#"^(?:at \d|for |until |stirring |over |then |and |to |in )"#) {
                let join = phrase.recipeContains(#"^stirring\b"#) && !previous.hasSuffix(",") ? ", " : " "
                // Vertical separators beside an OCR line can resemble
                // isolated bars or letters. Never alter a dose or a digit.
                let prior = phrase.recipeContains(#"^at \d"#) ?
                    previous.replacingOccurrences(of: #"\h+[IiLl|]{2,3}$"#, with: "", options: .regularExpression) : previous
                steps[steps.count - 1] = prior + join + phrase
            }
        }
        return steps.map(SocialRecipeDrafts.sentence)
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
            // A short uppercase line can be an ingredient or an action.
            // Discard a leading package label only when the rest of the
            // card independently supplies the entire ingredient.
            var rows = slide.rows
            if rows.count > 1, let first = rows.first, first.recipeContains(#"^[A-Z]{2,10}$"#),
               first == first.uppercased(), !isAction(first), storyItem(first) == nil,
               storyItem(rows.dropFirst().joined(separator: " ")) != nil {
                rows.removeFirst()
            }
            guard (1...5).contains(rows.count) else { gaps = true; continue }
            let actions = rows.filter { $0.recipeContains(#"^(?:blend|shake|whisk|stir|mix|froth)\.?$"#) }
            let phrase = rows.filter { !actions.contains($0) }.joined(separator: " ")
            let field = phrase.replacingOccurrences(of: #"(?i)^(?:if you |then )?(?:add|pour in|use|top with)\s+"#, with: "", options: .regularExpression)
            if let item = storyItem(field) {
                part.items.append(item)
                // The appearance and order of ingredients do not tell us
                // what to do with them. Keep only an explicitly stated verb.
                let command = phrase.replacingOccurrences(of: #"(?i)^if you "#, with: "", options: .regularExpression)
                if isAction(command) { part.steps.append(SocialRecipeDrafts.sentence(command)) }
            } else if !field.isEmpty { gaps = true }
            if !actions.isEmpty {
                part.steps += actions.map(SocialRecipeDrafts.sentence)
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
