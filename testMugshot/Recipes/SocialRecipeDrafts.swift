#if DEBUG
import Foundation

/// Explicit recipe structures that can be recovered without guessing missing
/// values. These are review drafts even when some measurements are clear.
enum SocialRecipeDrafts {
    /// The general reader may have mistaken a view count, price or promotion
    /// for a measured ingredient. Keep independent cafe findings intact.
    static func reconcile(_ findings: inout SocialFindings, source: String, caption: String, evidence: [SocialEvidence]) {
        guard !source.isEmpty, caption.utf8.count <= 8192, evidence.count <= SocialEvidence.blockLimit,
              findings.captionRecipe == nil, findings.draftSource == nil,
              evidence.reduce(0, { $0 + $1.text.utf8.count }) + caption.utf8.count <= RecipeReader.limit
        else { return }
        // A collection whose cards did not validate is not a single
        // caption with hundreds of ingredients. Keep any independently
        // readable caption and cafe results without flattening the slides.
        if let first = evidence.first, first.kind == .slide,
           SocialPhotoRecipes.collectionKind(caption, cover: first.text) != nil {
            let written = SocialReader.read(source: source, caption: caption)
            findings.recipes = written.recipes
            findings.captionRecipe = written.captionRecipe
            findings.draftSource = written.draftSource
            return
        }
        let purpose = context(caption, evidence)
        if purpose == .listing {
            findings.recipes.removeAll()
            return
        }
        // A single package size and a sales pitch can resemble a title,
        // ingredient and method. A sparse serving requires explicit review.
        defer {
            let uncertainDose = !findings.recipes.isEmpty && hasAmbiguousDose(caption)
            let correction = !findings.recipes.isEmpty && retractsMeasurement(caption, evidence)
            for index in findings.recipes.indices {
                if correction { findings.recipes[index].warn(correctionWarning) }
                let name = findings.recipes[index].drink.name
                if let heading = title(name, namedServing: false),
                   heading.name.ingredientKey != name.ingredientKey,
                   heading.recognized || heading.name.recipeContains(drinkHeading) {
                    findings.recipes[index].drink.name = heading.name
                    if findings.recipes[index].warnings.isEmpty {
                        findings.recipes[index].warn("Check the drink name against the post.")
                    }
                }
                findings.recipes[index].drink.items = findings.recipes[index].drink.items.compactMap(cleanUnmeasuredRow)
                findings.recipes[index].drink.steps = findings.recipes[index].drink.steps.compactMap(methodText)
                let draft = findings.recipes[index]
                let measured = draft.drink.items.filter { $0.amount != nil && !$0.unit.isEmpty && !invalidQuantity($0) }
                let uncertain = draft.drink.items.contains {
                    invalidQuantity($0) || $0.name.recipeContains(listHeading) ||
                        $0.name.recipeContains(#"^(?:/|\(?or\b|to taste\b)|\bor\h+\d"#)
                }
                if purpose == .review || (draft.isCompleteForSocialSave && (measured.count < 2 || uncertain)) {
                    findings.recipes[index].warn("Check the recipe against the original post.")
                }
                if uncertainDose { findings.recipes[index].warn(separatorWarning) }
            }
        }
        var salesPitch = false
        findings.recipes.removeAll { draft in
            guard draft.components.isEmpty, !draft.drink.items.isEmpty else { return false }
            if draft.drink.hasMethod && draft.drink.steps.allSatisfy({ $0.recipeContains(audience) }) {
                salesPitch = true
                return true
            }
            return draft.drink.items.filter { $0.amount != nil }.allSatisfy { invalidQuantity($0) } &&
                draft.drink.items.contains { invalidQuantity($0) }
        }

        // The structured readers own named batches, variations and multiple
        // servings. Never flatten them into a single set of measurements.
        if findings.recipes.count > 1, !caption.isEmpty, !evidence.isEmpty {
            // A trailing media cue has no implicit relationship to the last
            // drink in a collection. Close each completed written card at
            // its own last step. checkReadings compares doses separately.
            let written = SocialReader.read(source: source, caption: caption).recipes
            if written.count == findings.recipes.count,
               written.allSatisfy({ $0.hasMeasuredParts && $0.components.isEmpty }),
               findings.recipes.allSatisfy({ $0.components.isEmpty }),
               written.map(\.drink.name) == findings.recipes.map(\.drink.name) {
                for index in written.indices {
                    let original = findings.recipes[index]
                    guard original.drink.steps.count > written[index].drink.steps.count,
                          original.drink.steps.starts(with: written[index].drink.steps) else { continue }
                    findings.recipes[index] = written[index]
                    if !original.warnings.isEmpty && written[index].warnings.isEmpty {
                        findings.recipes[index].warn("Check the recipe against the original post.")
                    }
                }
            }
        }
        let existing = findings.recipes.first
        let usesPhotos = evidence.contains { $0.kind == .slide }
        guard findings.recipes.count <= 1, existing?.components.isEmpty != false,
              existing?.drink.alternatives == nil, existing?.drink.tools == nil,
              !usesPhotos || (evidence.count <= 10 && evidence.enumerated().allSatisfy {
                  $0.element.kind == .slide && $0.element.position == $0.offset + 1 && $0.element.text.utf8.count <= 3200
              })
        else { return }
        // Even an unfamiliar second title is a boundary. Recover multiple
        // servings only when each has its own ingredient list and method.
        if let sections = separateServings(caption) {
            guard existing?.drink.yield.isEmpty != false else { return }
            guard (2...8).contains(sections.count), sections.allSatisfy({ $0.usable && $0.part.hasMethod }) else {
                findings.incomplete = true
                return
            }
            findings.recipes = sections.map { $0.draft(source: source) }
            findings.draftSource = .collection
            return
        }
        var observations = Observations()
        observations.read(caption)
        observations.resolveHeading()
        let completeCaption = observations.hasIngredients && observations.part.hasMethod
        if let prior = existing?.drink.yield, !prior.isEmpty {
            // Reparse a compact list with its own serving size. Do not
            // discard richer batch metadata or attach a later card's
            // unrelated yield to an already complete written drink.
            guard completeCaption, prior.recipeContains(servingSize) else { return }
        }

        // Keep a complete written serving closed. Media can flag a conflict
        // in it, but a different scene cannot supply its ingredients or steps.
        var seen = Set<String>()
        for block in ordered(evidence) where seen.insert(block.text).inserted {
            observations.read(block.text, position: block.position, comparingOnly: completeCaption,
                              allowHeading: block.kind != .speech && block.position <= 10,
                              videoFrame: block.kind == .frame)
        }
        observations.resolveHeading()
        observations.includeNamedIngredients()
        guard observations.usable || (purpose == .ordinary && observations.reviewable),
              !salesPitch || observations.part.hasMethod else { return }
        // The original caption reader verifies convertible units such as
        // ounces and milliliters. Reuse only a dose it matched to the same
        // ingredient and that is explicitly present in this pair.
        if completeCaption, let existing {
            for index in observations.part.items.indices {
                let item = observations.part.items[index]
                guard item.amount == nil, item.unit.recipeContains(unit + #"\h*/"#), !hasAmbiguousDose(item.unit),
                      let original = existing.drink.items.first(where: {
                          $0.amount != nil && !$0.unit.isEmpty && $0.name.ingredientKey == item.name.ingredientKey
                      }),
                      item.unit.split(separator: "/").contains(where: {
                          $0.filter { !$0.isWhitespace } == original.quantity.filter { !$0.isWhitespace }
                      }) else { continue }
                observations.part.items[index] = original
            }
        }
        if completeCaption, observations.conflicts.isEmpty, let existing, existing.isCompleteForSocialSave,
           existing.drink.yield == observations.part.yield,
           existing.drink.name.ingredientKey == observations.part.name.ingredientKey,
           existing.drink.items.map(\.name) == observations.part.items.map(\.name),
           existing.drink.items.map({ $0.amount == nil }) == observations.part.items.map({ $0.amount == nil }),
           existing.drink.items.map(\.quantity) == observations.part.items.map(\.quantity),
           existing.drink.steps == observations.part.steps { return }
        if !completeCaption, let existing {
            // Avoid dropping a named measured portion that this pass couldn't
            // recover. Preserve complete recipes produced by other formats.
            let keys = Set(observations.part.items.map { $0.name.ingredientKey })
            guard (!existing.drink.hasMethod || observations.part.hasMethod),
                  existing.drink.items.allSatisfy({ item in
                item.amount == nil || item.unit.isEmpty || invalidQuantity(item) ||
                    keys.contains(item.name.ingredientKey) || !plausibleName(item.name)
            }) else { return }
        }
        findings.recipes = [observations.draft(source: source)]
        findings.draftSource = usesPhotos ? .photos : .narration
    }

    /// The numbered and explicitly formatted caption readers own their
    /// ingredient lists. Check supplemental doses against those exact lists
    /// without letting later scenes add, rename or replace a portion.
    static func flagConflicts(in draft: inout RecipeImport, evidence: [SocialEvidence]) {
        guard !evidence.isEmpty, evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(0, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return }
        if retractsMeasurement("", evidence) { draft.warn(correctionWarning) }
        var comparison = Observations()
        comparison.part.name = draft.drink.name
        comparison.part.items = draft.drink.items + draft.selected.flatMap(\.items)
        var seen = Set<String>()
        for block in ordered(evidence) where seen.insert(block.text).inserted {
            comparison.read(block.text, comparingOnly: true)
        }
        for warning in comparison.conflicts { draft.warn(warning) }
    }

    /// The media reader can find a name *after* an otherwise untitled
    /// list. If a complete written recipe already owns those portions,
    /// a serving suggestion at the end is not a second preparation.
    /// This never runs on an isolated clip or a linked batch.
    static func reusesWrittenList(_ other: RecipeImport, from written: RecipeImport,
                                  in evidence: [SocialEvidence]) -> Bool {
        guard written.hasMeasuredParts, written.components.isEmpty, other.components.isEmpty,
              evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(0, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return false }
        let portions = other.drink.items
        guard portions.count >= 2, portions.allSatisfy({ $0.amount != nil && !$0.unit.isEmpty }) else { return false }
        var available = written.drink.items
        var shared = [String]()
        var remaining = [RecipePortion]()
        for item in portions {
            let key = ingredientIdentity(item.name)
            if let index = available.firstIndex(where: { ingredientIdentity($0.name) == key && doseKey($0) == doseKey(item) }) {
                available.remove(at: index)
                shared.append(key)
            } else { remaining.append(item) }
        }
        // Never identify a recipe by the numbers alone. Each occurrence
        // may be counted only once, including repeated equal-sized portions.
        guard shared.count >= 2 else { return false }
        let name = other.drink.name.placeWords
        if shared.count * 2 >= portions.count, onlyPanelLabels(other.drink.steps, title: name, in: evidence) { return true }
        // A new dose or a new ingredient can distinguish two drinks with
        // the same base. Only allow a spoken abbreviation of a longer name
        // after the other portions agree. Keep the written name intact.
        guard remaining.isEmpty || (remaining.count == 1 && evidence.contains(where: { $0.kind == .speech }) &&
            available.contains(where: {
                doseKey($0) == doseKey(remaining[0]) &&
                ingredientIdentity($0.name).hasSuffix(" " + ingredientIdentity(remaining[0].name))
            })) else { return false }
        let words = " " + evidence.sorted { $0.position < $1.position }.map(\.text).joined(separator: " ").placeWords + " "
        guard !name.isEmpty, let title = words.range(of: " " + name + " ") else { return false }
        let before = words[...title.lowerBound]
        let after = words[words.index(before: title.upperBound)...]
        let earlier = shared.filter {
            let ingredient = " " + $0.placeWords + " "
            return before.contains(ingredient) && !after.contains(ingredient)
        }
        let late = earlier.count >= 2 && earlier.count == shared.count
        guard written.asComponent || late else { return false }
        return repeatsBatchMethod(other.drink.steps, written: written.drink.steps, lateTitle: late)
    }

    /// A frame of short uppercase controls can supply apparent action
    /// verbs. Do not let those labels alone turn already listed portions
    /// into a second recipe. An isolated command or narration still counts.
    private static func onlyPanelLabels(_ steps: [String], title: String, in evidence: [SocialEvidence]) -> Bool {
        let terms = Set(steps.map(\.placeWords))
        guard !terms.isEmpty, terms.allSatisfy({ $0.split(separator: " ").count <= 2 }) else { return false }
        var controls = Set<String>()
        for item in evidence {
            let rows = item.text.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
            let hits = terms.intersection(rows.map(\.placeWords))
            guard !hits.isEmpty else { continue }
            guard item.kind == .frame, rows.count >= 3, !item.text.placeWords.contains(title),
                  !item.text.recipeContains(#"\d|[½¼¾]"#), !item.text.recipeContains(number),
                  item.text.recipeContains(#"\b(?:auto|mode|settings?|speed|power|on/off|program|reset|timer|start|stop)\b"#),
                  rows.allSatisfy({
                $0 == $0.uppercased() && $0.count <= 32 && $0.placeWords.split(separator: " ").count <= 4
            }) else { return false }
            controls.formUnion(hits)
        }
        return controls == terms
    }

    /// The opening can name the finished drink while the entire method
    /// demonstrates the written batch. Require the same operation and
    /// time (or an identical step), in addition to matching portions.
    /// An independent preparation step keeps the second recipe intact.
    private static func repeatsBatchMethod(_ steps: [String], written: [String], lateTitle: Bool) -> Bool {
        let originals = Set(written.map(\.placeWords))
        let time = #"\b(\d+(?:\.\d+)?\s+(?:seconds?|minutes?|hours?))\b"#
        var repeated = false
        for step in steps {
            if originals.contains(step.placeWords) {
                repeated = true
                continue
            }
            if step.recipeContains(#"^\p{L}+\s+(?:for\s+)?"# + time + #"[.!]?$"#),
               let verb = step.placeWords.split(separator: " ").first,
               let duration = step.recipeGroups(time).first,
               written.contains(where: {
                   $0.placeWords.split(separator: " ").first == verb && $0.recipeGroups(time).first == duration
               }) {
                repeated = true
                continue
            }
            if step.recipeContains(#"^(?:add|stir in|mix in|combine)\b"#),
               step.recipeContains(number), !step.recipeContains(#"\b(?:then|until|before|after)\b"#) { continue }
            if step.recipeContains(#"^(?:serve|finish)\s+with\b"#) && !step.recipeContains(number) { continue }
            return false
        }
        return repeated || lateTitle
    }

    /// Repeated photos may show an identical card in alternate units.
    /// A new ingredient or method under the same title needs a decision.
    static func compareCard(_ card: RecipePart, to draft: inout RecipeImport) {
        let listed = draft.drink.items
        let prior = draft.warnings
        for item in card.items { check(item, against: listed, in: &draft) }
        func keys(_ items: [RecipePortion]) -> [String] {
            items.map { doseKey($0) + " " + ingredientIdentity($0.name) }
        }
        let before = keys(listed)
        let after = keys(card.items)
        let original = draft.drink.steps.map(\.placeWords)
        let next = card.steps.map(\.placeWords)
        guard before != after || original != next else { return }
        // The later card can be the fully revealed version of an earlier
        // one. Keep one entire card, never splice different versions.
        if after.starts(with: before), next.starts(with: original) {
            draft.drink.items = card.items
            draft.drink.steps = card.steps
        }
        if prior == draft.warnings {
            draft.warn("Two cards use this name with different ingredients or steps. Check the original.")
        }
    }

    private static func statedMeasure(_ item: RecipePortion) -> Bool {
        !item.unit.isEmpty && !item.unit.recipeContains(#"^(?:dash(?:es)?|pinch(?:es)?)$"#) &&
            (item.amount != nil || item.unit.recipeContains(#"^[\d½¼¾⅓⅔⅛⅜⅝⅞]"#))
    }

    private static func check(_ item: RecipePortion, against listed: [RecipePortion], in draft: inout RecipeImport) {
        guard draft.warnings.count < 10, item.amount != nil || statedMeasure(item) else { return }
        let name = ingredientIdentity(item.name)
        let matches = listed.filter { ingredientIdentity($0.name) == name && ($0.amount != nil || statedMeasure($0)) }
        guard let prior = matches.first, !matches.contains(where: { doseKey($0) == doseKey(item) }) else { return }
        draft.warn("Check \(prior.name). The post mentions \(prior.quantity) and \(item.quantity).")
    }

    private static let correctionWarning = "The creator mentions a correction. Verify the measurements before saving."

    /// Even when the replacement is in an inaccessible comment, an explicit
    /// correction invalidates a quick confirmation of the earlier reading.
    private static func retractsMeasurement(_ caption: String, _ evidence: [SocialEvidence]) -> Bool {
        let text = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        let dose = #"(?:amounts?|measurements?|quantit(?:y|ies)|doses?|ratios?|proportions?)"#
        return text.recipeContains(#"\b(?:(?:wrong|incorrect|mistaken|misprinted)\s+"# + dose +
            "|" + dose + #"(?:\s+\p{L}+){0,6}\s+(?:wrong|incorrect|a mistake)|(?:don['’]t|do not|never)\s+(?:use|trust|follow)\s+(?:the |those |these )?"# +
            dose + #"|(?:recipe|dose|measurement)\s+correction|correct(?:ion|ed recipe)\s+(?:in|to|for))\b"#)
    }

    /// The generic importer also handles unmeasured rows. An explicit
    /// placeholder preserves the ingredient and unit without a numeric guess.
    private static func cleanUnmeasuredRow(_ input: RecipePortion) -> RecipePortion? {
        guard input.amount == nil, input.componentID == nil, input.unit.isEmpty else { return input }
        let name = input.name
        if name.recipeContains(#"^(?:directions|steps|instructions|method|measurements|recipe)\s+(?:coming|in|on|tomorrow|will)\b"#) ||
            name.recipeContains(#"^for (?:one|your|the|each) (?:drink|serving|glass|cup)\h*:?$"#) { return nil }
        let missing = name.recipeGroups(#"^\?+\h*("# + unit + #")\s+(?:of\s+)?(.+)$"#)
        var item = input
        if missing.count == 2, plausibleName(missing[1]) {
            item.name = missing[1]
            item.unit = missing[0]
        } else {
            let label = name.replacingOccurrences(of: #"(?i)^a little (?:of )?|\h+\((?:[^()]*(?:out of frame|off camera|cut off|not shown)[^()]*)\)$"#,
                                                  with: "", options: .regularExpression)
            if label != name, plausibleName(label) { item.name = label }
        }
        return item
    }

    private static func separateServings(_ caption: String) -> [Observations]? {
        guard caption.recipeContains(#"(?m)\n\h*(?:drink|recipe|receta|recette)\h*:\h*\S"#) else { return nil }
        var groups = [[String]]()
        for line in caption.split(whereSeparator: \.isNewline).map({ String($0).recipeTrim }) {
            if groups.isEmpty || line.recipeContains(#"^(?:drink|recipe|receta|recette)\h*:\h*\S"#) {
                guard groups.count < 8 else { return [] }
                groups.append([])
            }
            groups[groups.count - 1].append(line)
        }
        guard groups.count > 1 else { return nil }
        let candidates = groups.enumerated().map { index, group in
            var result = Observations()
            let body = group.joined(separator: "\n")
            let drinkContext = body.recipeContains(#"^(?:drink\s*:)|\b(?:iced|espresso|coffee|brew|steep|shake|latte|matcha|tea|tonic|over ice)\b"#)
            result.read(body, namedServing: index > 0 && drinkContext)
            return result
        }
        // A hook or introduction followed by "Recipe:" is still one drink.
        guard candidates.first?.hasIngredients == true else { return nil }
        return candidates
    }

    /// Vision and speech can finish out of order. A split spoken measure can
    /// continue in the next cue, but never across images or a gap in speech.
    private static func ordered(_ evidence: [SocialEvidence]) -> [SocialEvidence] {
        let sorted = evidence.sorted { $0.position < $1.position }
        var blocks = sorted.filter { $0.kind != .speech }
        var speech: [SocialEvidence] = []
        for cue in sorted where cue.kind == .speech {
            if let last = speech.last, cue.channel == last.channel, cue.position >= 0, last.position >= 0,
               cue.position - last.position <= 4,
               last.text.count + cue.text.count < 512,
               last.text.recipeContains(#"(?:\d|[½¼¾⅓⅔⅛]|\b(?:of|de|and|with|one|two|three|half|quarter|ml|oz|cups?|tsp|tbsp|shots?|grams?|teaspoons?|tablespoons?))\s*$"#),
               !cue.text.recipeContains(action) {
                speech[speech.count - 1] = .init(kind: .speech, position: last.position,
                                                 text: last.text + " " + cue.text, channel: last.channel)
            } else { speech.append(cue) }
        }
        blocks += speech
        return blocks.sorted { $0.position < $1.position }
    }

    /// A title, quantities and a method are independent facts. Repeated text
    /// is one observation, never another serving. No method is inferred from
    /// the mere presence of a list of ingredients.
    private struct Observations {
        var part = RecipePart()
        var conflicts: [String] = []
        var ambiguous = false
        var stepIndex = [String: Int]()
        var timing = [(start: Int, end: Int, ordered: Bool)]()
        var priorLines = Set<String>()
        private var labels = [String: String]()
        private var headings = [String: String]()
        private var openingPhrase: String?
        private var unmeasured = [String]()
        private var listPosition: Int?
        private var presentedList = false
        private var lacksAmounts = false

        /// Only the final serving may use an unmeasured list for review.
        /// Do not turn a partial batch or a second menu item into a recipe.
        var reviewable: Bool {
            guard !part.name.isEmpty, !ambiguous, lacksAmounts, part.items.count <= 32,
                  part.steps.count <= 32 else { return false }
            if part.hasMethod && part.items.count >= 2 && part.items.contains(where: statedMeasure) { return true }
            // Without any measured base, require either a visual list or
            // an actual method that names the contents of a drink.
            guard part.items.count >= 3 else { return false }
            return presentedList || (part.steps.count >= 2 && part.items.contains { $0.name.recipeContains(#"\b"# + preparation + "$") })
        }

        mutating func includeNamedIngredients() {
            // Without a list, the objects of multiple explicit commands
            // are the only candidates. They remain unmeasured and must
            // still pass the three-ingredient and beverage checks above.
            if part.items.isEmpty, !presentedList, part.steps.count >= 2,
               !part.steps.contains(where: { $0.recipeContains(number) }) {
                unmeasured = part.steps.flatMap { directedIngredients($0, methodOnly: true) }
            }
            guard !part.name.isEmpty, !unmeasured.isEmpty else { return }
            var known = Set(part.items.map { ingredientIdentity($0.name) })
            let declared = known
            for name in unmeasured {
                guard part.items.count <= 32 else { ambiguous = true; return }
                let key = ingredientIdentity(name)
                guard known.insert(key).inserted else { continue }
                // An instruction may refer back to one listed ingredient
                // in a new state. Keep its qualifier in the step. A distinct
                // named preparation, such as hot chocolate, is not a state.
                let reference = key.recipeContains("^" + preparation + "$") ? key : key.replacingOccurrences(
                    of: #"^(?:hot|warm(?:ed)?|cold|chilled|steamed|frothed|heated|cooled)\h+"#,
                    with: "", options: .regularExpression)
                let matches = declared.filter { $0 == reference || $0.hasSuffix(" " + reference) ||
                    $0 == reference + " powder"
                }
                if !matches.isEmpty {
                    if matches.count > 1, !matches.contains(reference), conflicts.count < 8 {
                        conflicts.append("Check which ingredient the step means by \(name).")
                    }
                    continue
                }
                // Keep temperature as part of the stated direction. A
                // listed cold water and sparkling water stay distinct.
                let label = key.recipeContains(#"^(?:cold|warm|hot) water$"#) ? reference : name
                guard label == name || known.insert(ingredientIdentity(label)).inserted else { continue }
                part.items.append(.init(name: label))
                lacksAmounts = true
            }
        }

        /// A creator can name a drink without using an established beverage
        /// name. Hold the title separately until the same post provides
        /// measured ingredients, liquid and a preparation. A title card
        /// alone needs additional evidence of beverage preparation.
        mutating func resolveHeading() {
            guard part.name.isEmpty, part.hasMethod, !ambiguous else { return }
            let candidates = labels.isEmpty ? headings : labels
            let portions = part.items.filter(statedMeasure)
            let title: String
            if candidates.count == 1, let supplied = candidates.values.first {
                title = supplied
            } else if candidates.isEmpty, let phrase = openingPhrase, portions.count >= 2,
                      portions.contains(where: { phrase.ingredientKey.hasSuffix(" " + $0.name.ingredientKey) }),
                      portions.contains(where: { $0.name.recipeContains(#"\b"# + preparation + "$") }) {
                // A casual lowercase heading is weak. Require both a
                // repeated measured base and a separate drink signal.
                title = phrase
                conflicts.append("Check the drink name against the post.")
            } else { return }
            let specific = title.recipeContains(drinkHeading)
            guard portions.count >= 2, portions.contains(where: {
                guard $0.amount != nil else { return false }
                let measure = normalized($0.unit)
                return measure.recipeContains(#"^(?:ml|lit(?:er|re)s?|l|(?:fl\.?\s*)?oz|cup|shot)$"#) ||
                    (specific && ["tsp", "tbsp"].contains(measure))
            }) else { return }
            if labels.isEmpty {
                let drink = portions.contains { $0.name.recipeContains(#"\b"# + preparation + #"\b"#) }
                let method = part.steps.contains {
                    $0.recipeContains(#"\b(?:froth|brew|steep|shake|strain|steam|ice|chilled|glass|mug|cup)\b"#)
                }
                guard drink || method || specific else { return }
            }
            part.name = title
        }

        static func isStandaloneHeading(_ line: String) -> Bool {
            guard !line.recipeContains(action), !line.recipeContains(number),
                  let proposed = title(line, namedServing: false),
                  proposed.recognized || proposed.name.recipeContains(drinkHeading)
            else { return false }
            return portion(line, standalone: true) == nil
        }

        private func isReference(_ line: String, name: String, visual: Bool) -> Bool {
            // An introduction may repeat just the beverage type after
            // the full heading. A different named drink is a boundary.
            if part.items.isEmpty, !part.hasMethod, !line.recipeContains(number),
               line.recipeContains(#"^(?:i|we|this|that|my|our)\b"#),
               name.recipeContains("^" + preparation + "$"),
               part.name.placeWords.hasSuffix(" " + name.placeWords) { return true }
            guard headingPhrase(line) != line, !line.recipeContains(number) else { return false }
            if visual, line.recipeContains(#"\b(?:in|on|inside|beside|next to)\b.+\b"# + vessel + #"\b"#) {
                let words = Set(name.placeWords.split(separator: " "))
                if words.intersection(part.name.placeWords.split(separator: " ")).count >= 2 { return true }
            }
            guard line.recipeContains(#"\b(?:is|are|appears?|starts?|comes?)\h+(?:in|at|on|after)\b"#),
                  let noun = name.placeWords.split(separator: " ").last else { return false }
            return part.items.contains { $0.name.placeWords.split(separator: " ").last == noun }
        }

        var hasIngredients: Bool {
            !part.name.isEmpty && part.items.filter(statedMeasure).count >= 2
        }

        var usable: Bool {
            hasIngredients && !ambiguous && part.items.count <= 32 && part.steps.count <= 32
        }

        func draft(source: String) -> RecipeImport {
            let handle = URL(string: source)?.pathComponents.first { $0.hasPrefix("@") } ?? ""
            var draft = RecipeImport(source: source, creator: handle, drink: part)
            // A subtitle and a recording can start in the same second. A
            // repeated command after that tie clarifies which action follows.
            draft.drink.steps = part.steps.indices.sorted {
                let a = timing[$0], b = timing[$1]
                return (a.start, a.end) < (b.start, b.end)
            }.map { part.steps[$0] }
            draft.asComponent = part.name.recipeContains(#"\b(?:syrup|foam|mix|sauce|concentrate|cream|topping)$"#)
            draft.warn(part.hasMethod ? "Check the amounts and steps from the post." : "The preparation steps are missing.")
            if part.items.contains(where: { $0.amount == nil && hasAmbiguousDose($0.unit) }) { draft.warn(separatorWarning) }
            if lacksAmounts { draft.warn("Some ingredients have no amount. Check them before saving.") }
            for conflict in conflicts { draft.warn(conflict) }
            return draft
        }

        mutating func read(_ block: String, position: Int = -1, comparingOnly: Bool = false,
                           namedServing: Bool = false, allowHeading: Bool = true, videoFrame: Bool = false) {
            guard !ambiguous else { return }
            // A closed written recipe accepts only a conflicting measure.
            // Skip unrelated frames before tokenizing every line. Explicit
            // corrections without numbers are checked on the full post.
            if comparingOnly, !block.recipeContains(number),
               !block.recipeContains(#"\bdouble (?:shot of )?espresso\b"#) { return }
            var newKeys = [String: Int]()
            let lines = rows(block)
            // An attachment can provide a general introduction followed
            // by a more specific card heading. Use adjacency to the list
            // only before any ingredients or method have been assigned.
            let anchored = !comparingOnly && part.items.isEmpty && !part.hasMethod &&
                lines.lazy.filter({ beginsMeasurement($0) }).prefix(2).count == 2
            let continuation = videoFrame && position >= 0 && listPosition.map {
                $0 >= 0 && (0...5).contains(position - $0)
            } == true
            listPosition = nil
            let firstStep = part.steps.count
            var inList = false
            for (index, line) in lines.enumerated() where !priorLines.contains(line) {
                if !comparingOnly, part.items.count > 32 || part.steps.count > 32 {
                    ambiguous = true
                    return
                }
                if line.recipeContains(servingSize) {
                    if !comparingOnly, position < 0 {
                        if part.yield.isEmpty { part.yield = line }
                        else if line.lowercased() != part.yield.lowercased(), conflicts.count < 8 {
                            conflicts.append("Check the serving size. The post gives more than one.")
                        }
                    }
                    continue
                }
                if line.recipeContains(listHeading) { inList = true; continue }
                if line.recipeContains(methodHeading) {
                    inList = false
                    continue
                }
                let isAction = line.recipeContains(action)
                if isAction { inList = false }
                if !comparingOnly, !part.name.isEmpty {
                    if !isAction && line.contains("+") && !line.recipeContains(number) {
                        let fields = line.split(separator: "+", maxSplits: 12, omittingEmptySubsequences: false)
                        let ingredients = fields.compactMap { namedIngredient(String($0).recipeTrim) }
                        if (2...12).contains(fields.count), ingredients.count == fields.count {
                            unmeasured += ingredients
                            presentedList = true
                            if videoFrame { listPosition = position }
                            continue
                        }
                    }
                    if continuation, lines.count == 1, !isAction, let name = namedIngredient(line) {
                        unmeasured.append(name)
                        continue
                    }
                }
                // An explicit revision challenges an existing portion. It
                // is never a new ingredient or an extra method step.
                let revision = line.recipeContains(#"^correction\h*:|\binstead(?:\h+of\b|[.!?]*$)"#) && line.recipeContains(number)
                let field = comparingOnly || revision ? measurement(line, for: [part.name.ingredientKey]).text : line
                var portions = quantities(field, isAction: isAction)
                // Speech often lists a few measured ingredients, then
                // an indefinite addition. Retain it as unmeasured.
                if !isAction, !comparingOnly, !part.name.isEmpty, hasIngredients,
                   portions.isEmpty, line.recipeContains(#"^some\h+"#) {
                    let entries = line.components(separatedBy: " and ").prefix(6)
                    for raw in entries {
                        let item = raw.replacingOccurrences(of: #"(?i)^some\s+|\s+left over\b.*$|[.!?,]+$"#,
                                                           with: "", options: .regularExpression)
                        if let label = namedIngredient(item) { unmeasured.append(label) }
                        else if let value = portion(item, standalone: true), value.amount == nil {
                            portions.append(value)
                        }
                    }
                }
                if !isAction, !inList, portions.isEmpty, !comparingOnly,
                   index == 0, position < 0, line == line.lowercased(),
                   !line.hasSuffix("."), let candidate = title(line.capitalized, namedServing: false),
                   !candidate.recognized && !candidate.introduced {
                    openingPhrase = candidate.name
                }
                // A measured phrase can end with a drink name. The
                // measured ingredient takes precedence over a title guess.
                if !isAction, !inList, portions.isEmpty, let title = title(line, namedServing: namedServing) {
                    let adjacent = anchored && index + 1 < lines.count && beginsMeasurement(lines[index + 1])
                    if adjacent && part.items.isEmpty && !part.hasMethod &&
                        (title.recognized || title.name.recipeContains(drinkHeading)) &&
                        title.name.split(separator: " ").count > 1 &&
                        (part.name.isEmpty || part.name.split(separator: " ").count == 1 ||
                         part.name.recipeContains(#"\b(?:today|day|week|weekend|morning|afternoon|evening|month)['’]s\b"#)) {
                        part.name = title.name
                        continue
                    }
                    if title.recognized {
                        // A venue mention can end with a drink noun and
                        // precede the actual heading in the next sentence.
                        if part.name.isEmpty, headingPhrase(line) != line, index + 1 < lines.count,
                           Self.isStandaloneHeading(lines[index + 1]) { continue }
                        if !part.name.isEmpty && title.name.ingredientKey != part.name.ingredientKey {
                            // A locator or visual description can repeat
                            // part of an established name without indicating
                            // a second serving. An independent title remains
                            // a boundary even when the drinks sound alike.
                            if isReference(line, name: title.name, visual: videoFrame) { continue }
                            // A heading can be another rendering of the
                            // same name. In comparison mode it cannot add
                            // any new rows, so keep checking known doses.
                            if comparingOnly { continue }
                            ambiguous = true
                        } else { part.name = title.name }
                        continue
                    }
                    // Capitalization alone cannot turn an ingredient into a
                    // heading. Leave that row for normal portion parsing.
                    if !comparingOnly && part.name.isEmpty {
                        if title.introduced { labels[title.name.ingredientKey] = title.name }
                        else if (index == 0 || (part.items.isEmpty && title.name.recipeContains(drinkHeading))),
                                allowHeading || (position <= 6 && title.name.recipeContains(drinkHeading)) {
                            headings[title.name.ingredientKey] = title.name
                        }
                    }
                }
                if inList, portions.isEmpty, plausibleName(line), line.split(separator: " ").count <= 6,
                   !line.recipeContains(#"\b(?:buy|join|enjoy|watch|learn|find|save|today|week|comment|more|free|your|code)\b"#) {
                    portions.append(.init(name: line))
                }
                var disagrees = false
                for item in portions {
                    let key = ingredientIdentity(item.name)
                    guard let index = part.items.firstIndex(where: { ingredientIdentity($0.name) == key }) else {
                        if !comparingOnly && !revision { part.items.append(item) }
                        continue
                    }
                    let prior = part.items[index]
                    if item.amount == nil, !statedMeasure(item) { continue }
                    if prior.amount == nil, prior.unit.isEmpty, !comparingOnly, !revision {
                        part.items[index] = item
                        continue
                    }
                    // A component may use a different amount of the same
                    // ingredient. Either explicitly written dose can agree.
                    if doseKey(prior) != doseKey(item) {
                        if comparingOnly && part.items.contains(where: {
                            ingredientIdentity($0.name) == key && doseKey($0) == doseKey(item)
                        }) { continue }
                        let warning = "Check \(prior.name). The post mentions \(prior.quantity) and \(item.quantity)."
                        if !conflicts.contains(warning), conflicts.count < 8 { conflicts.append(warning) }
                        disagrees = true
                    }
                }
                if isAction, !comparingOnly, !disagrees, !revision {
                    unmeasured += directedIngredients(line)
                    let key = stepKey(line, portions: portions)
                    if let index = stepIndex[key] {
                        if !timing[index].ordered && timing[index].start >= 0 { timing[index].end = position }
                        continue
                    }
                    newKeys[key] = part.steps.count
                    timing.append((position, position, false))
                    part.steps.append(line)
                }
            }
            if part.steps.count > firstStep + 1 {
                for index in firstStep..<part.steps.count { timing[index].ordered = true }
            }
            stepIndex.merge(newKeys) { prior, _ in prior }
            priorLines.formUnion(lines)
            if priorLines.count > 512 { ambiguous = true }
        }
    }

    /// Without any unit or number, require a short ingredient phrase
    /// anchored by a recognized noun. Never derive an ingredient from a
    /// title alone or assign a quantity to an unspecified portion.
    /// A plain-text portion can come from a list in an older draft. Check
    /// the entire phrase in both representations before automatic filing.
    static func isServingMeasure(_ item: RecipePortion) -> Bool {
        let name = item.name.recipeTrim
        guard item.componentID == nil, name.count <= 72 else { return false }
        if name.recipeContains("^ice$") { return item.unit.isEmpty || item.unit == "to fill" }
        if item.unit.isEmpty, name.recipeContains(#"^(?:single|double) (?:shot of )?espresso$"#) { return true }
        let qualifier = #"(?:pinch|dash|splash|drizzle|handful|squeeze)"#
        if item.unit.recipeContains("^" + qualifier + "$") { return namedIngredient(name) != nil }
        guard item.unit.isEmpty else { return false }
        let raw = name.recipeGroups(#"^(?:a )?"# + qualifier + #" of (.+)$"#).first
        return raw.flatMap(namedIngredient) != nil
    }

    private static func namedIngredient(_ text: String) -> String? {
        guard text.count <= 58, text.split(separator: " ").count <= 5, plausibleName(text),
              text.recipeContains(#"\b(?:coffee|espresso|matcha|tea|chai|cocoa|chocolate|juice|milk|water|sugar|syrup|jam|honey|cream|foam|spice|powder|salt|ice|yogurt|seltzer|concentrate|cold brew|butter|peels?|zest|nibs|berries|seeds|chips|purée|puree)$"#),
              !text.recipeContains(#"\b(?:my|our|your|the|one|some|it|for|is|of|to|in|at|on|by|from|through|free|shop|menu|large|small|extra|using|no|without|not|too|this|made|available|instead|remaining)\b"#),
              !text.recipeContains(number), !text.recipeContains(#"\b"# + unit + #"\b"#),
              !text.recipeContains(action) else { return nil }
        return text
    }

    private static let informal = #"(?:a\h+(?:little(?: of)?|(?:bit|splash|drizzle|handful|touch|drop)\h+of)|plenty of|as much|some)"#

    /// Grammatical objects, not arbitrary words in the transcript. Keep
    /// the exact original direction for any nonspecific measure. Even a
    /// strongly named ingredient here has no numeric amount.
    private static func directedIngredients(_ text: String, methodOnly: Bool = false) -> [String] {
        let extra = methodOnly ? "brew|steam|combine|" : ""
        let phrases = text.replacingOccurrences(
            of: #"(?i)(?:,\h*|\h+)(?:and |then )?(?=(?:"# + extra + #"add|top|steep|fill|pour|froth|spoon|mix|fold|whisk)\b)"#,
            with: "\n", options: .regularExpression)
        return phrases.split(whereSeparator: \.isNewline).flatMap { phrase -> [String] in
            let line = String(phrase).trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
            guard let object = line.recipeGroups(
                #"^(?:(?:i|we|you)\h+)?(?:"# + extra + #"add|top(?: it| the drink)? with|steep in|fill (?:the |your )?(?:glass|rest|cup|mug) with|pour(?: over| in)?|spoon|froth|(?:mix|fold|whisk)(?: with| in)?)\h+(.+)$"#
            ).first else { return [] }
            let list = methodOnly ? object.replacingOccurrences(of: #",\h*(?:and\h+)?"#, with: "\n", options: .regularExpression) : object
            let pieces = list.replacingOccurrences(
                of: #"(?i)\h+(?:(?:right\h+)?into(?: the)?|with|and|&)\h+"#, with: "\n", options: .regularExpression)
                .split(whereSeparator: \.isNewline)
            let names = pieces.compactMap { piece in
                // Keep the complete command in the method. A vessel
                // following the ingredient isn't part of its name.
                let raw = methodOnly ? String(piece).replacingOccurrences(
                    of: #"(?i)^the\h+|\h+over ice$|\h+in (?:a|the|your) (?:(?:large|small|tall|mixing) )?(?:cup|glass|mug|bowl|blender|jar|pitcher|shaker)$"#,
                    with: "", options: .regularExpression) : String(piece)
                let name = raw
                    .replacingOccurrences(of: #"(?i)^"# + informal + #"\h+"#,
                                          with: "", options: .regularExpression)
                    .replacingOccurrences(of: #"(?i)\h+(?:over it|as (?:you|we|i)\b.*|(?:while|until|when)\b.*|for (?:\d+|\p{L}+) (?:min(?:ute)?s?|sec(?:ond)?s?))$"#,
                                          with: "", options: .regularExpression)
                return namedIngredient(name)
            }
            // A lone serving direction ("serve over ice") belongs
            // in the method. An explicitly enumerated list can name ice
            // alongside measured or unmeasured ingredients.
            if names.count == 1, names[0].ingredientKey == "ice",
               !object.recipeContains(number) { return [] }
            return names
        }
    }

    // One overlay can give an abbreviated version of the same spoken step.
    // Compare short commands by their action and doses, preserving qualifiers
    // such as a timer or a temperature and repeats within one written method.
    private static func stepKey(_ line: String, portions: [RecipePortion]) -> String {
        let text = line.replacingOccurrences(of: #"(?i)^(?:first|then|next|now|finally),?\s+"#, with: "", options: .regularExpression)
        if !portions.isEmpty, let verb = text.recipeGroups(#"^([\p{L}]+)\s+"#).first,
           !text.recipeContains(#"\b(?:until|over|into|for|after|before|then|seconds?|minutes?)\b"#) {
            let doses = portions.map { "\(doseKey($0)) \($0.name.ingredientKey)" }
            return verb.lowercased() + " " + doses.joined(separator: " ")
        }
        return text.placeWords
    }

    // Compare at the same six decimal places as the displayed measure so
    // an OCR fraction and its spoken decimal do not create a false conflict.
    private static func doseKey(_ item: RecipePortion) -> String {
        guard item.amount != nil else { return item.unit }
        return String(item.quantity.prefix { !$0.isWhitespace }) + " " + normalized(item.unit)
    }

    static func isInstruction(_ line: String) -> Bool {
        line.recipeContains(action)
    }

    // Words such as "warm" and "filter" can modify a beverage name.
    // Require a method cue before interpreting those as instructions.
    private static let action = #"^(?:in (?:a|the|your) (?:bowl|glass|mug|jar|blender),?\s+)?(?:(?:first|then|next|now|finally|after that|at home|luego|después|puis|ensuite),?\s+)?(?:(?:i|we|you)\s+)?(?:"# +
        #"top(?=\s+(?:(?:the|your|it|this|with)\b|[\d.,/½¼¾⅓⅔⅛]+\s*"# + unit + #"\b))|"# +
        #"(?:take|remove)\h+(?:(?:it|this|the \p{L}+)\h+)?(?:off|from)\h+(?:the )?(?:heat|burner|stove|flame|oven|fridge)|"# +
        #"start with|finish with|put|split|soak|fold|toast|roast|grind|whip|beat|infuse|muddle|layer|squeeze|spread|mash|swirl|blitz|add|combine|whisk|pour|stir|pull|heat|bring|simmer|boil|steep|strain|cool|dissolve|fill|blend|shake|froth|steam|melt|brew|mix|drizzle|garnish|sprinkle|dust|spoon|sift|refrigerate|chill|serve|"# +
        #"(?:warm|filter)(?=\s+(?:[&+]\h+\p{L}+|the|it|this|your|over|into|through|until|before|gently|for|using|up|\d+|(?:"# + spokenCount + #")\h+"# + unit + #")\b)|store(?=\s+(?:in|chilled|covered|cold|refrigerated|for|up to)\b)|"# +
        #"cuela|filtra|espolvorea|revuelve|remueve|exprime|mezcla|añade|sirve|bate|agrega|vierte|calienta|hierve|licúa|m[eé]lang(?:er|ez)|ajout(?:er|ez)|vers(?:er|ez)|serv(?:ir|ez)|chauff(?:er|ez)|batt(?:re|ez)|fouett(?:er|ez)|remu(?:er|ez)|filtr(?:er|ez))\b"#
    private static let listHeading = #"^(?:ingr[eé]dients?|ingredientes|(?:what )?(?:you|we)(?:['’]ll| will)? need)\h*:?$"#
    private static let methodHeading = #"^(?:steps|method|directions|instructions|preparaci[oó]n|pr[eé]paration):?$"#
    private static let introduction = #"(?:(?:(?:here['’]s|this is|here is) )?how (?:to|i|we|you) (?:make|prepare|brew|mix)|(?:let['’]s|to|we|i) (?:make|prepare|brew|mix)|making (?=an? |my |our )|(?:today[, ]+)?(?:we['’]re|i['’]m|we are|i am) (?:making|preparing|brewing|mixing|serving|drinking|sipping)|(?:hoy |ahora )?(?:preparamos|hacemos|(?:voy|vamos) a (?:preparar|hacer))|recipe for|receta de|recette de|(?:drink|recipe|receta|recette)\s*:)"#
    // Match the preparation vocabulary used by Mugshot's drink analysis.
    // Keep this text-only route available inside the share extension.
    static let preparation = #"(?:latte|mocha|cold brew|cappuccino|espresso(?: [\p{L}-]+)?|caf[eé] au lait|coffee|flat white|drip|pour[- ]over|chemex|french press|aeropress|nitro|doppio|ristretto|lungo|tea|chai|matcha|hojicha|hot chocolate|cocoa|americano|macchiato|frappe|smoothie|affogato|cortado|syrup|sauce|foam|lemonade|tonic|concentrate)"#
    // These can also be individual ingredients, serving descriptions or
    // tools. Use only as a provisional heading, never as an ingredient stop.
    static let drinkHeading = #"\b(?:milk|milkshake|shake|shaker|smoothie|slush(?:ie)?|freeze|cooler|refresher|lassi|soda|spritz|fizz|punch|mocktail|juice|cream|fog|dalgona|steamer|chocolate|fr[ií][oa]|helad[oa])$"#
    private static let unit = #"(?:ml|millilit(?:er|re)s?|lit(?:er|re)s?|l|fl\.?\s*oz|ounces?|oz|g|grams?|kg|mg|cups?|teaspoons?|tablespoons?|tbsp|tsp|shots?|pumps?|scoops?|drops?|parts?|dash(?:es)?|pinch(?:es)?|slices?|sticks?|bags?|sprigs?|tazas?|ramas?|pods?|cubes?|leaves|leaf|cucharadas?|cucharaditas?|gramos?)"#
    private static let smallNumbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
                                       "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let digit = "(?:" + smallNumbers.prefix(9).joined(separator: "|") + ")"
    private static let cardinal = "(?:" + smallNumbers.joined(separator: "|") + "|(?:" +
        tens.joined(separator: "|") + ")(?:[ -]" + digit + ")?)"
    private static let integer = "(?:(?:" + digit + "|a) hundred(?: (?:and )?" + cardinal + ")?|" + cardinal + ")"
    private static let number = #"(?:\.?\d|[½¼¾⅓⅔⅛⅜⅝⅞]|\b(?:"# + cardinal + #"|half|a quarter|a hundred|a(?= "# + unit + #"\b))\b)"#
    private static let counted = #"(?:bananas?|lemons?|limes?|cloves?|dates?|berries|oranges?|cherries|peaches?)"#
    private static let spokenCount = #"(?:(?:a|one)[ -])?(?:half|quarter)(?: (?:of )?an?)?|"# + integer + #"|a"#
    // Count finished servings separately from measured ingredients.
    private static let servingSize: String = {
        let count = #"(?:[1-9]\d?|a single|"# + cardinal + ")"
        let servings = #"(?:servings?|drinks?|cups?|glasses|glass|mugs?|portions?)"#
        return #"^(?:(?:serves|makes|yields?)\h*:?\h*"# + count + #"(?:\h+"# + servings +
            #")?|"# + count + #"\h+(?:servings?|portions?))\.?$"#
    }()
    // Match the whole measure, not just the digit at its end. A range,
    // mixed fraction or quantity in two units is still only one portion.
    private static let numericMeasure = #"(?:[.,]?\d[\d.,/½¼¾⅓⅔⅛⅜⅝⅞]*|[½¼¾⅓⅔⅛⅜⅝⅞])(?:\h+(?:\d+/\d+|[½¼¾⅓⅔⅛⅜⅝⅞]))?"#
    private static let measurePattern = "(?:" + numericMeasure + #"(?:\h*(?:[-–—]|to|or)\h*"# +
        numericMeasure + #")?\h*|(?:"# + spokenCount + #")\h+)"# + unit + #"\b"#
    private static let measureStarts = try? NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\d/.,])"# + measurePattern + #"\.?\s+(?=\p{L})"#)

    private static let leadingMeasure = try? NSRegularExpression(pattern: #"(?i)^\h*"# + measurePattern)

    static func beginsMeasurement(_ line: String) -> Bool {
        leadingMeasure?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    private static let price = #"(?:\p{Sc}\s*\d|\d\s*(?:\p{Sc}|(?:usd|mxn|eur|cad|cents?|dollars?|pesos?)\b))"#

    /// A board can carry a drink title, sizes, prices and an "Add …" offer.
    /// Require independent evidence of preparation in that context. Neither a
    /// price in the introduction nor a separate menu erases a real recipe.
    private enum Context { case ordinary, listing, review }
    private static let commercial = #"\b(?:use (?:my |our |the )?(?:promo )?(?:code|coupon)|coupon code|promo code|free shipping|ships? (?:worldwide|to|in)|orders? over|buy (?:now|today|one|two)|add(?:\h+\w+){0,3}\h+to\h+(?:(?:your|my|the)\h+)?(?:cart|basket|bag)|checkout|shop (?:our|the|now)|on sale|discount|available now|pre[- ]?order)\b|\d+\s*%\s*off\b"#
    // Introductory chatter and promotions often surround a method. A
    // promotional imperative can start with an ordinary cooking verb.
    private static let audience = #"^(?:thank(?:s| you)|welcome|hi|hey|hello|good (?:morning|evening)|(?:join|tell|tag|send|message|watch|meet) (?:me|us|a friend))\b|\b(?:giveaway|contest|pre[- ]?orders?|in[- ]stores?|everyone|everybody|followers?|limited (?:release|edition|time))\b|^(?:(?:our|my|your|next)\b.*\b(?:drop|launch|sale|tomorrow)|\w+ (?:it )?up your)\b"#

    private static func context(_ caption: String, _ evidence: [SocialEvidence]) -> Context {
        let text = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        let menu = #"\b(?:menus?|prices?|add[- ]ons?|my order|order now)\b|\b\d+\s*(?:oz|ml)\s+(?:small|medium|large|regular|latte|mocha|cappuccino)\b"#
        let priceList = #"(?m)^\h*\d{1,3}[.,]\d{2}\h+(?!"# + unit + #"\b)\p{L}"#
        let offer = text.recipeContains(commercial)
        guard offer || text.recipeContains(price) || text.recipeContains(menu) || text.recipeContains(priceList) else {
            return text.recipeContains(#"#ad\b|\b(?:sponsored|link in (?:bio|profile)|shop now|paid partnership|affiliate|gifted)\b"#) ? .review : .ordinary
        }
        if text.recipeContains(#"\b(?:recipe|drink|receta|recette|ingr[eé]dients?|ingredientes|method|directions|instructions|preparación)\s*:"#) { return .review }
        let method = #"(?m)(?:^|[.!?•])\h*(?:whisk|combine|simmer|stir|blend|shake|froth|steep|strain|mezcla|licúa|mélangez)\b"#
        if offer, !caption.recipeContains(commercial) {
            if caption.recipeContains(method) { return .review }
            // A separate sales overlay is not part of a written list or
            // its independently supplied spoken method. Keep it for review.
            if evidence.contains(where: { $0.kind == .speech && $0.text.recipeContains(method) }),
               caption.split(whereSeparator: \.isNewline).prefix(32).filter({
                   let item = RecipePortion.parse(String($0))
                   return item.amount != nil && !item.unit.isEmpty && !invalidQuantity(item)
               }).count >= 2 { return .review }
        }
        return text.recipeContains(method) && (!offer || text.recipeContains(#"\b(?:recipe|ingredients|method|steps)\b"#)) ? .review : .listing
    }

    /// Split typography and sentence boundaries before classifying each
    /// phrase. Keep decimal separators, quantities and fractions intact.
    private static func rows(_ block: String) -> [String] {
        // An ingredient card may put one label above its measurement.
        // Require the whole card, never pair a partial line with text
        // from the next image, and leave larger tables to the row reader.
        if block.contains("\n") {
            let pair = block.split(whereSeparator: \.isNewline)
            if pair.count == 2 {
                let label = String(pair[0]).recipeTrim
                let dose = String(pair[1]).recipeTrim
                if beginsMeasurement(dose), dose.recipeContains("^" + measurePattern + #"\.?$"#),
                   plausibleName(label), !label.recipeContains(action), !label.recipeContains(listHeading),
                   !label.recipeContains(#"\b(?:serves?|yield|makes?|per|size|price|total)\b"#) {
                    return [dose + " " + label]
                }
            }
        }
        let lines = block
            // Arrows delimit commands, including several on one line.
            // A symbol between two measurements cannot decide a dose.
            .replacingOccurrences(of: #"(?i)[\u2190-\u21FF\u2794-\u27BF]\uFE0F?\h*(?="# + action.dropFirst() + ")",
                                  with: "\n", options: .regularExpression)
            // In a narrated introduction, the command after the comma is
            // the first step. Keep commas inside ingredients and doses.
            .replacingOccurrences(of: "(?im)^(" + introduction + #"\h+[^.,!?\n]{2,90}),\h+(?="# +
                                  action.dropFirst() + ")", with: "$1\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(?:c\.|cuill[eè]res?)\h+[aà]\h+caf[eé]\b"#, with: "tsp", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(?:c\.|cuill[eè]res?)\h+[aà]\h+soupe\b"#, with: "tbsp", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\b(ingr[eé]dients?|method|directions|steps|instructions|ingredientes|preparaci[oó]n|pr[eé]paration)\h*:"#,
                                  with: "\n$1:\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?im)^\h*(?:[•*]\h*)?([\p{L}][\p{L} ’'-]{1,65}?)\h*[-–—:•·]\h*([\d,./½¼¾⅓⅔⅛⅜⅝⅞]{1,24}\h*"# + unit + #")\.?\h*$"#,
                                  with: "$2 $1", options: .regularExpression)
            // A title introduces a whole portion, including its ingredient.
            // A bare quantity after the colon measures the label on its left.
            .replacingOccurrences(of: #"(?i)(\b(?:"# + preparation + #"|recipe))\h*:\h*(?=[\d.,/½¼¾⅓⅔⅛⅜⅝⅞\h]{1,24}"# + unit + #"\.?\h+\p{L})"#,
                                  with: "$1\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\h+(?=(?:step\h+)?\d{1,2}[.)]\h+\p{L})"#, with: "\n", options: .regularExpression)
            // A dash between two numbers is a range, even with spaces.
            .replacingOccurrences(of: #"(?<=[.!?])\h+|(?<![\h\d½¼¾⅓⅔⅛⅜⅝⅞])\h+[-–—]\h+|\h*[·∙]\h*(?=[\d½¼¾⅓⅔⅛⅜⅝⅞])|[•*;]"#,
                                  with: "\n", options: .regularExpression)
            .split(whereSeparator: \.isNewline)
        var output = [String]()
        for raw in lines.prefix(160) where raw.count <= 512 {
            if String(raw).recipeContains(price) || String(raw).recipeContains(commercial) { continue }
            let line = String(raw.prefix { $0 != "#" }).recipeTrim
                .replacingOccurrences(of: #"(?i)^(?:(?:step\s+)?\d{1,2}[.)]\h+|[-–—·]\h*)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .symbols.union(.whitespaces).union(CharacterSet(charactersIn: "\u{fe0f}")))
            guard !line.isEmpty, !SocialVisualEvidence.isInterfaceLabel(line), !line.recipeContains(audience),
                  !line.recipeContains(#"(?:^like (?:and|this|for)\b|https?:|www\.|@|\b(?:follow|subscribe|bio|sponsored|link|shop|discount|sale|cart|promo|caption|likes|comments?|views?|followers?|sold)\b)"#)
            else { continue }
            // A narrator can give the title and first measure together.
            // Require the title itself to name a beverage. A generic claim
            // such as "my kit starts with ..." cannot supply a drink name.
            if let clause = introductoryDose(line) {
                output += clause
            } else if let last = output.last, last.recipeContains(#"^[\d½¼¾⅓⅔⅛⅜⅝⅞./, ]+\s*"# + unit + #"\.?(?:\s+of)?$"#),
               plausibleName(line), !line.recipeContains(action) {
                output[output.count - 1] += " " + line
            } else { output += SocialVisualEvidence.measuredColumns(line) }
        }
        return output
    }

    /// Only after the grammar has validated a cardinal. Speech systems
    /// alternate hyphens and spaces. Foundation may parse "twenty five"
    /// as 2005, so evaluate just the validated words directly.
    private static func cardinalValue(_ words: String) -> Int? {
        var amount = 0
        for word in words.split(whereSeparator: { $0 == " " || $0 == "-" }).map(String.init) {
            if word == "hundred" { amount *= 100 }
            else if word == "a" { amount = 1 }
            else if let index = smallNumbers.firstIndex(of: word) { amount += index + 1 }
            else if let index = tens.firstIndex(of: word) { amount += (index + 2) * 10 }
            else if word != "and" { return nil }
        }
        return (1...999).contains(amount) ? amount : nil
    }

    private static func introductoryDose(_ text: String) -> [String]? {
        if let offered = text.recipeGroups(#"^save this (.{2,55}?)(?: for [\p{L} ]{1,32})?[!.]?$"#).first,
           offered.recipeContains(drinkHeading), title(offered, namedServing: false) != nil { return [offered] }
        if text.recipeContains(#"^for\b"#) {
            let named = text.recipeGroups(#"^for\h+(.{2,75}?),?\h+(?:i|we|you)(?:['’]ll| will)?\h+(?:use|need|like)\h+(.{2,360})$"#)
            if named.count == 2, title(named[0], namedServing: false)?.recognized == true,
               named[1].recipeContains("^" + number) { return named }
            if let split = text.range(of: #"(?i),?\h+(?="# + action.dropFirst() + ")", options: .regularExpression) {
                let label = String(text[..<split.lowerBound].dropFirst(4))
                let command = String(text[split.upperBound...])
                if let serving = title(label, namedServing: false), command.recipeContains(number),
                   serving.recognized || serving.name.recipeContains(drinkHeading) {
                    return [serving.name, command]
                }
            }
        }
        guard text.recipeContains(#"\b(?:starts?|begins?|takes|is)\b"#) else { return nil }
        let groups = text.recipeGroups(#"^(.{2,75}?)\s+(?:starts? with|begins? with|is(?: just)?)\s+(.{2,360})$"#)
        if groups.count == 2, title(groups[0], namedServing: false)?.recognized == true,
           groups[1].recipeContains("^" + number) { return groups }
        if let name = text.recipeGroups(#"^(.{2,75}?)\s+takes\s+.{1,60}\s+to (?:make|prepare)[.!]?$"#).first,
           title(name, namedServing: false)?.recognized == true { return [name] }
        return nil
    }

    /// A speaker or caption can move from naming a drink to serving
    /// context, a location or another sentence. Stop only after a recognized
    /// beverage phrase, preserving multiword names and the full source for
    /// the independent venue and method readers.
    private static func headingPhrase(_ line: String) -> String {
        guard let split = line.range(of: #"(?i)\h+(?:(?:at|on|in|for|from|that|which|is|was|are|with|by|when|whenever|because|before|after|while)\b|[/|·•—]|\p{So})|[!?]\h"#,
                                     options: .regularExpression) else { return line }
        let name = String(line[..<split.lowerBound]).recipeTrim
        guard name.recipeContains(#"\b"# + preparation + "$") || name.recipeContains(drinkHeading) else { return line }
        return name
    }

    private static func title(_ raw: String, namedServing: Bool) -> (name: String, recognized: Bool, introduced: Bool)? {
        guard let first = raw.first, !first.isNumber, raw.count <= 320 else { return nil }
        let label = namedServing && raw.recipeContains(#"^(?:drink|recipe|receta|recette)\s*:"#)
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .!?:"))
            .replacingOccurrences(of: #"(?i)\h+\((?:(?:makes?|serves?|yields?)\h+)?(?:\d{1,2}(?:\h+(?:cups?|drinks?|servings?|glasses))?|pitcher|single serving|one serving)\)$"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\h+(?:at home|caser[oa])$"#, with: "", options: .regularExpression)
        // Accessibility descriptions can wrap the very same title in a
        // sentence. Remove the label, not the identity of the named drink.
        // A provider's accessibility label can quote the actual heading.
        let described = trimmed.recipeGroups(#"\b(?:reads?|says?|titled?|label(?:l)?ed)\h*:?\h*["“«]([^"”»]{2,72})["”»]$"#).first
        let body = (described ?? trimmed)
            .replacingOccurrences(of: #"(?i)^(?:we|i)(?: have|['’]ve got) (?:an?|our|my) (?:new |favou?rite )?"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(
            of: #"(?i)^(?:(?:an?|the|our|my) )?(?:(?:photo|image|picture) of (?:the |a )?)?(?:recipe(?: card)?|ingredient list) for "#,
            with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)^" + introduction + #"\h*"#, with: "", options: .regularExpression)
        let phrase = body
            .replacingOccurrences(of: #"(?i)^(?:this is|here(?: is|['’]s)|(?:my|our) (?:take|spin) on|inspired by|tried)\h+"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)^(?:an?|the|my|this|un|una|today['’]s|recipe\h*[/|]+)\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\s+recipe\b.*$"#, with: "", options: .regularExpression)
        let text = headingPhrase(phrase)
        guard text.count <= 76, text.split(separator: " ").count <= 7,
              text.recipeContains(#"^[\p{L}][\p{L}\p{M} &’'-]*$"#),
              !text.recipeContains(#"\b(?:you|i|we|try|order|want|buy|buying|need|and|or|with|from|add|at|got|(?:double|single)(?=\h+(?:shot|espresso))|shop|save|find|follow|making|loves?|likes?|enjoys?|takes?|stop|made|works?|thinks?)\b"#)
        else { return nil }
        let recognized = label || text.recipeContains(#"\b"# + preparation + #"(?: helad[oa]| frío| (?:de|con) [\p{L} ]{2,30})?$"#) ||
            text.recipeContains(#"^(?:t[eé] de|caf[eé] (?:de|con)) [\p{L} ]{2,36}$"#)
        let introduced = trimmed != body
        if !recognized && !introduced {
            let words = text.split(separator: " ")
            let capitalized = words.allSatisfy { $0.first?.isUppercase == true || $0.count <= 2 } &&
                words.filter { $0.first?.isUppercase == true }.count >= 2
            guard (2...5).contains(words.count), (capitalized && !raw.hasSuffix(".")) || text.recipeContains(drinkHeading),
                  !text.recipeContains(#"\b(?:my|the|our|your|what|for|some|of|to|ingredients?|method|steps?|coffee shop|cafe)\b"#)
            else { return nil }
        }
        let name = text == text.lowercased() || text == text.uppercased() ? text.capitalized : text
        return (name, recognized, introduced)
    }

    private static func ingredientIdentity(_ name: String) -> String {
        let key = String(name.prefix { $0 != "(" }).ingredientKey
        return key.hasPrefix("the ") ? String(key.dropFirst(4)) : key
    }

    private static func plausibleName(_ text: String) -> Bool {
        if text.recipeContains(#"^half (?:and|&) half$"#) { return true }
        return text.count <= 70 && text.recipeContains(#"^[\p{L}][\p{L}\p{M} ’'-]+(?: \((?:optional|hot|warm|cold|chilled|iced|frozen|room temperature)\))?$"#) &&
            !text.recipeContains(#"\b(?:or|and|with|then|until|into|for|over|while|follow|shop|minutes?|seconds?|times|views?|likes?|servings?|recipe|sold)\b"#)
    }

    private static func normalized(_ value: String) -> String {
        switch value.ingredientKey {
        case "teaspoon", "teaspoons", "cucharadita", "cucharaditas": return "tsp"
        case "tablespoon", "tablespoons", "cucharada", "cucharadas": return "tbsp"
        case "milliliter", "milliliters", "millilitre", "millilitres": return "ml"
        case "gram", "grams", "gramo", "gramos": return "g"
        case "ounce", "ounces": return "oz"
        case "taza", "tazas": return "cup"
        case "rama", "ramas", "sticks": return "stick"
        case "leaves": return "leaf"
        case "slices", "cubes", "pods", "bags", "sprigs": return String(value.ingredientKey.dropLast())
        case "shots", "cups", "drops", "scoops", "pumps": return String(value.ingredientKey.dropLast())
        default: return value.ingredientKey
        }
    }

    private static func targets(_ name: String, in titles: [String]) -> [Int] {
        let key = name.ingredientKey.replacingOccurrences(of: #"^(?:our|my|the|that|this) "#,
                                                          with: "", options: .regularExpression)
        let exact = titles.indices.filter { titles[$0] == key }
        return exact.isEmpty ? titles.indices.filter { titles[$0].hasSuffix(" " + key) } : exact
    }

    /// Strip only grammatical framing around a measurement. Restrict
    /// this to comparisons with an existing ingredient, so a stray number
    /// in narration can never introduce a serving or fill a missing dose.
    private static func measurement(_ line: String, for titles: [String]) -> (text: String, targets: [Int]) {
        guard line.recipeContains(number) else { return (line, []) }
        let field = line.replacingOccurrences(of: #"(?i)^correction\h*:\h*|\h+instead(?:\h+of\b.*|[.!?]*$)"#,
                                              with: "", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)^(?:(?:i|we|you)\h+(?:actually\h+)?)?(?:use|used|using|need|needed|(?:[\p{L}]+\h+){0,5}(?:shows?|showing|lists?|listing))\h+(?:(?:just|only|exactly)\h+)?(?="# + number + ")",
                with: "", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)(?:\h+(?:(?:per|for|in)\h+(?:(?:my|the|a|this|each|one)\h+)?(?:cup|glass|mug|serving|drink|batch|mine)|today|this time|here)\b){1,2}[.!?]*$"#,
                with: "", options: .regularExpression)
        let directed = field.recipeGroups(#"^(.+?)\h+(?:in|into|for)\h+([\p{L} ’'-]{2,75})[.!?]*$"#)
        if directed.count == 2 {
            let matches = targets(directed[1], in: titles)
            if !matches.isEmpty { return (directed[0], matches) }
        }
        return (field, [])
    }

    /// Retain instructions around a personal aside. The generic reader
    /// sometimes passes us a whole paragraph as one step.
    static func methodText(_ step: String) -> String? {
        let reaction = #"^(?:(?:i|we)\h+(?:love|enjoy|adore)\h+(?:it|this|these)|(?:(?:it|this)\h+)?keeps?\h+(?:me|us)\h+|follow\h+(?:me|us)|subscribe|swipe\h+(?:for|to))\b"#
        guard step.recipeContains("(?m)(?:^|[.!?])\\h*" + reaction.dropFirst()) else { return step }
        let retained = step.replacingOccurrences(of: #"(?<=[.!?])\h+"#, with: "\n", options: .regularExpression)
            .split(whereSeparator: \.isNewline).map(String.init)
            .filter { !$0.recipeContains(reaction) || $0.recipeContains(#"\d"#) }
        return retained.isEmpty ? nil : retained.joined(separator: " ")
    }

    // Presentation clauses are not ingredients. Strip only affirmative
    // directions that actually introduce a quantity.
    private static let leadIn = #"(?i)^(?:(?:for (?:a|one|this|each|the) (?:drink|cup|glass|serving|one)|for mine|in (?:a|the|my|your) (?:(?:little|small|large|tall) )?(?:cup|jug|bowl|glass|jar|mug|blender)),?\h+)?"# +
        #"(?:(?:(?:all )?(?:i|we|you)\h+(?:use|need|have|want|like|(?:am |are )?using|made (?:this|it) with|(?:nearly )?forgot to mention)|there(?:['’]s| is| are)|"# +
        #"(?:i|we|you)(?:['’]ll| will) need|i['’]m using|(?:i|we|you)['’]ve (?:got|chilled|brewed|prepared)|"# +
        #"(?:my )?recipe(?: card)? (?:reads|says|lists|is)|it['’]s|use|then|and|next)(?: is| the)?\h+)?(?="# + number + ")"
    private static let mixedFraction = #"(?i)\b(\d{1,5}|"# + cardinal +
        #")\h+(?:and|y|et)\h+(\d{1,5}/\d{1,5}|[½¼¾⅓⅔⅛⅜⅝⅞]|(?:a |one )?(?:half|quarter))(?=\h*"# + unit + #"\b)"#
    private static let boundary: String = {
        let join = #"(?i)(?<!hundred)(?:\s+(?:and|with|plus|in|into|on|onto|over|con|y)|[,&](?:\s+(?:and|then))?)\s+"#
        let command = "(?:" + action.dropFirst() + #"\s+(?:(?:in|with|over|into|on|onto)\s+)?)?"#
        // A spoken fraction can also be part of an ingredient name.
        let fraction = #"(?!half\b(?!\h+(?:(?:of )?an?\h+)?"# + unit + #"\b))"#
        return "(?:" + join + command + #"|\h*\+\h*)"# + fraction + "(?=" + number + "|" + informal + #"\b)"#
    }()

    private static let vessel = #"(?:cups?|glass(?:es)?|mugs?|jars?|bowls?|blenders?|kettles?|pots?|pans?|saucepans?|pitchers?|decanters?|tumblers?|shakers?|bottles?|highballs?|jugs?|flasks?|carafes?)"#
    private static let tool = #"(?:blenders?|frothers?|mixers?|whisks?|grinders?|kettles?|shakers?|steamers?|strainers?|sieves?|wands?|scales?|thermometers?)"#

    /// Parse just the object of a measure. Timers, equipment and the
    /// destination of a pour stay in the original instruction. All measured
    /// targets have already been split off as separate fields at this point.
    private static func measurementField(_ phrase: String, isAction: Bool) -> String {
        var field = phrase.replacingOccurrences(
            of: #"(?i),?\h+(?:to taste|last|overnight|in there|here$|on top|(?:in|into|to) it|depend(?:s|ing) on|(?:in|into|to|around)\h+(?:an? |your |the )?(?:[\p{L}-]+\h+){0,2}"# +
                vessel + #"|(?:and|then)\s+(?:"# + action.dropFirst() + #"|you['’]re done))\b.*$"#,
            with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        guard isAction else { return field }

        field = field.replacingOccurrences(
            of: #"(?i),?\h+(?:(?:until|till|while|once|when|into|onto|over)\h+\p{L}|for\h+(?:\d+|"# +
                cardinal + #")\h*(?:mins?|minutes?|secs?|seconds?|hours?)\b).*$"#,
            with: "", options: .regularExpression)
        // A comma can resume an unmeasured list after a quantity.
        if let comma = field.firstIndex(of: ","),
           field[field.index(after: comma)...].first?.isWhitespace == true,
           plausibleName(String(field[field.index(after: comma)...]).recipeTrim) {
            field = String(field[..<comma])
        }
        return field.replacingOccurrences(
            of: #"(?i)\h+(?:in\h+)?(?:separately|individually|gently|slowly|carefully|gradually|together|immediately)$"#,
            with: "", options: .regularExpression)
    }

    private static func quantities(_ input: String, isAction: Bool) -> [RecipePortion] {
        var words = input.replacingOccurrences(of: #"[.!?]+$"#, with: "", options: .regularExpression)
        guard words.recipeContains(number) || (isAction && words.recipeContains(#"\bdouble (?:shot of )?espresso\b"#)) else {
            return isAction ? [] : portion(words, standalone: true).map { [$0] } ?? []
        }
        let prefix = isAction ? "(?i)" + action + #"(?:\s+(?:in|with|over|into|on|onto|together)\b)?\s*"# : leadIn
        words = words.replacingOccurrences(of: prefix, with: "", options: .regularExpression)
        // Keep the integer and fraction together before separating doses.
        return words.replacingOccurrences(of: mixedFraction, with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: boundary, with: "\n", options: .regularExpression)
            .split(whereSeparator: \.isNewline).flatMap { phrase -> [RecipePortion] in
                let field = measurementField(String(phrase).recipeTrim, isAction: isAction)
                if field.contains(" / ") {
                    // A slash separates ingredients only when each side
                    // stands alone. A ratio or second unit isn't a new row.
                    let sides = field.components(separatedBy: " / ")
                    let items = sides.compactMap { portion($0.recipeTrim, standalone: !isAction) }
                    if items.count == sides.count && items.allSatisfy({ $0.amount != nil }) { return items }
                }
                // A timed cue can contain a whole list with no punctuation.
                // Only separate it if every segment is an independent dose.
                if let matches = measureStarts?.matches(in: field, range: NSRange(field.startIndex..., in: field)),
                   (2...12).contains(matches.count), matches.first?.range.location == 0 {
                    let starts = matches.compactMap { Range($0.range, in: field)?.lowerBound } + [field.endIndex]
                    let items = zip(starts, starts.dropFirst()).compactMap {
                        portion(String(field[$0..<$1]).recipeTrim, standalone: false)
                    }
                    if items.count == matches.count { return items }
                }
                return portion(field, standalone: !isAction).map { [$0] } ?? []
            }
    }

    // Without a locale, 1,000 ml may mean a liter or a milliliter. A
    // fractional value below one (0,625) is unambiguous in either style.
    private static let ambiguousDecimal = #"[1-9]\d{0,2}[.,]\d{3}(?!\d)"#
    static let separatorWarning = "Check whether the separator marks decimals or thousands."

    static func hasAmbiguousScale(_ number: String) -> Bool {
        number.recipeContains("^" + ambiguousDecimal + "$")
    }

    /// A formatted list can bypass the ordinary draft reader. Leave a
    /// retraction or uncertain quantity on the path that keeps warnings.
    static func canUseFormattedCaption(_ text: String) -> Bool {
        text.utf8.count <= 8192 && !hasAmbiguousDose(text) && !retractsMeasurement(text, [])
    }

    private static func hasAmbiguousDose(_ text: String) -> Bool {
        guard text.contains(",") || text.contains(".") else { return false }
        return text.recipeContains(#"(?<![\d.,])"# + ambiguousDecimal + #"\h*"# + unit + #"\b"#)
    }

    /// Caption and photo lists must agree on a printed dose. A short
    /// lowercase cooking abbreviation can denote cups. Never expand the
    /// corresponding temperature notation into a volume.
    static func listedAmount(_ text: String) -> RecipePortion? {
        var row = text
        if row.contains("c") || row.contains("C") {
            guard row.range(of: #"^\d+(?:[.,]\d+)?\h*C\b"#, options: .regularExpression) == nil,
                  !row.recipeContains(#"^\d{2,}(?:[.,]\d+)?\h*c\h+"#) else { return nil }
            row = row.replacingOccurrences(of: #"^([\d.,/ ½¼¾⅓⅔⅛⅜⅝⅞]+)c\.?\h+"#, with: "$1 cup ", options: .regularExpression)
        }
        if hasAmbiguousDose(row) {
            let uncertain = row.recipeGroups("^(" + ambiguousDecimal + #"\h*"# + unit + #")\s+(?:of )?(.+)$"#)
            if uncertain.count == 2, uncertain[1].count <= 70,
               plausibleName(uncertain[1].replacingOccurrences(of: #"\s*\([\p{L} ]+\)$"#, with: "", options: .regularExpression)) {
                return RecipePortion(name: uncertain[1], unit: uncertain[0])
            }
            return nil
        }
        let item = RecipePortion.parse(row)
        return item.amount == nil ? nil : item
    }

    /// Measured nouns need no ingredient dictionary. Keep a bare noun or
    /// imprecise kitchen measure only on a standalone ingredient row.
    private static func portion(_ value: String, standalone: Bool) -> RecipePortion? {
        if value.recipeContains(#"^(?:an? )?double (?:shot of )?espresso$"#) {
            return RecipePortion(name: "espresso", amount: 2, unit: "shots")
        }
        if standalone {
            let soft = value.recipeGroups(#"^(?:a )?(splash|pinch|dash|drizzle|handful|spoonful)\s+(?:of\s+)?(.+)$"#)
            if soft.count == 2, plausibleName(soft[1]) { return RecipePortion(name: soft[1], unit: soft[0].lowercased()) }
            if value.recipeContains(#"^(?:ice(?: cubes| to fill)?|(?:oat |soy |almond |whole )?milk(?: of choice)?|water|espresso|salt|sugar|hielo|leche|agua)$"#) {
                return RecipePortion.parse(value)
            }
        }
        // Keep indefinite garnishes in the original direction. In
        // particular, an article does not establish a numeric dose.
        guard !value.recipeContains(#"^a (?:pinch|dash)\b"#), value.recipeContains(number) else { return nil }
        var row = value
        // Require a grammatical cardinal immediately before a unit or
        // counted item. Adjacent digits never become a single number.
        let spoken = row.recipeGroups("^(" + spokenCount +
            #"|\d{1,5})( (?:\d{1,5}/\d{1,5}|[½¼¾⅓⅔⅛⅜⅝⅞]|(?:a |one )?(?:half|quarter)))?\s+(?=(?:"# + unit + "|" + counted +
            #"|(?:[\p{L}’-]+ ){1,3}(?:leaves|pods?|sticks?|cubes?|bags?|sprigs?|slices?))\b)"#)
        if spoken.count == 2 {
            let word = spoken[0].lowercased()
            var amount: String
            if word.contains("half") { amount = "1/2" }
            else if word.contains("quarter") { amount = "1/4" }
            else if word == "a" { amount = "1" }
            else if Int(word) != nil { amount = word }
            else {
                guard let value = cardinalValue(word) else { return nil }
                amount = String(value)
            }
            let fraction = spoken[1].lowercased()
            if fraction.hasSuffix("half") { amount += " 1/2" }
            else if fraction.hasSuffix("quarter") { amount += " 1/4" }
            else { amount += fraction }
            row = amount + row.dropFirst(spoken.joined().count)
        }
        let range = row.recipeGroups(#"^([\d.,/½¼¾⅓⅔⅛⅜⅝⅞]+\s*(?:[-–—]|to|or)\s*[\d.,/½¼¾⅓⅔⅛⅜⅝⅞]+\s*"# + unit + #")\s+(?:of )?(.+)$"#)
        if range.count == 2, plausibleName(range[1]) { return RecipePortion(name: range[1], unit: range[0]) }
        // Preserve multipliers and alternative units as written. Never
        // multiply or convert a quantity inferred from a graphic.
        if row.contains("/") || row.contains("×") || row.recipeContains(#"\d\h*x\h*\d"#) {
            let pair = row.recipeGroups(#"^([\d.,½¼¾⅓⅔⅛⅜⅝⅞]+\h*(?:[×x]|"# + unit + #"\h*/)\h*[\d.,½¼¾⅓⅔⅛⅜⅝⅞]+\h*"# + unit + #")\h+(?:of )?(.+)$"#)
            if pair.count == 2, plausibleName(pair[1]) { return RecipePortion(name: pair[1], unit: pair[0]) }
        }

        row = row.replacingOccurrences(of: #"(?i)^([\p{L}][\p{L} ’'-]{1,65}?)\s+([\d,./½¼¾⅓⅔⅛]+\s*"# + unit + #")$"#,
                                       with: "$2 $1", options: .regularExpression)
            .replacingOccurrences(of: "(?i)(" + unit + #")\s+de\s+"#, with: "$1 ", options: .regularExpression)
        guard var item = listedAmount(row) else { return nil }
        if item.amount == nil { return item }
        if item.unit.isEmpty, let local = item.name.recipeGroups(#"^(tazas?|cucharadas?|cucharaditas?|ramas?|gramos?)\s+"#).first {
            item.name = String(item.name.dropFirst(local.count)).recipeTrim
            item.unit = local
        }
        if item.unit.isEmpty, item.amount != nil {
            let count = item.name.recipeGroups(#"^(.+?)\s+(leaf|leaves|pods?|cubes?|sticks?|sprigs?|slices?|(?<=tea )bags?)$"#)
            if count.count == 2 { item.name = count[0]; item.unit = count[1] }
        }
        guard !invalidQuantity(item), plausibleName(item.name),
              !item.unit.isEmpty || item.name.recipeContains(#"\b"# + counted + "$") else { return nil }
        return item
    }

    // Nutrition labels use the same units as recipe quantities. Match a
    // complete nutrient label, never an ingredient such as protein powder.
    static func isNutrient(_ item: RecipePortion) -> Bool {
        item.amount != nil && item.unit.recipeContains(#"^(?:mg|g|grams?)$"#) &&
            item.name.recipeContains(#"^(?:total\h+)?(?:protein|carbs?|carbohydrates?|(?:dietary\h+)?fib(?:er|re)|(?:saturated\h+|trans\h+)?fat|cholesterol|sodium)[.]?$"#)
    }

    private static func invalidQuantity(_ item: RecipePortion) -> Bool {
        if item.amount != nil, item.unit.isEmpty {
            // An ordinal badge and a civic number can both start a row
            // with a digit, but neither is an amount of an ingredient.
            if item.name.unicodeScalars.prefix(2).contains(where: { $0.value == 0x20E3 }) ||
                item.name.recipeContains(#"\b(?:street|avenue|road|boulevard|lane|drive|highway|parkway|square|terrace|way|court|place|st|ave|rd|blvd|ln|dr|hwy|pkwy|ct|pl)\.?(?:\h*,.*)?$"#) {
                return true
            }
        }
        return item.isMeasuredVessel || isNutrient(item) || item.name.recipeContains(audience) ||
            item.name.recipeContains(#"\b"# + tool + "$") ||
            item.name.recipeContains(#"^(?:minutes?|mins?|seconds?|hours?|days?|times|steps?|servings?|likes?|views?|followers?|sold|for the price|off|to cart)\b"#) ||
            (item.amount != nil && item.name.recipeContains(#"^(?:(?:small|medium|large|regular|hot|iced|cold)|(?:(?:sample|trial|family|value|single|retail|travel)\s+)?(?:bags?|cans?|packs?|pouch(?:es)?|packets?|boxes|box|tins?|containers?|size))[.!]?$"#))
    }

    static let preparationType = #"\b(?:syrup|cordial|sauce|foam|paste|concentrate|cream|puree|topping)\b"#

    /// A speaker may refer to a preparation with an article or
    /// possessive. Keep the literal name as a candidate and drop only
    /// that grammatical word, never any modifier of the preparation.
    private static func references(_ item: RecipePortion) -> [String] {
        guard item.amount != nil, !item.unit.isEmpty else { return [] }
        let key = item.name.placeWords
        let words = key.split(separator: " ", maxSplits: 1)
        if words.count == 2, ["the", "this", "that", "my", "our", "your"].contains(words[0]) {
            return [key, String(words[1])]
        }
        return [key]
    }

    private struct Preparation {
        let name: String
        let generic: Bool
        var lines: [String] = []

        /// A single spoken cue or text line may contain a heading plus
        /// the first measured ingredient. A trailing amount alone belongs
        /// to the label on its left and cannot start a new section.
        static func inline(_ line: String, written: Bool, references: Set<String>) -> Preparation? {
            guard line.first?.isLetter == true, !isInstruction(line),
                  let match = measureStarts?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  (2...90).contains(match.range.location), let key = Range(match.range, in: line)?.lowerBound,
                  line[line.index(before: key)].isWhitespace || line[line.index(before: key)] == ":",
                  var section = Preparation(String(line[..<key]).recipeTrim, written: written, references: references)
            else { return nil }
            section.lines.append(String(line[key...]))
            return section
        }

        init?(_ heading: String, written: Bool, references: Set<String>) {
            guard heading.count <= 88, !isInstruction(heading),
                  !heading.recipeContains(number) else { return nil }
            let label = heading.trimmingCharacters(in: CharacterSet(charactersIn: ":.! "))
                .replacingOccurrences(of: #"(?i)^(?:for (?:the |your )?)?(?:home[- ]?made )?"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)\s+(?:batch|recipe)$"#, with: "", options: .regularExpression)
            guard plausibleName(label), label.recipeContains(preparationType + "$") || references.contains(label.placeWords),
                  label.split(separator: " ").count <= 6 else { return nil }
            // A creator's own name may be a single word. Only a
            // generic category may use the weaker written suffix rule.
            generic = !label.contains(" ") && !references.contains(label.placeWords)
            guard !generic || (written && heading.recipeContains(#"^for\b"#)) else { return nil }
            name = label
        }
    }

    /// A section belongs to a single written caption, adjacent images,
    /// or a single speech track. An unfinished line cannot continue across
    /// a cut, missing slide, or different provider of the audio transcript.
    private struct RecipeStream {
        enum Kind { case caption, images, speech }

        let kind: Kind
        var lines = [String]()

        // A timed caption can omit the stop between a title and the
        // first command. Accept a split only after a complete beverage
        // name and before an independently measured instruction.
        private static let commandStart = try? NSRegularExpression(
            pattern: #"(?i)[,:]?\h+(?="# + action.dropFirst() + ")")

        private static func titledCommand(_ line: String) -> [String]? {
            guard line.first?.isLetter == true, line.count <= 512,
                  let cuts = commandStart?.matches(in: line, range: NSRange(line.startIndex..., in: line)),
                  !cuts.isEmpty, !isInstruction(line) else { return nil }
            for cut in cuts where cut.range.location < 88 {
                guard let range = Range(cut.range, in: line) else { continue }
                let name = String(line[..<range.lowerBound])
                let command = String(line[range.upperBound...])
                if Observations.isStandaloneHeading(name), headingPhrase(name) == name, command.recipeContains(number) {
                    return [name, command]
                }
            }
            return nil
        }

        mutating func append(_ text: String) {
            // Keep punctuation in each command. A period in a decimal
            // has no following whitespace and cannot end a section.
            let separated = text.replacingOccurrences(of: #"(?<=[.!?])\h+(?=[\p{L}\d])"#,
                                                       with: "\n", options: .regularExpression)
            for row in separated.split(whereSeparator: \.isNewline) {
                let line = String(row).recipeTrim
                guard !line.isEmpty else { continue }
                // The creator can put a heading and a command in one cue.
                // A comma inside a list of measured items isn't a section.
                if line.count <= 512, line.recipeContains(#"^for\b"#) {
                    let pair = line.recipeGroups(#"^(for\h+(?:1\h+)?[\p{L}][\p{L} ’'-]{1,75})[,:]\h*(.+)$"#)
                    if pair.count == 2, isInstruction(pair[1]) || pair[1].recipeContains("^" + number) {
                        lines += pair
                        continue
                    }
                }
                if let pair = Self.titledCommand(line) { lines += pair }
                else { lines.append(line) }
            }
        }

        static func tracks(_ evidence: [SocialEvidence]) -> [Self] {
            guard !evidence.isEmpty else { return [] }
            let slides = evidence.contains { $0.kind == .slide }
            if slides, !(evidence.count <= 10 && evidence.enumerated().allSatisfy({
                $0.element.kind == .slide && $0.element.position == $0.offset + 1
            })) { return [] }

            var result = [Self]()
            func collect(_ blocks: [SocialEvidence], kind: Kind) {
                var previous: SocialEvidence?
                var stream = Self(kind: kind)
                for block in ordered(blocks) {
                    let gap = previous.map { $0.position < 0 || block.position < 0 || block.position - $0.position > 10 } ?? false
                    let unusable = block.position < 0 || block.text.utf8.count > 3200 || block.text.recipeTrim.isEmpty
                    if gap || unusable {
                        if !stream.lines.isEmpty { result.append(stream) }
                        stream = Self(kind: kind)
                    }
                    if !unusable, stream.lines.isEmpty || block.text != previous?.text { stream.append(block.text) }
                    previous = block
                }
                if !stream.lines.isEmpty { result.append(stream) }
            }
            collect(evidence.filter { $0.kind != .speech }, kind: .images)
            for channel in [SocialEvidence.Channel.timed, .spoken, nil] {
                collect(evidence.filter { $0.kind == .speech && $0.channel == channel }, kind: .speech)
            }
            return result
        }

        /// Avoid parsing every word of a busy scene as a recipe. A
        /// serving needs at least one measured use. Supporting text
        /// must name a proposed ingredient or a preparation of its own.
        var hasUnit: Bool {
            lines.count <= SocialEvidence.blockLimit && lines.joined(separator: "\n").recipeContains(
                #"(?<!\p{L})(?:"# + unit + #"|c|double)\b"#)
        }

        func hasLabel(for names: Set<String>) -> Bool {
            let text = lines.joined(separator: "\n")
            if text.recipeContains(preparationType + #"|(?m)^for\b"#) { return true }
            let words = " " + text.placeWords + " "
            return names.contains { words.contains(" " + $0 + " ") }
        }

        /// A serving may refer back to a preparation by any name. A
        /// measured noun is the anchor, whether spoken inside an action,
        /// printed alone or listed with the amount after the name.
        var explicitReferences: Set<String> {
            var names = Set<String>()
            for line in lines where line.count <= 512 && line.recipeContains(number) {
                let portions = quantities(line, isAction: isInstruction(line))
                names.formUnion(portions.flatMap(references))
            }
            return names
        }
    }

    private struct RecipeSections {
        var serving = [String]()
        var batches = [Preparation]()

        /// An explicit serving can repeat the cover after introductory
        /// prose and a separate batch. Only collapse the preamble. A
        /// previous measured list or method is never a disposable title.
        private mutating func startServing(_ name: String) -> Bool {
            let generic = name.recipeContains(#"^(?:drink|serving|glass|cup)$"#)
            guard !serving.contains(where: {
                isInstruction($0) || $0.recipeContains(listHeading) ||
                    $0.recipeContains(#"(?<![\p{L}\d])"# + measurePattern)
            }) else { return generic }

            let headings = serving.compactMap { line -> String? in
                guard let heading = title(line.socialTitleText, namedServing: true),
                      heading.recognized || heading.name.recipeContains(drinkHeading) else { return nil }
                return heading.name
            }
            let labels = headings + (generic ? [] : [name])
            guard let best = labels.max(by: { $0.count < $1.count }) else { return true }
            // A short beverage type may refer back to a more specific
            // title. Two competing named drinks must remain distinct.
            guard labels.allSatisfy({ label in
                label.placeWords == best.placeWords ||
                    (label.recipeContains("^" + preparation + "$") && best.placeWords.hasSuffix(" " + label.placeWords))
            }) else { return false }
            serving = [best]
            return true
        }

        init?(_ stream: RecipeStream, references: Set<String>, cover: String? = nil, secondary: Bool = false) {
            guard stream.lines.count <= SocialEvidence.blockLimit,
                  stream.lines.allSatisfy({ $0.count <= 512 }) else { return nil }
            var inBatch = false
            let written = stream.kind == .caption
            for line in stream.lines {
                if let heading = Preparation(line, written: written, references: references) ??
                    Preparation.inline(line, written: written, references: references) {
                    // Adjacent frames often retain the same heading.
                    if inBatch, batches.last?.name.placeWords == heading.name.placeWords,
                       batches.last?.lines.contains(where: isInstruction) == false {
                        batches[batches.count - 1].lines += heading.lines
                        continue
                    }
                    guard batches.count < 8 else { return nil }
                    batches.append(heading)
                    inBatch = true
                } else if let name = line.recipeGroups(#"^for (?:the|your|each|a|one|1) ([\p{L}][\p{L}'’ -]{1,64}):?$"#).first,
                          name.recipeContains(#"^(?:drink|serving|glass|cup)$"#) || title(name, namedServing: false) != nil {
                    if !secondary && !startServing(name) { return nil }
                    inBatch = false
                } else if inBatch, Observations.isStandaloneHeading(line) {
                    // A heading after a method can repeat the cover.
                    // It cannot silently replace a measured serving.
                    if !secondary {
                        guard batches.last?.lines.contains(where: isInstruction) == true,
                              !serving.contains(where: { $0.recipeContains(number) && $0.recipeContains(#"\b"# + unit + #"\b"#) })
                        else { return nil }
                        serving = [line]
                    }
                    inBatch = false
                } else if inBatch {
                    // The first measured use of a finished preparation
                    // starts the serving, even if the creator only named
                    // the drink on the cover. Move adjacent list rows
                    // after the last command, never the command itself.
                    if !secondary, cover != nil || serving.contains(where: Observations.isStandaloneHeading),
                       let batch = batches.last, let stop = batch.lines.lastIndex(where: isInstruction),
                       line.recipeContains(number), line.placeWords.contains(batch.name.placeWords),
                       quantities(line, isAction: isInstruction(line)).contains(where: {
                           SocialRecipeDrafts.references($0).contains(batch.name.placeWords)
                       }) {
                        let rest = batch.lines.dropFirst(stop + 1)
                        guard rest.allSatisfy({ $0.recipeContains(number) || $0.recipeContains(listHeading) }) else { return nil }
                        batches[batches.count - 1].lines.removeLast(rest.count)
                        serving += rest
                        serving.append(line)
                        inBatch = false
                        continue
                    }
                    if !written, !isInstruction(line), !line.recipeContains(number), !line.recipeContains(listHeading),
                       !line.recipeContains(#"^(?:method|steps|directions|instructions)\h*:?$"#) {
                        // A new scene is not a continuation just because
                        // the creator starts preparing something again.
                        break
                    } else {
                        batches[batches.count - 1].lines.append(line)
                    }
                } else if !secondary { serving.append(line) }
            }
            if let cover, !batches.isEmpty, let first = serving.first,
               first.recipeContains(number) || isInstruction(first) {
                serving.insert(cover, at: 0)
            }
        }
    }

    /// A second serving needs its own measured list and its own
    /// directions. Never treat a second drink's use of a shared ingredient
    /// as a correction to the first drink's dose.
    private static func servings(_ lines: [String], source: String) -> [RecipeImport] {
        var groups = [[String]]()
        var current = [String]()
        var hasMethod = false
        for line in lines {
            if hasMethod, headingPhrase(line) == line, Observations.isStandaloneHeading(line) {
                guard groups.count < 7 else { return [] }
                groups.append(current)
                current.removeAll(keepingCapacity: true)
                hasMethod = false
            }
            current.append(line)
            hasMethod = hasMethod || isInstruction(line)
        }
        groups.append(current)
        var drafts = [RecipeImport]()
        for group in groups {
            var main = Observations()
            main.read(group.joined(separator: "\n"))
            main.resolveHeading()
            guard main.usable, main.part.hasMethod else { return [] }
            main.includeNamedIngredients()
            let draft = main.draft(source: source)
            guard !draft.asComponent, !drafts.contains(where: {
                $0.drink.name.ingredientKey == draft.drink.name.ingredientKey
            }) else { return [] }
            drafts.append(draft)
        }
        return drafts
    }

    /// Compare independent sections by an explicitly measured name.
    /// Other sources can show a batch but cannot extend the method of
    /// a complete serving or continue across a gap in the same source.
    private static func assemble(source: String, caption: String, evidence: [SocialEvidence]) -> [RecipeImport] {
        guard !caption.recipeContains(#"\b(?:yield|equipment|tools|variations?|alternatives?|substitutions?)\b|\bmakes\h+\d"#)
        else { return [] }
        var written = RecipeStream(kind: .caption)
        written.append(caption)
        // Multiple explicitly labeled written servings belong to the
        // structured caption reader, including its verification rules.
        if written.lines.lazy.filter({ $0.recipeContains(#"^(?:drink|recipe)\h*:\h*\S"#) }).prefix(2).count == 2 {
            return []
        }
        let cover = written.lines.count == 1 ? written.lines.first(where: Observations.isStandaloneHeading) : nil
        let streams = ([written] + RecipeStream.tracks(evidence)).filter { !$0.lines.isEmpty }
        for stream in streams {
            let writtenServing = stream.kind == .caption
            let others = streams.filter { $0.kind != stream.kind }
            guard !others.isEmpty || stream.lines.count >= 4,
                  stream.hasUnit, stream.lines.contains(where: { $0.recipeContains(number) }),
                  let sections = RecipeSections(stream, references: stream.explicitReferences, cover: writtenServing ? nil : cover),
                  !sections.serving.isEmpty else { continue }
            if sections.batches.isEmpty && others.isEmpty { continue }
            var drafts = servings(sections.serving, source: source)
            guard !drafts.isEmpty else { continue }
            var batches = sections.batches
            let names = Set(drafts.flatMap(\.drink.items).flatMap(references))
            for other in others where other.hasLabel(for: names) {
                guard let additional = RecipeSections(other, references: names, secondary: true) else { continue }
                batches += additional.batches
            }
            guard !batches.isEmpty, batches.count <= 16, context(caption, evidence) != .listing else { continue }
            var used = Set<String>()
            var matched = false
            for index in drafts.indices {
                // SocialReader shares this same component identity with
                // every other explicitly measured use in the collection.
                let candidates = batches.filter { !used.contains($0.name.placeWords) }
                if attach(candidates, to: &drafts[index]) { matched = true }
                used.formUnion(drafts[index].selected.map { $0.name.placeWords })
            }
            if !matched {
                // Unrelated later scenes cannot replace a complete caption.
                guard writtenServing, sections.batches.isEmpty, drafts.count == 1 else { continue }
                drafts[0].warn("Check the drink against the other preparations in the post.")
            }
            return drafts
        }
        return []
    }

    private static func attach(_ batches: [Preparation], to draft: inout RecipeImport) -> Bool {
        var candidates = [Int: [Observations]]()
        var uncertain = Set<Int>()
        for section in batches {
            let matches = draft.drink.items.indices.filter { index in
                let item = draft.drink.items[index]
                return references(item).contains { key in
                    key == section.name.placeWords || (section.generic && key.hasSuffix(" " + section.name.placeWords))
                }
            }
            guard matches.count == 1, let index = matches.first else {
                uncertain.formUnion(matches)
                continue
            }
            var batch = Observations()
            let item = draft.drink.items[index]
            batch.part.name = references(item).dropFirst().contains(section.name.placeWords) ? section.name : item.name
            batch.read(section.lines.joined(separator: "\n"))
            candidates[index, default: []].append(batch)
        }
        for index in candidates.keys.sorted() where !uncertain.contains(index) {
            guard let sections = candidates[index], let component = joinedBatch(sections, warnings: &draft) else {
                uncertain.insert(index)
                continue
            }
            draft.drink.items[index].name = component.name
            draft.drink.items[index].componentID = component.id
            draft.components.append(component)
        }
        if !uncertain.isEmpty { draft.warn("Check the separate preparation and its serving before saving.") }
        return !draft.components.isEmpty || !uncertain.isEmpty
    }

    /// Compare all declared quantities within the named preparation before
    /// linking it. A second account can confirm a list or add the missing
    /// method. Never concatenate two different methods or recipes.
    private static func joinedBatch(_ sections: [Observations], warnings draft: inout RecipeImport) -> RecipePart? {
        var doses = [String: RecipePortion]()
        var disputed = false
        for section in sections {
            if section.ambiguous || !section.conflicts.isEmpty { disputed = true }
            for warning in section.conflicts { draft.warn(warning) }
            for item in section.part.items where item.amount != nil || beginsMeasurement(item.unit) {
                let key = ingredientIdentity(item.name)
                if let other = doses[key], doseKey(item) != doseKey(other) {
                    draft.warn("Check \(item.name). The post mentions \(other.quantity) and \(item.quantity).")
                    disputed = true
                } else { doses[key] = item }
            }
        }
        guard !disputed else { return nil }
        let complete = sections.filter { $0.usable && $0.part.hasMethod }
        if let main = complete.first {
            let names = Set(main.part.items.map { ingredientIdentity($0.name) })
            guard Set(doses.keys).isSubset(of: names), complete.dropFirst().allSatisfy({ candidate in
                Set(candidate.part.items.map { ingredientIdentity($0.name) }) == names &&
                    candidate.part.steps.map(\.placeWords) == main.part.steps.map(\.placeWords)
            }) else { return nil }
            return main.part
        }

        let lists = sections.filter { $0.usable }
        let methods = sections.filter { $0.part.hasMethod }
        guard lists.count == 1, methods.count == 1, var part = lists.first?.part, let method = methods.first?.part,
              Set(doses.keys).isSubset(of: Set(part.items.map { ingredientIdentity($0.name) })) else { return nil }
        let steps = " " + method.steps.joined(separator: " ").placeWords + " "
        guard part.items.contains(where: { steps.contains(" " + $0.name.placeWords + " ") }) else { return nil }
        part.steps = method.steps
        return part
    }

    /// A descriptive heading alone could label anything. Apply the same
    /// measured beverage and method checks used for a provisional title
    /// in the caption before accepting a new name on a card.
    static func supportsCardName(_ part: RecipePart) -> Bool {
        if part.name.recipeContains(#"\b"# + preparation + "$") { return true }
        guard part.hasMethod else { return false }
        var reading = Observations()
        reading.read(part.name)
        reading.part.items = part.items
        reading.part.steps = part.steps
        reading.resolveHeading()
        return reading.usable && reading.part.name.ingredientKey == part.name.ingredientKey
    }

    static func read(source: String, caption: String, evidence: [SocialEvidence]) -> [RecipeImport]? {
        guard caption.utf8.count <= 8192, evidence.count <= SocialEvidence.blockLimit,
              caption.utf8.count + evidence.reduce(0, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return nil }
        var drafts = [RecipeImport]()
        if evidence.first?.kind == .slide, evidence.count <= 10,
           evidence.allSatisfy({ $0.kind == .slide && $0.text.utf8.count <= 3200 }),
           context(caption, evidence) != .listing {
            drafts = SocialPhotoRecipes.read(caption, slides: evidence)
        }
        if drafts.isEmpty, caption.recipeContains(#"\brecipe\b"#), caption.contains("-") {
            drafts = collection(caption)
        }
        if drafts.isEmpty || evidence.first?.kind == .slide {
            let linked = assemble(source: source, caption: caption, evidence: evidence)
            if drafts.isEmpty {
                drafts = linked
            } else if linked.contains(where: { !$0.selected.isEmpty }) {
                // A complete card can be either a serving or its homemade
                // preparation. Preserve every independently detected title.
                let titles = Set(linked.flatMap { [$0.drink] + $0.selected }.map { $0.name.placeWords })
                if drafts.allSatisfy({ titles.contains($0.drink.name.placeWords) }) { drafts = linked }
            }
        }
        // A movie can show several complete written recipe cards. Do not
        // flatten those into a single story or assume consecutive frames
        // are consecutive pages. A batch association takes priority.
        if drafts.isEmpty {
            let cards = evidence.filter { $0.kind == .frame && $0.text.split(maxSplits: 3, whereSeparator: \.isNewline).count >= 4 }
            if !cards.isEmpty, context(caption, evidence) == .ordinary,
               measureStarts?.firstMatch(in: caption, range: NSRange(caption.startIndex..., in: caption)) == nil {
                let parts = SocialPhotoRecipes.read(caption, slides: cards)
                if parts.count > 1 && parts.allSatisfy(\.hasMeasuredParts) { drafts = parts }
            }
        }
        if drafts.isEmpty, caption.count <= 240 {
            // The publisher track and the speech recognizer can disagree.
            // Each must establish a whole batch by itself.
            let channels: [SocialEvidence.Channel?] = [.timed, .spoken, nil]
            let speech = channels.compactMap { channel -> String? in
                let blocks = ordered(evidence.filter { $0.kind == .speech && $0.channel == channel })
                guard !blocks.isEmpty, blocks.reduce(0, { $0 + $1.text.utf8.count + 1 }) <= 8193 else { return nil }
                return blocks.map(\.text).joined(separator: "\n")
            }
            for words in speech {
                guard var syrup = spokenBatch(evidence, words: words, tracks: speech), let original = sugarDose(words) else { continue }
                // A second channel can disagree on a dose even if it missed
                // the title or cooking time and can't establish a full batch.
                for other in speech.compactMap(sugarDose) where doseKey(other) != doseKey(original) {
                    syrup.warn("Check the sugar. The post mentions \(original.quantity) and \(other.quantity).")
                }
                drafts = [syrup]
                break
            }
        }
        guard !drafts.isEmpty else { return nil }
        let handle = URL(string: source)?.pathComponents.first { $0.hasPrefix("@") } ?? ""
        let correction = retractsMeasurement(caption, evidence)
        for i in drafts.indices {
            if ([drafts[i].drink] + drafts[i].selected).contains(where: { part in
                part.items.contains { $0.amount == nil && hasAmbiguousDose($0.unit) }
            }) { drafts[i].warn(separatorWarning) }
            if correction { drafts[i].warn(correctionWarning) }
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
                .replacingOccurrences(of: #"(?i)\bhalf\h*[-–]\h*(?=\d+(?:[.,]\d+)?\h*"# + unit + #"\b)"#, with: "½–", options: .regularExpression)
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

    static func sentence(_ phrase: String) -> String {
        let cleaned = phrase.recipeTrim.trimmingCharacters(in: CharacterSet(charactersIn: ",;:"))
        guard !cleaned.isEmpty else { return "" }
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
        guard let item = listedAmount(line), !invalidQuantity(item), item.name.recipeContains(#"^[\p{L}][\p{L} '’-]{1,48}$"#),
              !item.name.recipeContains(#"^(?:minutes?|hours?|seconds?|min|cycles|times|steps?|days?)\b"#) else { return nil }
        return item
    }

    private static func serving(_ title: String, rows: [String]) -> RecipeImport? {
        var part = RecipePart(name: title)
        var batch: RecipePart?
        func include(_ item: RecipePortion) {
            guard !part.items.contains(where: { $0.name.ingredientKey == item.name.ingredientKey }) else { return }
            part.items.append(item)
        }

        // Only an explicit equal-parts recipe justifies assigning the
        // same ratio to both ingredients without guessing their order.
        // Use the actual preparation name and dose supplied at assembly.
        var first = 0
        if let fruit = rows.first?.recipeGroups(#"^peel (?:an?|one) ([\p{L}’-]+) and cover the peels\b[^.!?]{0,64}\b1\h*:\h*1\b[^.!?]{0,32}\bsugar\b"#).first,
           let index = rows.indices.dropFirst().first(where: { rows[$0].recipeContains(#"^(?:brew|pour|add|stir|mix)\b"#) }),
           let dose = rows[index].recipeGroups(#"\b(?:over|with|into)\h+([\d½¼¾⅓⅔.,/–-]+\h*(?:oz|ml|tbsp|tsp|cups?)\h+(?:of )?[\p{L} ’'-]{2,45})(?:\h*\([^()\d]{1,100}\))?[.!]?$"#).first,
           var serving = portion(dose.recipeTrim, standalone: false),
           serving.name.recipeContains(#"\b(?:syrup|cordial|concentrate|sauce|saccharum)$"#),
           // A later flavored syrup could be a separate ingredient. Require
           // the named fruit in the serving, or the unflavored technique
           // for sugared peels in a drink that explicitly names that fruit.
           serving.name.placeWords.split(separator: " ").contains(Substring(fruit.placeWords)) ||
            (serving.name.placeWords == "oleo saccharum" &&
             title.placeWords.split(separator: " ").contains(Substring(fruit.placeWords))) {
            let item = RecipePart(name: serving.name.capitalized,
                                  items: [.init(name: fruit + " peels", amount: 1, unit: "part"),
                                          .init(name: "sugar", amount: 1, unit: "part")],
                                  steps: rows.prefix(index).map(sentence))
            serving.name = item.name
            serving.componentID = item.id
            include(serving)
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
                continue
            }
            let double = plain.recipeContains(#"\bdouble (?:shot of )?espresso\b"#)
            if double { include(.init(name: "espresso", amount: 2, unit: "shots")) }
            if plain.recipeContains(#"\bice\b(?! cream)"#), !plain.recipeContains(#"\b(?:no|without|skip)\s+(?:the )?ice\b"#) { include(.init(name: "ice")) }
            if let fruit = plain.recipeGroups(#"^cover ([\p{L} ]{2,30} peels) with sugar"#).first {
                include(.init(name: fruit))
                include(.init(name: "sugar"))
            }
            let action = plain.recipeContains(#"^(?:peel|cover|let|brew|pour|add|blend|mix|torch|blow torch|stir|shake|garnish|serve|top|whisk|steam|froth)\b"#)
            guard action || isInstruction(plain) else { continue }
            let fields = plain.replacingOccurrences(of: #"(?i)^(?:add to (?:a |the )?blender:\s*|add |pour in |garnish with )"#,
                                                    with: "", options: .regularExpression)
                .components(separatedBy: CharacterSet(charactersIn: ",&"))
            for field in fields {
                let value = field.components(separatedBy: "pour in ").last?.recipeTrim ?? ""
                if let item = measured(value) { include(item) }
                else if value.recipeContains(#"^(?:flaky |sea )?salt$|^(?:ground )?cinnamon(?: powder)?$"#) { include(.init(name: value)) }
            }
            part.steps.append(sentence(row))
        }
        guard part.items.count >= 2, part.items.contains(where: { $0.amount != nil }),
              part.hasMethod else { return nil }
        var result = RecipeImport(drink: part, components: batch.map { [$0] } ?? [])
        result.warn("Check this recipe’s amounts and steps from the caption.")
        return result
    }

    private static func sugarDose(_ words: String) -> RecipePortion? {
        let phrase = words.recipeGroups(#"\badd\h+([\p{L}\d½¼¾⅓⅔⅛⅜⅝⅞,./ -]{1,60}?\h+sugar)(?=$|[.!?,\n]|\h+(?:and|then|to|into)\b)"#).first
        guard let phrase, let item = portion(phrase.lowercased(), standalone: false),
              item.amount != nil, !item.unit.isEmpty, item.name.recipeContains(#"^(?:[\p{L}’-]+ ){0,2}sugar$"#)
        else { return nil }
        return item
    }

    /// Remove speech fillers only at a grammatical boundary. Retain
    /// actual commands, quantities and durations in their original order.
    private static func command(_ line: String) -> String {
        line.replacingOccurrences(
            of: #"(?i)^(?:(?:okay|ok|so|and|now|then|finally)[,\h]+){0,3}(?:(?:i|we|you)(?:['’](?:m|re|ll)|\h+(?:am|are|will))?\h+(?:(?:just|really)\h+){0,2}(?:(?:gonna|(?:going|have|need) to)\h+)?)?"#,
            with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i),\h*(?:like|um|uh),\h*"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?i),\h*(?:and\h+)?meanwhile\b.*$"#, with: "", options: .regularExpression)
    }

    private static func softMeasure(_ line: String) -> RecipePortion? {
        let values = command(line).recipeGroups(#"^(?:add )?(?:a |one )(?:little )?(pinch|dash|splash|squeeze) of ([\p{L} ’'-]{2,42})[,!.?]?$"#)
        guard values.count == 2, plausibleName(values[1]) else { return nil }
        return RecipePortion(name: values[1].recipeTrim, unit: "a " + values[0].lowercased())
    }

    /// A frame title alone is not evidence of a recipe. Require the narrator
    /// to name that same batch, report a time and say the sugar measure.
    private static func spokenBatch(_ evidence: [SocialEvidence], words: String, tracks: [String]) -> RecipeImport? {
        let frames = evidence.filter { $0.kind == .frame && (0...10).contains($0.position) && $0.text.utf8.count <= 160 }
        guard !frames.isEmpty else { return nil }
        let normalized = words.ingredientKey.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " coffee syrup", with: " syrup")
        guard words.utf8.count <= 8192,
              let title = frames.map({ $0.text.ingredientKey }).first(where: {
                  $0.recipeContains(#"^[\p{L} '’-]{2,58} syrup$"#) && normalized.contains($0)
              }),
              words.recipeContains(#"\bsimmer\b[^.!?\d]{0,56}\b[1-9]\d? minutes?\b"#),
              var sweetener = sugarDose(words),
              words.recipeContains(#"\bdissolve\b"#)
        else { return nil }
        if sweetener.name == "sugar",
           let specific = ["brown sugar", "cane sugar", "white sugar"].first(where: { title.contains($0) && words.recipeContains($0) }) {
            sweetener.name = specific
        }
        let variants = tracks.map { track in
            Dictionary(grouping: rows(track).compactMap(softMeasure), by: \.unit)
        }
        var part = RecipePart(name: title.capitalized)
        var disputed = [String]()
        let escaped = NSRegularExpression.escapedPattern(for: title)
        var continuing = false
        let transcript = words
            .replacingOccurrences(of: #"(?i),\h*(?:like|uh|um),\h*"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?i),\h+(?=(?:and\h+)?(?:(?:finally|then|now)\h+)?(?:i|we|you)\b)"#,
                                  with: "\n", options: .regularExpression)
        for line in rows(transcript) where part.steps.count < 32 {
            let text = line.replacingOccurrences(of: "(?i)^for " + escaped + #",?\h+"#, with: "", options: .regularExpression)
            let phrase = command(text)
            let soft = softMeasure(phrase)
            let isCommand = isInstruction(phrase) || phrase.recipeContains(#"^(?:let|leave|mash|remove|transfer)\b"#)
            let follows = continuing && soft != nil
            continuing = isCommand && phrase.hasSuffix(",")
            guard isCommand || follows else { continue }
            if let soft {
                // Two tracks disagreeing on the same kind of addition do
                // not justify choosing a name from either one.
                let names = variants.compactMap { $0[soft.unit] }.filter { $0.count == 1 }.compactMap { $0.first?.name.ingredientKey }
                if Set(names).count > 1 {
                    let measure = String(soft.unit.dropFirst(2))
                    if !disputed.contains(measure) { disputed.append(measure) }
                    continue
                }
                if !part.items.contains(where: { $0.name.ingredientKey == soft.name.ingredientKey }) {
                    part.items.append(soft)
                }
            }
            if isCommand { part.steps.append(sentence(phrase)) }
        }
        guard part.hasMethod else { return nil }
        // Keep only the residual flavor from the mutually corroborated
        // title. Separately listed additions must not appear twice.
        let extras = part.items
        part.items = []
        var flavor = String(title.dropLast(" syrup".count))
        for item in extras + [sweetener] {
            let key = NSRegularExpression.escapedPattern(for: item.name.ingredientKey)
            flavor = flavor.replacingOccurrences(of: #"\b"# + key + #"\b"#, with: "", options: .regularExpression).recipeTrim
        }
        guard flavor.split(separator: " ").count <= 3 else { return nil }
        if !flavor.isEmpty { part.items.append(.init(name: flavor)) }
        if words.recipeContains(#"(?:^|[.!?]\s+|add |with )water[.!?,]"#) { part.items.append(.init(name: "water")) }
        part.items.append(sweetener)
        part.items += extras
        var draft = RecipeImport(drink: part, asComponent: true)
        draft.warn("Check the ingredients and missing amounts against the video.")
        for measure in disputed {
            draft.warn("Check the \(measure) in the original post. The recordings name different ingredients.")
        }
        return draft
    }
}

extension SocialRecipeDrafts {
    static func listsEquipmentOnly(_ items: [RecipePortion]) -> Bool {
        let counted = items.filter { $0.amount != nil }
        func equipment(_ item: RecipePortion) -> Bool {
            item.name.recipeContains(#"\b(?:"# + tool + "|" + vessel + #"|machines?|makers?|presses?)$"#)
        }
        return counted.filter(equipment).count >= 2 && counted.allSatisfy { item in
            equipment(item) || !item.name.recipeContains(#"\p{L}{3}"#)
        }
    }

    /// Every parser can return a different representation of the same
    /// serving. A repeated heading followed by one changed measurement
    /// must not start a second recipe and clear the first for unattended
    /// filing. Only absorb a fragment wholly accounted for in the main
    /// recipe. Independent preparations and variations keep their cards.
    static func checkReadings(in result: inout SocialFindings, evidence: [SocialEvidence]) {
        guard !result.recipes.isEmpty else { return }
        let before = result.recipes.map(\.warnings)
        defer {
            if result.recipes.map(\.warnings) != before {
                result.captionRecipe = nil
                result.draftSource = nil
            }
        }
        // The list and the method are independent readings even when
        // they arrived in the same caption. Keep batch and serving apart.
        for index in result.recipes.indices {
            let draft = result.recipes[index]
            for part in [draft.drink] + draft.selected {
                for step in part.steps where step.recipeContains(number) {
                    let field = measurement(step, for: [part.name.ingredientKey]).text
                    for item in quantities(field, isAction: isInstruction(field)) {
                        check(item, against: part.items, in: &result.recipes[index])
                    }
                }
            }
        }
        guard !evidence.isEmpty, evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(0, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return }
        func heading(_ draft: RecipeImport) -> String {
            let raw = draft.drink.name.socialTitleText
            return (title(raw, namedServing: false)?.name ?? raw).ingredientKey
                .replacingOccurrences(of: #"^(?:our|my|the) "#, with: "", options: .regularExpression)
        }
        var fragments = Set<UUID>()
        if result.recipes.count > 1 {
            let complete = result.recipes.indices.filter {
                let part = result.recipes[$0].drink
                return part.hasMethod && part.items.filter({ $0.amount != nil }).count >= 2
            }
            for fragment in result.recipes where fragment.components.isEmpty {
                let measured = fragment.drink.items.filter { $0.amount != nil }
                guard !measured.isEmpty, measured.count == fragment.drink.items.count,
                      !fragment.drink.hasMethod || measured.count == 1 else { continue }
                let targets = complete.filter { heading(result.recipes[$0]) == heading(fragment) }
                guard targets.count == 1, let index = targets.first else { continue }
                let items = result.recipes[index].drink.items
                let portions = Dictionary(grouping: items, by: { ingredientIdentity($0.name) })
                guard measured.allSatisfy({ portions[ingredientIdentity($0.name)] != nil }) else { continue }
                for alternate in measured {
                    guard let listed = portions[ingredientIdentity(alternate.name)],
                          let prior = listed.first, !listed.contains(where: { doseKey($0) == doseKey(alternate) })
                    else { continue }
                    result.recipes[index].warn("Check \(prior.name). The post mentions \(prior.quantity) and \(alternate.quantity).")
                }
                fragments.insert(fragment.id)
            }
            result.recipes.removeAll { fragments.contains($0.id) }
        }
        if result.recipes.count == 1 {
            if result.recipes[0].drink.hasMethod {
                flagConflicts(in: &result.recipes[0], evidence: evidence)
            }
            return
        }

        // Keep the heading local to its card or utterance. A dose without
        // a title can challenge every matching list but cannot insert,
        // remove or move an ingredient or step in any of them.
        let titles = result.recipes.map(heading)
        let lists = result.recipes.map { $0.drink.items + $0.selected.flatMap(\.items) }
        var seen = Set<String>()
        for block in ordered(evidence) where seen.insert(block.text).inserted && block.text.recipeContains(number) {
            var scope: [Int] = []
            for line in rows(block.text) {
                if line.recipeContains(listHeading) || line.recipeContains(methodHeading) { continue }
                if !line.recipeContains(number), !isInstruction(line) {
                    let name = title(line, namedServing: false)?.name ?? line
                    scope = targets(name, in: titles)
                    continue
                }
                let field = measurement(line, for: titles)
                let indices = field.targets.isEmpty ? scope : field.targets
                for item in quantities(field.text, isAction: isInstruction(field.text)) {
                    for index in indices.isEmpty ? Array(titles.indices) : indices {
                        check(item, against: lists[index], in: &result.recipes[index])
                    }
                }
            }
        }
    }
}
#endif
