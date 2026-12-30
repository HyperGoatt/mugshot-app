#if DEBUG
import Foundation

/// Explicit recipe structures that can be recovered without guessing missing
/// values. These are review drafts even when some measurements are clear.
enum SocialRecipeDrafts {
    /// The general reader may have mistaken a view count, price or promotion
    /// for a measured ingredient. Keep independent cafe findings intact.
    static func reconcile(_ findings: inout SocialFindings, source: String, caption: String, evidence: [SocialEvidence],
                          preserveList: Bool = false) {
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
        guard !preserveList, findings.recipes.count <= 1, existing?.components.isEmpty != false,
              existing?.drink.alternatives == nil, existing?.drink.tools == nil
        else { return }
        if usesPhotos {
            guard evidence.count <= 10, evidence.allSatisfy({ $0.kind == .slide && $0.text.utf8.count <= 3200 })
            else { return }
            if evidence.enumerated().contains(where: { $0.element.position != $0.offset + 1 }) {
                // A gap blocks joining photo fragments. An independent
                // measured method in the caption still belongs to the post.
                findings.incomplete = true
                if existing == nil, !caption.isEmpty {
                    let written = SocialReader.read(source: source, caption: caption)
                    if !written.recipes.isEmpty, written.recipes.allSatisfy({ $0.hasMeasuredParts }) {
                        findings.recipes = written.recipes
                        for index in findings.recipes.indices {
                            findings.recipes[index].warn("Check the amounts and steps from the post.")
                        }
                    }
                }
                return
            }
        }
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
        // Keep a placeholder attached to its unit. Treating the question
        // mark as a sentence ending could make the noun a second title.
        let written = caption.contains("?") ? caption.replacingOccurrences(
            of: #"(?i)(?<![\p{L}\d])\?+\h+(?="# + unit + #"\b)"#, with: "?", options: .regularExpression) : caption
        observations.read(written, attachedRecipe: !evidence.isEmpty, writtenList: purpose == .ordinary)
        observations.resolveHeading()
        observations.checkWrittenList(caption)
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
        if purpose == .ordinary, observations.part.name.isEmpty, let existing,
           let items = spokenRows(existing, observations, caption: caption, evidence: evidence) {
            findings.recipes[0].drink.items = items
            return
        }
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
        if completeCaption, !observations.recoveredCommand, observations.conflicts.isEmpty,
           let existing, existing.isCompleteForSocialSave,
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
                    keys.contains(item.name.ingredientKey) || !plausibleName(item.name) ||
                    (purpose == .ordinary && !existing.isCompleteForSocialSave &&
                     recoveredPair(item, in: observations.part.items, evidence: evidence))
            }) else { return }
        }
        findings.recipes = [observations.draft(source: source)]
        findings.draftSource = usesPhotos ? .photos : .narration
    }

    // A name formed from ingredients may not be a standalone heading.
    // The generic reader can still have the right recipe but leave a
    // spoken measure in the noun. Require agreement with every prior row.
    private static func spokenRows(_ prior: RecipeImport, _ reading: Observations, caption: String,
                                   evidence: [SocialEvidence]) -> [RecipePortion]? {
        let original = prior.drink, doses = reading.part.items
        guard prior.warnings.contains(mediaWarning), !reading.ambiguous, reading.conflicts.isEmpty,
              !retractsMeasurement(caption, evidence),
              !reading.unlistedMeasure, original.hasMethod, original.steps == reading.part.steps,
              (2...12).contains(doses.count), doses.count == original.items.count,
              Set(doses.map { ingredientIdentity($0.name) }).count == doses.count,
              original.items.contains(where: { $0.amount != nil && !$0.unit.isEmpty }),
              original.items.contains(where: { $0.amount == nil && $0.unit.isEmpty }),
              caption.isEmpty || caption.placeWords == original.name.placeWords,
              evidence.allSatisfy({
                  $0.text.placeWords == original.name.placeWords ||
                      ($0.kind == .speech && !$0.text.recipeContains(disallowedContinuation))
              })
        else { return nil }
        var items = original.items
        for (index, pair) in zip(original.items, doses).enumerated() {
            let (row, dose) = pair
            guard dose.amount != nil, statedMeasure(dose), !invalidQuantity(dose), kitchenIngredient(dose.name),
                  row.componentID == nil, row.savedVersionID == nil else { return nil }
            if row.amount != nil {
                guard row.name.ingredientKey == dose.name.ingredientKey, doseKey(row) == doseKey(dose) else { return nil }
                continue
            }
            guard row.unit.isEmpty, beginsMeasurement(row.name),
                  evidence.contains(where: {
                      $0.kind == .speech && (" " + $0.text.placeWords + " ").contains(" " + row.name.placeWords + " ")
                  }),
                  let parsed = portion(row.name, standalone: false), parsed.name.ingredientKey == dose.name.ingredientKey,
                  doseKey(parsed) == doseKey(dose) else { return nil }
            items[index].name = parsed.name
            items[index].amount = parsed.amount
            items[index].unit = parsed.unit
        }
        return items
    }

    // The generic list can fold the second dose into the first noun.
    // Require the two exact readings, including the original amount.
    private static func recoveredPair(_ item: RecipePortion, in items: [RecipePortion], evidence: [SocialEvidence]) -> Bool {
        guard item.amount != nil, !item.unit.isEmpty, item.name.recipeContains(measurePattern),
              !differentServing(item.name, []), !item.name.recipeContains(disallowedContinuation),
              evidence.contains(where: { $0.kind == .speech && $0.text.placeWords.contains(item.name.placeWords) })
        else { return false }
        let pair = quantities(item.quantity + " " + item.name, isAction: false)
        guard pair.count == 2, doseKey(pair[0]) == doseKey(item),
              Set(pair.map { ingredientIdentity($0.name) }).count == 2 else { return false }
        return pair.allSatisfy { dose in
            dose.amount != nil && kitchenIngredient(dose.name) &&
                !dose.name.recipeContains(#"\h+"# + action.dropFirst() + #"\h+"#) &&
                items.contains { $0.name.ingredientKey == dose.name.ingredientKey && doseKey($0) == doseKey(dose) }
        }
    }

    /// Require a title label and a plausible preparation. A casual
    /// mention of a drink is insufficient to dispute an existing card.
    static func explicitTitle(_ raw: String) -> String? {
        guard raw.count <= 88, !raw.contains(where: \.isNewline) else { return nil }
        let pattern = #"^(?:recipe\h+for\h+|(?:recipe|drink)\h*:\h*|"# +
            #"(?:(?:handwritten|printed|photo|cover|recipe)\h+){0,2}title\h*[:,–—-]\h*)"# +
            #"([\p{L}][\p{L} ’'&-]{1,70})[.!]?$"#
        guard let name = raw.recipeTrim.recipeGroups(pattern).first,
              supportsCardName(RecipePart(name: name)) || name.recipeContains(drinkHeading) else { return nil }
        return name
    }

    /// The numbered and explicitly formatted caption readers own their
    /// ingredient lists. Check supplemental doses against those exact lists
    /// without letting later scenes add, rename or replace a portion.
    static func flagConflicts(in draft: inout RecipeImport, evidence: [SocialEvidence], checkingCaption: String? = nil) {
        guard !evidence.isEmpty || checkingCaption?.isEmpty == false, evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(0, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return }
        let readings = ordered(evidence)
        if retractsMeasurement("", evidence) { draft.warn(correctionWarning) }
        var comparison = Observations()
        comparison.part.name = draft.drink.name
        comparison.part.items = draft.drink.items + draft.selected.flatMap(\.items)
        if let caption = checkingCaption, caption.utf8.count <= 8192 {
            let blocks = [caption] + evidence.map(\.text)
            if blocks.contains(where: { changesIngredient($0, in: comparison.part.items) }) {
                draft.warn("Check the ingredients against the later directions.")
            }
            let unsafe = blocks.contains {
                uncertainAmount?.firstMatch(in: $0, range: NSRange($0.startIndex..., in: $0)) != nil
            }
            if unsafe || comparison.part.items.contains(where: {
                $0.amount != nil && $0.name.recipeContains(#"^\?|\h+(?:step\h+)?\d{1,2}[.)]\h+\p{L}"#)
            }) { draft.warn("Check the measurements against the original post.") }
            let methods = ([draft.drink] + draft.selected).flatMap(\.steps)
            if (blocks + methods).contains(where: { missingAddition($0, in: comparison.part.items) }) ||
                (!evidence.isEmpty && unlistedPreparation(caption, draft: draft)) {
                draft.warn("Check the ingredients used in the directions.")
            }
            let spoken = methods + [caption] + readings.map(\.text)
            if spoken.contains(where: { uncheckedShot($0, in: comparison.part.items) }) {
                draft.warn(shotWarning)
            }
        }
        let modifier = #"(?i)\b((?:i|we|you)\h+)(?:(?:[a-z]{2,20}ly|always|often|also|sometimes|just)\h+){1,2}"#
        // A complete-looking caption can lose an entire line before
        // the last pass. Compare only the modified or nested measures,
        // leaving written alternatives and the serving's method intact.
        if let caption = checkingCaption, !caption.isEmpty, caption.utf8.count <= 8192,
           caption.recipeContains(modifier) || caption.recipeContains(#"\b(?:from|of)\b"#) {
            for line in rows(caption) where line.recipeContains(number) {
                // Alignment can place a trailing equivalent from one
                // bullet beside the next bullet's kitchen measure.
                guard caption.contains(line) else { continue }
                let plain = line.replacingOccurrences(of: modifier, with: "$1", options: .regularExpression)
                if plain != line { comparison.read(plain, comparingOnly: true) }
                if missingNestedDose(plain, in: comparison.part.items) { comparison.unlistedMeasure = true }
            }
        }
        func labelKey(_ text: String) -> String {
            text.placeWords.replacingOccurrences(of: #"^(?:our|my|the) "#, with: "", options: .regularExpression)
        }
        let known = Set(([draft.drink] + draft.selected).map { labelKey($0.name) })
        var seen = Set<String>()
        for block in readings where seen.insert(block.text).inserted {
            // A later correction can change the recipe without giving
            // another number. Keep the original and ask for review.
            if draft.warnings.isEmpty, let name = explicitTitle(block.text), !known.contains(labelKey(name)) {
                draft.warn("Check the recipe name against the post.")
            }
            if draft.warnings.isEmpty,
               block.text.recipeContains(#"\b(?:omit|skip|leave out|don['’]t add|do not add|use (?:only )?(?:half|less|more|double)|halve|double)\b"#) {
                let words = " " + block.text.placeWords + " "
                if comparison.part.items.contains(where: { item in
                    let name = item.name.placeWords
                    return !name.isEmpty && (words.contains(" " + name + " ") ||
                        name.split(separator: " ").last.map { $0.count >= 4 && words.contains(" " + $0 + " ") } == true)
                }) {
                    draft.warn("Check the ingredients against the later directions.")
                }
            }
            comparison.read(block.text, comparingOnly: true)
            // A speaker can put a frequency word between the subject
            // and a kitchen instruction. Compare the plain clause as
            // well. Neither reading may add an ingredient or a step.
            if checkingCaption != nil, block.text.recipeContains(number) {
                let plain = block.text.replacingOccurrences(of: modifier, with: "$1", options: .regularExpression)
                if plain != block.text { comparison.read(plain, comparingOnly: true) }
            }
        }
        for warning in comparison.conflicts { draft.warn(warning) }
        if checkingCaption != nil, comparison.unlistedMeasure { draft.warn(unlistedMeasureWarning) }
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

    // A second list may give only names or rough measures. Match the
    // whole label within one part, never a range, alternative or split dose.
    private static let kitchenDose = #"(?:a )?(?:pinch|dash|splash|drizzle|handful|squeeze|spoonful|drop)"#
    private static let estimatedDose = "(?:" + approximate + #"\h+(?:"# + numericMeasure + #"\h*|(?:"# +
        spokenCount + #")\h+)|a couple of\h+)"# + unit
    private static let looseDose = "(?:" + kitchenDose + "|" + informal + "|" + estimatedDose + ")"

    private static func preferMeasuredPortions(in draft: inout RecipeImport) {
        var checks = [String]()
        func clean(_ part: inout RecipePart) {
            guard part.items.contains(where: { $0.amount == nil }) else { return }
            let exact = Dictionary(grouping: part.items.filter { $0.amount != nil && !$0.unit.isEmpty },
                                   by: { $0.name.ingredientKey })
            guard !exact.isEmpty else { return }
            var repeats = [(item: RecipePortion, dose: RecipePortion, qualifier: String)]()
            for item in part.items where item.amount == nil && item.componentID == nil && item.savedVersionID == nil {
                let raw = (item.unit + " " + item.name).recipeTrim
                guard raw.count <= 156 else { continue }
                let pair = raw.recipeGroups("^(" + looseDose + #")\h+(?:of\h+)?(.+)$"#)
                let label = (pair.last ?? raw).ingredientKey
                let key = label.hasPrefix("the ") ? String(label.dropFirst(4)) : label
                guard item.unit.isEmpty || !pair.isEmpty,
                      let matches = exact[key], matches.count == 1, let dose = matches.first else { continue }
                repeats.append((item, dose, pair.first ?? ""))
            }
            // A lone splash can be an additional portion. Require a
            // repeated list before dropping an explicit kitchen measure.
            let list = Set(repeats.map { $0.dose.id }).count > 1
            var removed = Set<UUID>()
            for (item, dose, qualifier) in repeats {
                if !list, isServingMeasure(item) || qualifier.recipeContains("^" + kitchenDose + "$") { continue }
                if qualifier.recipeContains("^" + estimatedDose + "$"),
                   !qualifier.ingredientKey.hasSuffix(" " + dose.quantity.ingredientKey) {
                    guard checks.count < 8 else { continue }
                    if hasAmbiguousDose(qualifier) { checks.append(separatorWarning) }
                    checks.append("Check \(dose.name). The post mentions \(dose.quantity) and \(qualifier).")
                }
                removed.insert(item.id)
            }
            guard !removed.isEmpty else { return }
            part.items.removeAll { removed.contains($0.id) }
            if checks.isEmpty { checks.append("Check repeated ingredients against the original post.") }
        }
        clean(&draft.drink)
        for index in draft.components.indices { clean(&draft.components[index]) }
        for note in checks { draft.warn(note) }
    }

    private static func check(_ item: RecipePortion, against listed: [RecipePortion], in draft: inout RecipeImport) {
        guard draft.warnings.count < 10, item.amount != nil || statedMeasure(item) else { return }
        let name = ingredientIdentity(item.name)
        let matches = listed.filter { ingredientIdentity($0.name) == name && ($0.amount != nil || statedMeasure($0)) }
        guard let prior = matches.first, !matches.contains(where: { doseKey($0) == doseKey(item) }) else { return }
        draft.warn("Check \(prior.name). The post mentions \(prior.quantity) and \(item.quantity).")
    }

    static let correctionWarning = "The creator mentions a correction. Verify the measurements before saving."

    /// A reference to a different post can still make it unclear which
    /// list the author meant. Keep the hold, without attributing an error
    /// to the current serving. A second, local correction takes priority.
    static func refersToOtherPost(_ text: String) -> Bool {
        let source = #"(?:in|on|from)\h+(?:(?:my|our|the|a)\h+)?(?:another|older|different|previous|earlier|last|prior|other)\h+(?:post|video|reel|upload|clip|tutorial)"#
        let subject = #"(?:amounts?|measurements?|quantit(?:y|ies)|doses?|ratios?|proportions?)"#
        let old = #"(?i)\b"# + subject + #"\h+"# + source + #"\h+(?:is|are|was|were)\h+(?:wrong|incorrect|a mistake)\b"#
        let rest = text.recipeReplacing(old, with: "")
        return rest != text && !rest.recipeContains(#"\b(?:wrong|incorrect|error|mistake|typo|correction|meant|misprint\w*|should (?:be|read)|make that)\b"#)
    }

    /// An explicit withdrawal can invalidate a measured list without
    /// naming a replacement amount. Require the object of that clause
    /// to match a listed ingredient. Never apply the change silently.
    private static func changesIngredient(_ text: String, in items: [RecipePortion]) -> Bool {
        let cue = #"\b(?:(?:don['’]t|do not|never|no longer)\h+(?:uses?|add|include)|leave out|omit|skip|exclude|swap(?:ped)?|replace[ds]?|switch(?:ed)?|"# +
            #"no more|instead of|rather than|(?:made|tried) (?:it|this) (?:without|with no)|use (?:less|more|half)|(?:double|halve) the)\h+(?:(?:the|your)\h+)?"#
        // Require the entire clause for ambiguous verbs. Moving milk
        // from the heat or dropping syrup into a cup is still a step.
        let noun = #"(?:the )?([\p{L} ’'-]{2,70}?)"#
        let withdrawn = #"^(?:(?:forget|drop|remove|cut out|scratch|delete) "# + noun +
            #"(?: from (?:(?:my|the|our|this|your) )?(?:drink|recipe|ingredient list|ingredients))?|leave "# + noun +
            #" out|(?:(?:i|we) )?(?:skipped|left out) "# + noun +
            #"|(?:using |that )?"# + noun + #" (?:is(?:n['’]t| not) needed|(?:is|was) (?:a (?:mistake|typo)|wrong|no longer needed)))$"#
        guard text.recipeContains(cue) || text.recipeContains(
            #"\b(?:correction|sorry|oops|mistake|changed|swapped)\b"#) || text.recipeContains(
            #"\b(?:forget|drop|remove|cut|scratch|delete|leave|skipped|left out|mistake|typo|wrong|needed)\b"#) else { return false }
        let names = items.map { ingredientIdentity($0.name).placeWords }.filter { !$0.isEmpty }
        // A changed ingredient need not have a new quantity. Compare
        // the full denied name. If speech lost the original noun, a
        // stated replacement in the same ingredient family is only a
        // reason to ask for review. Never substitute or transfer a dose.
        let explicit = #"^(?:(?:correction|edit|oops|sorry)[:,]?\h+[\p{L} ’'-]{2,64},?\h+not\h+(?:the\h+)?([\p{L} ’'-]{2,64})|(?:i|we) got (?:the )?([\p{L} ’'-]{2,64}) wrong)$"#
        let revised = #"^(?:(?:my mistake|oops|correction|sorry)[,:]?\h+)?(?:(?:i|we) (?:changed to|switched to|swapped in)|(?:instead of|rather than) [\p{L} ’'-]{2,60},)\h+([\p{L} ’'-]{2,64})$"#
        for raw in text.split(whereSeparator: { $0.isNewline || ".!?".contains($0) }) {
            let line = String(raw).recipeTrim
            if !text.contains("?"), let denied = line.recipeGroups(explicit).first(where: { !$0.isEmpty }),
               names.contains(denied.placeWords) { return true }
            if let new = line.recipeGroups(revised).first,
               !text.contains("?"), text.recipeContains(#"\b(?:correction|sorry|oops|my mistake)\b"#) {
                let proposed = new.recipeReplacing(#"(?i)^(?:try|use)\h+|\h+instead$"#, with: "").placeWords
                if let noun = proposed.split(separator: " ").last, noun.count >= 3,
                   !names.contains(proposed), kitchenIngredient(proposed),
                   names.filter({ $0.hasSuffix(" " + noun) }).count == 1 { return true }
            }
            let direct = line.recipeGroups(cue + #"([\p{L} ’'-]{2,70})"#).first
            guard let object = direct ?? line.recipeGroups(withdrawn).first(where: { !$0.isEmpty }) else { continue }
            let words = object.placeWords + " "
            if names.contains(where: { direct == nil ? words == $0 + " " : words.hasPrefix($0 + " ") }) { return true }
            let terms = words.split(separator: " ")
            if terms.count == 1, let noun = terms.first, noun.count >= 3,
               names.filter({ $0.hasSuffix(" " + noun) }).count == 1 { return true }
        }
        return false
    }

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
        if name.recipeContains(listHeading) ||
            name.recipeContains(#"^(?:directions|steps|instructions|method|measurements|recipe)\s+(?:coming|in|on|tomorrow|will)\b"#) ||
            name.recipeContains(#"^(?:for (?:one|your|the|each) (?:drink|serving|glass|cup)|in (?:a|the|your) (?:cup|mug|glass))\h*:?$"#) { return nil }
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

    // A transcript can break immediately after a unit, or give a count
    // with the noun before the unit. Neither requires a following word.
    private static let cueMeasure = try? NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\d/.,])(?:"# + measurePattern + "|(?:" + numericMeasure + "|" +
            spokenCount + #")\h+(?:\p{L}+\h+){1,2}"# + unit + "$)")

    /// Only the two touching rows can be a single utterance. A heading
    /// earlier in a cue must not hide its last measured ingredient.
    static func separateMeasuredRows(_ prior: String, _ next: String) -> Bool {
        guard let cueMeasure, let tail = prior.split(whereSeparator: \.isNewline).last,
              let head = next.split(whereSeparator: \.isNewline).first else { return false }
        let left = String(tail).recipeTrim, right = String(head).recipeTrim
        // Some verbs introduce a measured list without being preparation
        // steps. Don't swallow the dose into the preceding drink title.
        if right.count <= 180, left.count <= 80,
           right.recipeContains(#"^(?:use|using|gather|(?:i|we|you) (?:use|need|have))\h+"#),
           beginsMeasurement(right.recipeReplacing(leadIn, with: "")),
           separateServingTitle(left) != nil { return true }
        // A list opener between a spoken title and a dose belongs to
        // neither. A cue can have more text after the section marker.
        if right.recipeContains(listHeading) ||
            (beginsMeasurement(right) && left.recipeContains(listOpening + #"(?:[:?]|\h*$)"#)) { return true }
        let full = NSRange(left.startIndex..., in: left)
        guard let amount = cueMeasure.firstMatch(in: left, options: .anchored, range: full),
              !left.recipeContains(#"(?:[,/+&]|\b(?:with|and|of|into|to|for|or|de|di|con|avec|et|y|e))$"#)
        else { return false }
        // First-person narration or a new sentence about the drink
        // must never be appended to the ingredient name.
        if isInstruction(right) || right.recipeContains(#"^(?:(?:i|we|you|he|she|they|it)\b|(?:this|that)(?:['’]s| is| was)\b)"#) {
            return true
        }
        // Do not let a separate instruction or another complete portion
        // become part of a measured ingredient's name. A bare unit still
        // needs its noun from the following cue.
        if amount.range != full,
           right.recipeContains(#"^(?:use|avoid|never|do not|don['’]t|set (?:it )?to|preheat)\b"#) ||
            (!beginsMeasurement(right) && right.recipeContains("^" + number) && portion(right, standalone: false) != nil) {
            return true
        }
        guard let match = cueMeasure.firstMatch(in: right, range: NSRange(right.startIndex..., in: right)),
              let measure = Range(match.range, in: right) else { return false }
        // A bare amount still needs the noun before a later dose.
        if amount.range == full, match.range.location > 0 { return false }
        let lead = String(right[..<measure.lowerBound]).recipeTrim
        if lead.hasSuffix(",") { return lead.recipeContains(#"^(?:for|in|on|to|first|then|now|next|finally)\b"#) }
        return !lead.recipeContains(#"(?:[/+&]|\b(?:with|and|of|plus|over|into|to|by|or|de|di|con|avec|et|y|e))$"#)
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
               last.text.recipeContains(#"(?:\d|[½¼¾⅓⅔⅛]|\b(?:of|de|and|with|one|two|three|half|quarter|ml|oz|cups?|tsp|tbsp|shots?|grams?|teaspoons?|tablespoons?))\s*$"#) ||
                (last.text.recipeContains(#"\b(?:single|double|triple|quad(?:ruple)?)$"#) &&
                    cue.text.recipeContains(#"^(?:shot|espresso|lungo|ristretto)\b"#)),
               !cue.text.recipeContains(action), !separateMeasuredRows(last.text, cue.text) {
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
        var recoveredCommand = false
        var unlistedMeasure = false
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

        /// A measured list can include a bare row without a bullet. Only
        /// inspect physical fields before the first method. An ordinary
        /// sentence mentioning an ingredient cannot extend the list.
        mutating func checkWrittenList(_ caption: String) {
            guard hasIngredients, part.hasMethod, !ambiguous else { return }
            let fields = caption.replacingOccurrences(of: #"(?<![\h\d½¼¾⅓⅔⅛⅜⅝⅞])\h+[-–—]\h+"#,
                with: "\n", options: .regularExpression)
                .split(whereSeparator: { $0.isNewline || $0 == ";" })
                .prefix(36).map { String($0).recipeTrim }
            guard fields.first?.placeWords == part.name.placeWords,
                  let end = fields.firstIndex(where: { isInstruction($0) || $0.recipeContains(methodHeading) }),
                  (4...33).contains(end) else { return }
            let body = fields[1..<end]
            guard body.lazy.filter(beginsMeasurement).prefix(2).count == 2 else { return }
            var insertion = part.items.count
            for field in body.reversed() {
                guard field.count <= 512 else { lacksAmounts = true; continue }
                if field.recipeContains(listHeading) || field.recipeContains(audience) ||
                    field.recipeContains(commercial) || SocialVisualEvidence.isInterfaceLabel(field) { continue }
                let label = field.replacingOccurrences(of: #"(?i)^some\h+"#, with: "", options: .regularExpression)
                var item = compactPortion(label)
                if item == nil {
                    let informal = field.recipeGroups(
                        #"^((?:a few|several|some)\h+(?:splashes|dashes|pinches|drops|handfuls))\h+of\h+(.+)$"#)
                    if informal.count == 2, isIngredientLabel(informal[1]) {
                        item = RecipePortion(name: informal[1], unit: informal[0])
                    }
                }
                if item == nil, plausibleName(field), field.split(separator: " ").count <= 4,
                   field.recipeContains(#"\h(?:leaves|sprigs?|slices?|pods?|sticks?|flakes?)$"#) {
                    item = RecipePortion(name: field)
                }
                guard let item else {
                    // A short unknown label between measurements deserves
                    // review. Never assign prose to an ingredient.
                    if field.hasPrefix("?") || field.recipeContains(
                        #"^(?:TBD\b|(?:fresh|dried|grated|ground|chopped|optional)\h+[\p{L}-]{2,30}$|\p{L}{3,20}\h+\p{L}{3,20}s$|[\p{L}-]{3,28}$)"#
                    ) { lacksAmounts = true }
                    continue
                }
                let key = ingredientIdentity(item.name)
                if let index = part.items.firstIndex(where: { ingredientIdentity($0.name) == key }) {
                    insertion = index
                    let existing = part.items[index]
                    if existing.amount == nil, existing.unit.isEmpty, !isServingMeasure(existing),
                       !existing.name.recipeContains(#"\(optional\)$"#) { lacksAmounts = true }
                } else if item.amount == nil, !isServingMeasure(item) {
                    if part.items.count < 32 { part.items.insert(item, at: insertion) }
                    if !item.name.recipeContains(#"\(optional\)$"#) { lacksAmounts = true }
                }
            }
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
                // An affirmative measured instruction can also yield a
                // plain-text label. Keep the dose once and retain review.
                if mentionsShots(name), let shot = portion(countedShots(name), standalone: false),
                   shot.amount != nil, normalized(shot.unit) == "shot", declared.contains(ingredientIdentity(shot.name)) {
                    if conflicts.count < 8, !conflicts.contains(shotWarning) { conflicts.append(shotWarning) }
                    continue
                }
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
                           namedServing: Bool = false, allowHeading: Bool = true, videoFrame: Bool = false,
                           attachedRecipe: Bool = false, writtenList: Bool = false) {
            guard !ambiguous else { return }
            // A closed written recipe accepts only a conflicting measure.
            // Skip unrelated frames before tokenizing every line. Explicit
            // corrections without numbers are checked on the full post.
            let block = comparingOnly ? comparisonText(block) : block
            if comparingOnly, !block.recipeContains(number),
               !mentionsShots(block) { return }
            var newKeys = [String: Int]()
            var lines = rows(block)
            if attachedRecipe, let first = lines.first, let heading = invitationTitle(first) {
                lines[0] = heading
            }
            if writtenList, block.recipeContains(#"\b(?:then|and)\h+"#), separateListCommand(&lines) {
                recoveredCommand = true
            }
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
                let direct = isInstruction(line)
                let continued = !direct && (comparingOnly || part.hasMethod) && hasIngredients ? continuedCommand(line) : nil
                let isAction = direct || continued != nil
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
                // A batch quantity can challenge a stated dose. Never
                // reinterpret it as an additional single-serving ingredient.
                if !comparingOnly, !revision, !part.name.isEmpty, !part.name.recipeContains(preparationType),
                   line.recipeContains(number), line.recipeContains(batchSuffix) {
                    let notice = "Check which amounts are for the batch and which are for one drink."
                    if !conflicts.contains(notice), conflicts.count < 8 { conflicts.append(notice) }
                    continue
                }
                let command = continued ?? line
                let field = comparingOnly || revision ? measurement(command, for: [part.name.ingredientKey]).text : command
                var unresolved = false
                var loose = [String]()
                var portions = quantities(field, isAction: isAction, unmeasured: { loose.append($0) },
                                          unresolved: { unresolved = true })
                if !comparingOnly, !revision, !part.name.isEmpty, hasIngredients || !portions.isEmpty {
                    unmeasured += loose
                }
                if comparingOnly, !unlistedMeasure,
                   unlinkedMethod(field, in: part.items) || (missingNestedDose(field, in: part.items) && block.contains(line)) {
                    unlistedMeasure = true
                }
                if !comparingOnly, !revision, isAction, portions.contains(where: {
                    $0.amount == nil && $0.unit.recipeContains(doseWord)
                }) { unresolved = true }
                if unresolved, !comparingOnly, !revision, conflicts.count < 8 {
                    let warning = "Check the measurement in the preparation step."
                    if !conflicts.contains(warning) { conflicts.append(warning) }
                }
                if anchored, position >= 0, !comparingOnly, !part.name.isEmpty,
                   let held = heldVisualAmount(field) {
                    portions = [held]
                    lacksAmounts = true
                }
                if position < 0 || anchored, !comparingOnly, !part.name.isEmpty, portions.isEmpty,
                   field.hasPrefix("?"), let item = compactPortion(field) {
                    portions.append(item)
                    lacksAmounts = true
                }
                // Speech often lists a few measured ingredients, then
                // an indefinite addition. Retain it as unmeasured.
                if !isAction, !comparingOnly, !revision, !part.name.isEmpty, hasIngredients,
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
                        if comparingOnly, !unlistedMeasure, missingDose(item, in: part.items, instruction: isAction) {
                            unlistedMeasure = true
                        }
                        if !comparingOnly && !revision { part.items.append(item) }
                        continue
                    }
                    let prior = part.items[index]
                    if item.amount == nil, !statedMeasure(item) {
                        // A dose and a later garnish on the same written
                        // list may both be intended. Keep each row once.
                        if anchored, !isAction, !revision, prior.amount != nil,
                           prior.name.ingredientKey == item.name.ingredientKey,
                           item.unit.recipeContains("^" + garnishUnit + "$"),
                           !part.items.contains(where: { $0.name.ingredientKey == item.name.ingredientKey && $0.unit == item.unit }) {
                            part.items.append(item)
                        }
                        continue
                    }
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
                        // Preserve the exact dose and its step after an
                        // early estimate, with both readings in the warning.
                        if !comparingOnly, !revision, item.amount != nil, prior.amount == nil,
                           prior.componentID == nil, prior.savedVersionID == nil,
                           prior.name.ingredientKey == item.name.ingredientKey, prior.unit.recipeContains("^" + looseDose + "$") {
                            if hasAmbiguousDose(prior.unit), !conflicts.contains(separatorWarning) { conflicts.append(separatorWarning) }
                            part.items[index] = item
                        } else { disagrees = true }
                    }
                }
                if isAction, !comparingOnly, !disagrees, !revision {
                    if continued != nil { recoveredCommand = true }
                    unmeasured += directedIngredients(command)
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

    /// A bare unit on a card does not mean one unit. Qualitative
    /// measures and printed ranges are already meaningful on their own.
    static func isMissingNumber(_ item: RecipePortion) -> Bool {
        guard item.amount == nil, !item.unit.isEmpty,
              !item.unit.recipeContains(#"^(?:pinch|dash|spoonful)$"#) else { return false }
        return item.unit.recipeContains("^" + unit + #"\.?$"#)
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

    /// Keep the exact role of a separate ingredient bullet. A question
    /// mark is evidence of the unit only, and a range has no single dose.
    static func compactPortion(_ text: String) -> RecipePortion? {
        if text.hasPrefix("?"), let item = cleanUnmeasuredRow(.init(name: text)), !item.unit.isEmpty { return item }
        if let item = portion(text, standalone: true) { return item }
        let range = text.recipeGroups("^(" + numericMeasure + #"\h*"# + unit + #"\h*(?:[-–—]|to|or)\h*"# +
            numericMeasure + #"\h*"# + unit + #")\h+(?:of )?(.+)$"#)
        if range.count == 2, plausibleName(range[1]) { return RecipePortion(name: range[1], unit: range[0]) }
        if isIngredientLabel(text) || (text.recipeContains(#"\(optional\)$"#) && plausibleName(text)) {
            return RecipePortion(name: text)
        }
        return nil
    }

    /// Keep ambiguous portions for explicit review. Reparsing a partial
    /// list as free narration could drop them and make the serving appear
    /// complete. Leave ingredient IDs and batch links intact.
    static func checkCompactList(_ draft: inout RecipeImport, lines: [String], skipped: Bool) -> Bool {
        func recover(_ part: inout RecipePart) {
            for i in part.items.indices where part.items[i].componentID == nil {
                let prior = part.items[i]
                var raw = prior.name
                if prior.amount != nil {
                    // A generic amount parser can split a range at “or”.
                    // Use the original fractions without rounding them.
                    guard prior.name.recipeContains(#"^(?:[-–—]|or\b|to\b)"#),
                          let original = lines.first(where: { line in
                              guard line.hasSuffix(prior.name) else { return false }
                              let reading = RecipePortion.parse(line)
                              return reading.amount == prior.amount && reading.unit == prior.unit && reading.name == prior.name
                          }) else { continue }
                    raw = original
                }
                guard let item = compactPortion(raw) else { continue }
                part.items[i].name = item.name
                part.items[i].unit = item.unit
                part.items[i].amount = item.amount
            }
        }
        recover(&draft.drink)
        for i in draft.components.indices { recover(&draft.components[i]) }
        guard skipped || ([draft.drink] + draft.selected).contains(where: { part in
            part.items.contains {
                $0.name.contains("?") || $0.name.recipeContains(#"^(?:[-–—]|or\b|to\b)"#) ||
                    ($0.amount == nil && !isServingMeasure($0))
            }
        }) else { return false }
        draft.warn("Check the ingredient list against the original post.")
        return true
    }

    static func isIngredientLabel(_ text: String) -> Bool {
        !text.recipeContains(listHeading) && namedIngredient(text) != nil
    }

    private static func namedIngredient(_ text: String) -> String? {
        guard text.count <= 58, text.split(separator: " ").count <= 5, plausibleName(text),
              text.recipeContains(#"\b(?:coffee|espresso|matcha|tea|chai|cocoa|chocolate|juice|milk|water|sugar|syrup|jam|honey|cream|foam|spice|powder|salt|ice|yogurt|seltzer|concentrate|cold brew|butter|peels?|zest|nibs|berries|seeds|chips|purée|puree)$"#),
              !text.recipeContains(#"\b(?:my|our|your|the|one|some|it|for|is|of|to|in|at|on|by|from|through|free|shop|menu|large|small|extra|using|no|without|not|too|this|made|available|instead|remaining)\b"#),
              !text.recipeContains(#"\b(?:about|regarding|on|thoughts?|opinions?|commentary|tips?)\b"#),
              !text.recipeContains(number), !text.recipeContains(#"\b"# + unit + #"\b"#),
              !text.recipeContains(action) else { return nil }
        return text
    }

    private static let informal = #"(?:a\h+(?:little(?: of)?|(?:bit|splash|drizzle|handful|touch|drop)\h+of)|plenty of|as much|some)"#

    /// Grammatical objects, not arbitrary words in the transcript. Keep
    /// the exact original direction for any nonspecific measure. Even a
    /// strongly named ingredient here has no numeric amount.
    private static func directedIngredients(_ text: String, methodOnly: Bool = false, prepared: String? = nil) -> [String] {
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
                if let prepared, name.placeWords == prepared { return name }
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

    /// An equivalent is evidence for the original amount, never a
    /// replacement. Compare exact scales within a family first. Kitchen
    /// sizes vary across regions, so only use them to screen an explicit
    /// approximation. Never infer the density of an ingredient.
    private static func agrees(_ left: RecipePortion, _ right: RecipePortion, approximate: Bool) -> Bool {
        guard let x = left.amount, let y = right.amount, x > 0, y > 0 else { return false }
        let a = normalized(left.unit), b = normalized(right.unit)
        guard !a.isEmpty && !b.isEmpty else { return false }
        func near(_ first: Double, _ second: Double) -> Bool {
            let tolerance = approximate ? 0.10 : 0.000001
            return abs(first - second) <= tolerance * max(first, second)
        }
        if a == b { return near(x, y) }
        let mass = ["mg": 0.001, "g": 1, "kg": 1000]
        // Use standard metric kitchen spoons only for the consistency
        // check. Keep the creator's actual units in the draft.
        let volume = ["ml": 1.0, "cl": 10, "dl": 100, "l": 1000, "tsp": 5, "tbsp": 15]
        for family in [mass, volume] {
            if let first = family[a], let second = family[b] { return near(first * x, second * y) }
        }
        guard approximate else { return false }
        let customary = ["cup": 240.0, "fl oz": 30, "oz": 30]
        if let first = volume[a] ?? customary[a], let second = volume[b] ?? customary[b] {
            return near(first * x, second * y)
        }
        return false
    }

    /// Compare complete written variants only when the public post could
    /// not supply a unique caption. Never add ingredients from a variant.
    static func captionDoseConflicts(_ primary: String, variants: Set<String>) -> Set<String> {
        guard (1...8).contains(variants.count), primary.utf8.count <= 8192,
              primary.contains(where: \.isNumber) else { return [] }
        func recipes(_ text: String) -> [String: [RecipePart]] {
            let recipe = RecipeReader.read(text)
            let parts = ([recipe.drink] + recipe.components).filter {
                $0.hasMethod && !$0.name.placeWords.isEmpty && (1...32).contains($0.items.count)
            }
            return Dictionary(grouping: parts, by: { $0.name.placeWords })
        }
        func portions(_ part: RecipePart) -> [String: [RecipePortion]] {
            Dictionary(grouping: part.items.filter { $0.amount != nil && !$0.unit.isEmpty },
                       by: { ingredientIdentity($0.name) })
        }
        func servings(_ part: RecipePart) -> Double? {
            if part.yield.isEmpty { return 1 }
            let pattern = #"^(?:serves|makes|yield)\h*:?\h*([1-9]\d{0,2})(?:\h+(?:servings?|drinks?|glass(?:es)?|cups?))?\.?\z"#
            return part.yield.recipeGroups(pattern).first.flatMap(Double.init)
        }
        let originals = recipes(primary)
        guard !originals.isEmpty else { return [] }
        var conflicts = Set<String>()
        for text in variants where text.utf8.count <= 8192 && text.contains(where: \.isNumber) {
            let others = recipes(text)
            for (title, listed) in originals where !conflicts.contains(title) {
                // Repeated names, split doses and unmatched yields are
                // ambiguous. Never compare two different batches.
                guard listed.count == 1, let first = listed.first, others[title]?.count == 1,
                      let second = others[title]?.first, first.yield.isEmpty == second.yield.isEmpty,
                      let a = servings(first), let b = servings(second) else { continue }
                let rows = portions(second)
                for (name, values) in portions(first) where !name.isEmpty {
                    guard values.count == 1, rows[name]?.count == 1, var left = values.first,
                          var right = rows[name]?.first, let x = left.amount, let y = right.amount,
                          !left.unit.isEmpty, !right.unit.isEmpty else { continue }
                    left.amount = x / a
                    right.amount = y / b
                    if !agrees(left, right, approximate: false) { conflicts.insert(title); break }
                }
            }
        }
        return conflicts
    }

    static func isInstruction(_ line: String) -> Bool {
        line.recipeContains(action) || introductoryDirection(line) != nil
    }

    private static let disallowedContinuation = #"\b(?:favou?rites?|bookmarks?|playlist|folder|collection|instead|not|if)\b"#

    // A caption may change from quantities to instructions on the same
    // line. Split before quantity cleanup discards the verb or the timer.
    // Require a title and a complete measured list, independent of any dose
    // in the instruction. Keep action-led sentences as a single step.
    private static let listCommand = try? NSRegularExpression(
        pattern: #"(?i)(?:,\h*|\h+)(?:and\h+|(?=then\h+))(?="# + action.dropFirst() + ")")

    private static func separateListCommand(_ lines: inout [String]) -> Bool {
        guard let listCommand, let cueMeasure, let first = lines.first,
              Observations.isStandaloneHeading(first) else { return false }
        for index in lines.indices.dropFirst().prefix(34) {
            let line = lines[index]
            if line.recipeContains(listHeading) || line.recipeContains(servingSize) { continue }
            guard beginsMeasurement(line) else { return false }
            guard let match = listCommand.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let cut = Range(match.range, in: line) else { continue }
            let command = String(line[cut.upperBound...])
            guard command.count <= 192, !command.contains("?"), !command.recipeContains(audience),
                  !command.recipeContains(disallowedContinuation), !differentServing(line, []),
                  !needsMethodReview(RecipePart(steps: [command])),
                  !command.recipeContains(measurePattern + #"[.!]?$"#) else { return false }
            let prefix = String(line[..<cut.lowerBound])
            var names = Set<String>()
            for row in lines[1..<index] + [prefix] {
                if row.recipeContains(listHeading) || row.recipeContains(servingSize) { continue }
                // Reuse the same dose boundaries as the actual import, including
                // lists using slashes next to fractional amounts.
                var uncertain = false
                let items = quantities(row, isAction: false, unmeasured: { _ in uncertain = true },
                                       unresolved: { uncertain = true })
                // Reading some doses doesn't establish that the whole list
                // survived. An alternative or omitted clause needs review.
                let normalized = measureText(row)
                guard !uncertain, !items.isEmpty, !row.recipeContains(#"\b(?:or|either|instead)\b"#),
                      cueMeasure.numberOfMatches(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)) == items.count
                else { return false }
                for item in items {
                    guard names.count < 32, item.amount != nil, statedMeasure(item) else { return false }
                    names.insert(ingredientIdentity(item.name))
                }
            }
            guard names.count >= 2, preparationCommand(command, matching: names) else { return false }
            lines[index] = prefix
            lines.insert(command, at: index + 1)
            return true
        }
        return false
    }

    // In a single unpunctuated utterance the last verb can become
    // part of the final ingredient. Split only a complete measured
    // list with one unambiguous title and a standalone kitchen action.
    private static let spokenCommand = try? NSRegularExpression(
        pattern: #"(?i),?\h+(?:and\h+)?(?="# + action.dropFirst() + ")")

    // Speech may have no pause between a dose, a timed action and
    // a final rest. Keep the original words, including the clock.
    private static let timedAction = try? NSRegularExpression(
        pattern: "(?i)" + action + #"\h+(?:for\h+)?(?:\d{1,3}|"# + integer +
            #")\h*(?:secs?|seconds?|mins?|minutes?|hours?)\b"#)

    private static func timedSteps(_ text: String, names: Set<String>) -> [String]? {
        guard let match = timedAction?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let end = Range(match.range, in: text)?.upperBound else { return nil }
        let rest = String(text[end...]).trimmingCharacters(in: CharacterSet(charactersIn: ",. !"))
        if rest.isEmpty { return [text] }
        guard rest.recipeContains("^(?:" + resting + ")$") ||
                preparationCommand(rest, matching: names, spoken: true) else { return nil }
        return [String(text[..<end]), rest]
    }

    static func separatedSpokenList(_ caption: String, _ evidence: [SocialEvidence]) -> [SocialEvidence]? {
        guard (1...12).contains(evidence.count), caption.utf8.count <= 110, let cueMeasure, let spokenCommand,
              evidence.allSatisfy({ $0.kind != .slide && $0.text.utf8.count <= 512 }),
              let speech = evidence.first(where: { $0.kind == .speech && $0.text.recipeContains(number) })?.text,
              !speech.contains("?"), !speech.contains(where: \.isNewline), !differentServing(speech, []),
              !speech.recipeContains(disallowedContinuation + #"|\b(?:unless|either|or|when|but|instead|correction|actually)\b"#)
        else { return nil }
        var line = measureText(speech.recipeTrim)
        var spokenTitle: String?
        var others = ([caption] + evidence.filter { $0.kind != .speech || $0.text != speech }.map(\.text)).filter { !$0.isEmpty }
        if let intro = introductoryDose(line), intro.count == 2 {
            spokenTitle = title(intro[0], namedServing: false)?.name
            line = intro[1]
        }
        if line.recipeContains(#"^(?:use|using|gather|(?:i|we|you)(?:['’]ll| will)?\h+(?:use|need))\h+"#) {
            line = line.recipeReplacing(leadIn, with: "")
        }
        let hits = cueMeasure.matches(in: line, range: NSRange(line.startIndex..., in: line))
        guard (2...12).contains(hits.count), let first = hits.first, let last = hits.last,
              let beginning = Range(first.range, in: line)?.lowerBound,
              let end = Range(last.range, in: line)?.upperBound else { return nil }
        let lead = String(line[..<beginning]).recipeTrim
        let directed = lead.recipeContains(action + "$")
        if !directed && !lead.isEmpty {
            guard spokenTitle == nil else { return nil }
            spokenTitle = lead.trimmingCharacters(in: CharacterSet(charactersIn: ".,"))
        }
        if let spokenTitle { others.append(spokenTitle) }
        guard let transition = spokenCommand.firstMatch(in: line, range: NSRange(end..., in: line)),
              let cut = Range(transition.range, in: line) else { return nil }
        let prefix = String(line[beginning..<cut.lowerBound])
        let command = String(line[cut.upperBound...])
        others.removeAll { $0.placeWords == command.placeWords }
        func spokenHeading(_ text: String) -> String? {
            if let name = separateServingTitle(text) { return name.placeWords }
            guard text.recipeContains(preparationType + "$"), Observations.isStandaloneHeading(text) else { return nil }
            return text.placeWords
        }
        guard let heading = others.first.flatMap(spokenHeading),
              others.allSatisfy({ spokenHeading($0) == heading }),
              !prefix.recipeContains(informal), command.count <= 192, !command.recipeContains(measurePattern),
              !needsMethodReview(RecipePart(steps: [command])) else { return nil }
        var uncertain = false
        let items = quantities(prefix, isAction: false, unmeasured: { _ in uncertain = true }, unresolved: { uncertain = true })
        let names = Set(items.map { ingredientIdentity($0.name) })
        guard !uncertain, items.count == hits.count, names.count == items.count,
              items.allSatisfy({ $0.amount != nil && statedMeasure($0) && !invalidQuantity($0) &&
                  !$0.name.recipeContains(number) && kitchenIngredient($0.name) }),
              context(caption, evidence) == .ordinary else { return nil }
        let timed = prefix.hasSuffix(".") ? nil : timedSteps(command, names: names)
        guard timed != nil || preparationCommand(command, matching: names, spoken: true) else { return nil }
        if directed {
            guard timed != nil, !command.recipeContains(#"^then\b"#), !line[cut].contains(",") else { return nil }
        }
        let list = directed ? String(line[..<cut.lowerBound]) : prefix
        let lines = [spokenTitle, list].compactMap { $0 } + (timed ?? [command])
        return evidence.map { item in
            guard item.kind == .speech, item.text == speech else { return item }
            // Only this recipe read gets new line boundaries. Word
            // timings still belong to the original transcript.
            let text = lines.joined(separator: "\n")
            return SocialEvidence(kind: .speech, position: item.position, text: text, channel: item.channel)
        }
    }

    /// A transition can introduce an aside just as easily as a direction.
    /// Require a kitchen object, a measured addition, or a preparation cue.
    private static func preparationCommand(_ command: String, matching names: Set<String>, spoken: Bool = false) -> Bool {
        guard let verb = command.range(of: action, options: [.regularExpression, .caseInsensitive]) else { return false }
        let object = String(command[verb.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
        if object.isEmpty { return command.recipeContains(#"^then\h+(?:stir|whisk|blend|mix|shake|strain|chill|serve)[.!]?$"#) }
        if beginsMeasurement(object) {
            let measures = measureText(object)
            guard !object.recipeContains(#"\b(?:or|either|instead)\b"#),
                  cueMeasure?.numberOfMatches(in: measures, range: NSRange(measures.startIndex..., in: measures)) == 1
            else { return false }
            let items = quantities(command, isAction: true)
            return items.count == 1 && items.allSatisfy { $0.amount != nil && statedMeasure($0) }
        }
        guard !object.recipeContains(measurePattern) else { return false }
        let target = object.recipeReplacing(#"^(?:(?:it|this)\h+)?(?:(?:into|over|in|through|with|on)\h+)?(?:(?:the|an?|your)\h+)?"#, with: "")
        let destination = !spoken || object.recipeContains(#"^(?:it |this )?(?:into|over|in|through|on)\b"#)
        if names.contains(ingredientIdentity(target)) ||
            (destination && (isIngredientLabel(target) || target.recipeContains("^" + vessel + "$"))) { return true }
        // A bare conjunction often describes a noun instead. Do not use a
        // preposition alone or a word like "mix" as evidence of preparation.
        return object.recipeContains(#"^(?:(?:it|everything|together|well|gently|vigorously|thoroughly)\h+)?(?:for\h+)?"# +
            numericMeasure + #"\h*(?:s|sec(?:ond)?s?|min(?:ute)?s?|hours?|°\h*[fc])$"#) ||
            object.recipeContains(#"^(?:(?:it|this|everything|together)\h+)?(?:well|gently|vigorously|thoroughly|together|immediately|cold|warm|hot|chilled|until\h+(?:smooth|frothy|foamy|combined|dissolved|thick|thickened|creamy|fluffy|cool|cold|warm|hot))$"#)
    }

    // Only after the recipe and its method have started. A narrator
    // can qualify the next command. Keep the full line as the step and
    // compare its object with the same doses as an unqualified command.
    private static func continuedCommand(_ line: String) -> String? {
        let lead = #"^(?:(?:(?:i|we|you|then) )?(?:gently|slowly|quickly|carefully|gradually|always|just|go ahead and)|"# +
            #"(?:once|when) (?:cool|cold|warm|hot|smooth|chilled),?|step \d{1,2}:|make sure to|seal and|"# +
            #"give it a(?: gentle| quick| good)?(?= (?:shake|stir|mix|whisk)\b))\h+(.+)$"#
        guard line.count <= 192, !line.contains("?"), let command = line.recipeGroups(lead).first,
              command.recipeContains(action),
              !command.recipeContains(disallowedContinuation) else { return nil }
        return command
    }

    /// A method heading alone can turn a reaction, question or link
    /// into a direction. Preserve the text for review when no step
    /// describes a preparation, or the last instruction was cut off.
    private static func needsMethodReview(_ part: RecipePart) -> Bool {
        guard let last = part.steps.last else { return false }
        // A noun phrase such as “blend of flavors” can start with
        // a word that also names a preparation action.
        if part.steps.contains(where: { $0.recipeContains(#"^\p{L}+ of\b"#) && isInstruction($0) }) { return true }
        if last.recipeContains(#"(?:\b(?:then|and|until|into|with|before|after)|[,…])\h*$"#) { return true }
        let lead = #"(?:,|\b(?:\p{L}{2,16}ly|then|and|just|do is|to))\h+"#
        // "Brewed" can describe the ingredients. Look for a narrator
        // or a direction, rather than an adjective on its own.
        let narrated = #"\b(?:i|we|you|then|next|finish by)\h+(?:(?:pour|mix|stirr|whisk|blend|steam|brew|froth|add|heat|swirl|steep|strain)(?:ed|ing)|combined|shaken|shook)\b"#
        return !part.steps.contains { step in
            guard !step.hasSuffix("?"), !step.recipeContains(
                #"\b(?:add|save|put)\b.{0,40}\b(?:folder|collection|bookmarks?|favo[u]?rites|playlist|saved posts|cart)\b"#)
            else { return false }
            return isInstruction(step) || step.recipeContains(lead + action.dropFirst()) ||
                step.recipeContains(narrated) ||
                step.recipeContains(#"\b(?:blender|shaker).{0,30}\d+\h*(?:sec(?:ond)?s?|min(?:ute)?s?)\b"#)
        }
    }

    /// Use the verb after a kitchen setting for measurement parsing,
    /// keeping the full sentence as the instruction. Do not scan ahead
    /// through arbitrary prose, negation or a different serving.
    private static let kitchenSetting = try? NSRegularExpression(
        pattern: #"^(?:(?:in|into|to)\h+(?:a|the|my|our|your)\h+(?:(?:little|small|large|tall)\h+)?"# +
            #"(?:cup|glass|mug|bowl|jar|blender|pitcher|shaker)|on\h+top\h+of\h+(?:the\h+)?ice|"# +
            #"(?:grab|take|get)\h+(?:a|the|my|our|your)\h+(?:cup|glass|mug|bowl|jar|pitcher|shaker)\h+and|"# +
            #"(?:put|place)\h+(?:some\h+)?ice\h+in(?:to)?\h+(?:a|the|my|our|your)\h+(?:cup|glass|mug|jar|shaker)\h+and|"# +
            #"(?:while|once|after)\h+(?:it|the\h+(?:drink|coffee|tea|milk|syrup))\h+(?:rests|cools|chills|steeps|brews)|"# +
            #"for\h+(?:(?:the|my|our|this)\h+)?(?:base|drink|serving)|here|(?:i|we|you)\h+also),?\h+"#,
        options: [.caseInsensitive])

    private static func introductoryDirection(_ line: String) -> String? {
        guard line.utf8.count <= 512, let setting = kitchenSetting?.firstMatch(
            in: line, range: NSRange(line.startIndex..., in: line)),
              let opening = Range(setting.range, in: line), line.recipeContains(number) else { return nil }
        let direction = String(line[opening.upperBound...])
        return direction.recipeContains(action) ? direction : nil
    }

    // A pause can finish a preparation. Require a change of state,
    // a kitchen object or a duration, so requests for comments and
    // phrases such as “the rest of the recipe” cannot become steps.
    private static let resting = #"(?:let|allow|leave)\h+(?:(?:it|this|(?:the|your) (?:batch|mixture|syrup|tea|coffee|drink|liquid|foam))\h+)?(?:to\h+)?(?:sit|stand|rest|steep|settle|infuse|cool|chill|thicken|until (?:cool|cold|chilled|thick))|"# +
        #"set\h+(?:(?:it|this|(?:the|your) (?:batch|mixture|syrup|tea|coffee|liquid))\h+)?aside(?=\h*(?:[,.!]|$|to\b|for\b|until\b))|"# +
        #"(?:rest|wait|leave)\h+(?:for\h+)?(?:about\h+)?(?:\d{1,3}|a few|"# + cardinal + #")\h+(?:secs?|seconds?|mins?|minutes?|hours?)"#

    // Words such as "warm" and "filter" can modify a beverage name.
    // Require a method cue before interpreting those as instructions.
    private static let action = #"^(?:in (?:a|the|your) (?:bowl|glass|mug|jar|blender),?\s+)?(?:(?:first|then|next|now|finally|after that|at home|luego|después|puis|ensuite),?\s+)?(?:(?:i|we|you)\s+)?(?:"# +
        #"top(?=\s+(?:(?:the|your|it|this|with)\b|[\d.,/½¼¾⅓⅔⅛]+\s*"# + unit + #"\b))|"# +
        #"(?:take|remove)\h+(?:(?:it|this|the \p{L}+)\h+)?(?:off|from)\h+(?:the )?(?:heat|burner|stove|flame|oven|fridge)|"# +
        resting + "|" +
        #"measure(?: out)?(?=\h+"# + number + #")|(?:bake|broil|cook|reduce|bottle)(?=\h+(?:over|on|in|into|at|it|this|until|gently|for|the mixture|the batch|once|when)\b)|"# +
        #"start with|finish with|put|split|soak|fold|toast|roast|grind|whip|beat|infuse|muddle|layer|assemble(?=\h+[^\n]{1,60},)|squeeze|spread|mash|swirl|blitz|add|combine|whisk|pour|stir|pull|heat|bring|simmer|boil|steep|strain|cool|dissolve|fill|blend|shake|froth|steam|melt|brew|mix|drizzle|garnish|sprinkle|dust|spoon|sift|refrigerate|chill|serve|"# +
        #"(?:warm|filter)(?=\s+(?:[&+]\h+\p{L}+|the|it|this|your|over|into|through|until|before|gently|for|using|up|\d+|(?:"# + spokenCount + #")\h+"# + unit + #")\b)|store(?=\s+(?:in|chilled|covered|cold|refrigerated|for|up to)\b)|"# +
        #"cuela|filtra|espolvorea|revuelve|remueve|exprime|mezcla|añade|sirve|bate|agrega|vierte|calienta|hierve|licúa|m[eé]lang(?:er|ez)|ajout(?:er|ez)|vers(?:er|ez)|serv(?:ir|ez)|chauff(?:er|ez)|batt(?:re|ez)|fouett(?:er|ez)|remu(?:er|ez)|filtr(?:er|ez))\b"#
    private static let listOpening = #"^(?:(?:(?:the|recipe|drink) )?ingr[eé]dients?|ingredientes|what goes in|"# +
        #"(?:you|we)(?:['’]ll| will)? need|(?:(?:here(?: is|['’]s) )?what |things )(?:you|we|i)(?:['’]ll| will)? (?:need|use|used|have))"#
    static let listHeading = listOpening + #"\h*[:?]?$"#
    private static let methodHeading = #"^(?:steps|method|directions|instructions|preparaci[oó]n|pr[eé]paration):?$"#
    private static let introduction = #"(?:(?:(?:here['’]s|this is|here is) )?how (?:to|i|we|you) (?:make|prepare|brew|mix)|(?:let['’]s|to|we|i) (?:make|prepare|brew|mix)|making (?=an? |my |our )|(?:today[, ]+)?(?:we['’]re|i['’]m|we are|i am) (?:making|preparing|brewing|mixing|serving|drinking|sipping)|(?:hoy |ahora )?(?:preparamos|hacemos|(?:voy|vamos) a (?:preparar|hacer))|recipe for|receta de|recette de|(?:drink|recipe|receta|recette)\s*:)"#
    // Match the preparation vocabulary used by Mugshot's drink analysis.
    // Keep this text-only route available inside the share extension.
    static let preparation = #"(?:latte|mocha|cold brew|cappuccino|espresso(?: [\p{L}-]+)?|caf[eé] au lait|coffee|flat white|drip|pour[- ]over|chemex|french press|aeropress|nitro|doppio|ristretto|lungo|tea|chai|matcha|hojicha|hot chocolate|cocoa|americano|macchiato|frappe|smoothie|affogato|cortado|syrup|sauce|foam|lemonade|tonic|concentrate)"#
    // These can also be individual ingredients, serving descriptions or
    // tools. Use only as a provisional heading, never as an ingredient stop.
    static let drinkHeading = #"\b(?:milk|milkshake|shake|shaker|smoothie|slush(?:ie)?|freeze|cooler|refresher|lassi|soda|spritz|fizz|punch|mocktail|juice|cream|fog|dalgona|steamer|chocolate|fr[ií][oa]|helad[oa])$"#
    // Informal plural abbreviations still carry a specific measure.
    // Keep the scale stated by the creator. Never infer single-letter T or C.
    private static let otherUnits = #"(?:cl|dl|mls|gms?|ozs|fluid\h+(?:ounces?|oz)|tsp(?:ns?|s)|tbsp(?:ns?|s)|tbs|tbl(?:s|sp)?|dessertspoons?|(?:tea|table)spoonsful|ltrs?)"#
    private static let unit = "(?:" + otherUnits + #"|ml|millilit(?:er|re)s?|lit(?:er|re)s?|l|fl\.?\s*oz|ounces?|oz|g|grams?|kg|mg|cups?|teaspoons?|tablespoons?|tbsp|tsp|shots?|pumps?|scoops?|(?:tea|table)?spoonfuls?|drops?|parts?|dash(?:es)?|pinch(?:es)?|slices?|sticks?|bags?|sprigs?|tazas?|ramas?|pods?|cubes?|leaves|leaf|cucharadas?|cucharaditas?|gramos?)"#
    private static let smallNumbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
                                       "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    /// A step number can appear as text, digits, or both on the card.
    /// A repeated index and an optional total must agree with the order.
    static func labelsStep(_ text: String, index: Int, total: Int) -> Bool {
        guard index > 0, index <= total, index <= smallNumbers.count, text.utf8.count <= 96 else { return false }
        let word = smallNumbers[index - 1]
        let number = "0?" + String(index)
        let label = "(?:" + word + #"(?:\h+"# + number + ")?|" + number + ")"
        let count = #"(?:\h*(?:/|of)\h*0?"# + String(total) + ")?"
        let normalized = text.replacingOccurrences(of: #"[·•:–—-]"#, with: " ", options: .regularExpression).recipeTrim
        return normalized.recipeContains(#"^step\h+"# + label + count + #"\.?$"#)
    }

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
    // Keep the stated yield as written. A volume next to a yield
    // label describes the finished recipe, not a measured ingredient.
    static let cardYield = servingSize + #"|^(?:makes|yields?)\h*:?\h*(?:a|"# + cardinal + "|" + numericMeasure +
        #")\h*(?:(?:small|large)\h+)?(?:batch(?:es)?|jars?|bottles?|cups?|ml|fl oz|oz|lit(?:er|re)s?)\.?$"#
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
        let mix = #"mix(?=\h+(?:well|until|together|and (?:serve|pour|stir|strain|enjoy))\b)"#
        let method = #"(?m)(?:^|[.!?•])\h*(?:whisk|combine|simmer|stir|blend|"# + mix +
            #"|shake|froth|steep|strain|mezcla|licúa|mélangez)\b"#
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

    // Keep the primary amount on either a card or a compact caption.
    // Only an explicitly approximate, unit-only alternative is redundant.
    // Keep a second named ingredient distinct, even after a comma.
    private static let equivalent = try? NSRegularExpression(
        pattern: #"(?im)(?<![\p{L}\d.,/])(("# + numericMeasure + #"\h*"# + unit + #")\.?\h+[\p{L}][\p{L} '\-’]{1,70}?)\h*[,/(]\h*"# +
            #"(?:about|around|approx(?:imately)?\.?|[~≈])\h*("# + numericMeasure + #"\h*"# + unit +
            #")\.?\)?(?=\h*(?:[•*;\n]|$|\d{1,2}[.)]\h+))"#)

    /// Check raw fields before dropping an approximate alternative from
    /// the displayed list. Never turn a conversion into a second dose.
    static func disputedEquivalent(_ text: String) -> Bool {
        guard let equivalent, text.contains(",") || text.contains("(") || text.contains("/"),
              text.contains(where: \.isNumber) else { return false }
        let hits = equivalent.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard hits.count <= 32 else { return true }
        return hits.contains { hit in
            func measure(_ i: Int) -> RecipePortion? {
                guard let range = Range(hit.range(at: i), in: text), text[range].utf8.count <= 48 else { return nil }
                let dose = listedAmount(String(text[range]) + " ingredient")
                return dose?.name == "ingredient" ? dose : nil
            }
            guard let first = measure(2), let second = measure(3) else { return true }
            return !agrees(first, second, approximate: true)
        }
    }

    // Abbreviation marks between a dose and its ingredient do not
    // end an instruction. Keep terminal punctuation before a new step.
    private static let abbreviatedUnit = try? NSRegularExpression(
        pattern: #"(?i)([\d½¼¾⅓⅔⅛⅜⅝⅞])\h*((?:fl\h+)?oz|tb?sp[ns]?|tbs|tbl(?:s|sp)?|mls?|gms?|g|cl|dl|kg|mg|(?-i:c))\.(?=\h+(?!(?:"# +
            action.dropFirst() + #")|(?:next|then|now|first|finally)\b)\p{L})"#)

    static func measureText(_ text: String) -> String {
        guard text.contains(where: \.isNumber) else { return text }
        var text = text
            // Resolve multiword spoon names before treating a period as
            // the end of an English unit or a small c as a cup.
            .recipeReplacing(#"(?i)\b(?:c\.|cuill[eè]res?)\h+[aà]\h+caf[eé]\b"#, with: "tsp")
            .recipeReplacing(#"(?i)\b(?:c\.|cuill[eè]res?)\h+[aà]\h+soupe\b"#, with: "tbsp")
        if text.contains(",") || text.contains("(") || text.contains("/"), let equivalent {
            text = equivalent.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1")
        }
        guard text.contains("."), let abbreviatedUnit else { return text }
        text = text.replacingOccurrences(of: #"(?i)([\d½¼¾⅓⅔⅛⅜⅝⅞])\h*fl\.\h*oz\b"#,
                                         with: "$1 fl oz", options: .regularExpression)
        return abbreviatedUnit.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "$1 $2")
    }

    // Section boundaries and the individual portions they contain must
    // see the same rows. A dash between numbers still belongs to a range.
    private static let rowBreaks = #"(?<=[.!?])\h+|(?<![\h\d½¼¾⅓⅔⅛⅜⅝⅞])\h+[-–—]\h+|\h*[·∙]\h*(?=[\d½¼¾⅓⅔⅛⅜⅝⅞])|[•*;]"#

    /// Split typography and sentence boundaries before classifying each
    /// phrase. Keep decimal separators, quantities and fractions intact.
    /// Decide the direction of the list once per card. Pairing every
    /// isolated measure with the next line shifts a label-first list by
    /// one. Do not pair across observations, headings or instructions.
    static func labelledCard(_ block: String, adjusted: inout Set<String>) -> String? {
        guard block.utf8.count <= 8192, block.contains("\n"), block.contains(where: \.isNumber) else { return nil }
        let lines = block.recipeTrim.split(maxSplits: 80, omittingEmptySubsequences: false,
                                           whereSeparator: \.isNewline).map { String($0).recipeTrim }
        guard (3...80).contains(lines.count), lines.allSatisfy({ $0.count <= 512 }),
              let first = lines.first, !first.recipeContains(action) else { return nil }
        let measure = numericMeasure + #"\h*"# + unit
        let lone = "^" + measure + #"\.?$"#
        let start = lines[1].recipeContains(listHeading) ? 2 : 1
        let boundary = lines.indices.dropFirst(start).first { i in
            let row = lines[i]
            if row.recipeContains(#"^(?:📍|#|@|(?:location|address|cafe|coffee shop|drink|recipe)\h*:)"#) { return true }
            // A new heading followed by a complete, already labelled
            // ingredient starts its own section. A mere spacing row within
            // a repeating two-line layout does not end the list.
            guard i > start, lines[i - 1].isEmpty, i + 1 < lines.count,
                  !row.isEmpty, !row.recipeContains(lone),
                  let next = title(row, namedServing: true) else { return false }
            return (next.recognized || next.introduced || next.name.recipeContains(drinkHeading)) &&
                !lines[i + 1].recipeContains(lone)
        } ?? lines.endIndex
        let end = lines[start..<boundary].firstIndex { $0.recipeContains(methodHeading) || $0.recipeContains(action) } ?? boundary
        guard start < end else { return nil }
        let fields = lines[start..<end].filter { !$0.isEmpty }
        let isolated = fields.map { $0.recipeContains(lone) }
        let hasLabels = fields.contains { $0.contains("(") || $0.contains("=") || $0.contains(":") || $0.contains(", ") }
        guard isolated.contains(true) || hasLabels else { return nil }

        // A cosmetic heading can be followed by coffee and other edible
        // ingredients. Ignore only that measured section, never a separate
        // drink, location or unrelated mention in another frame.
        if first.recipeContains(#"\b(?:body|foot|lip|facial|face|hair|scalp) (?:scrub|mask|wash|polish)[:.!]?$"#),
           fields.filter({ $0.recipeContains(measure) }).count >= 2 {
            return lines[boundary...].joined(separator: "\n")
        }
        guard let heading = title(first, namedServing: true),
              heading.recognized || heading.introduced || heading.name.recipeContains(drinkHeading),
              !fields.contains(where: { $0.recipeContains(price) || $0.recipeContains(commercial) }) else { return nil }
        func replacingFields(_ rows: [String]) -> String {
            adjusted.insert(heading.name.placeWords)
            var updated = lines
            updated.replaceSubrange(start..<end, with: rows)
            return updated.joined(separator: "\n")
        }

        var pairs: [(label: String, dose: String)] = []
        var retainOriginalOrder = false
        if isolated.contains(true) {
            let doseFirst = isolated[0]
            guard fields.count.isMultiple(of: 2),
                  fields.indices.allSatisfy({ isolated[$0] == ($0.isMultiple(of: 2) == doseFirst) }) else {
                // A partial list and two detached columns give no safe
                // alignment. Preserve labels without guessing a quantity.
                return replacingFields(zip(fields, isolated).compactMap { $1 ? nil : $0 })
            }
            for i in stride(from: 0, to: fields.count, by: 2) {
                pairs.append(doseFirst ? (fields[i + 1], fields[i]) : (fields[i], fields[i + 1]))
            }
            retainOriginalOrder = doseFirst
        } else {
            // Keep decimal commas. Split a comma followed by a space
            // only if every field has an independent name and dose.
            for line in fields {
                for field in line.components(separatedBy: ", ") {
                    guard pairs.count < 32 else { return nil }
                    let text = field.recipeTrim
                    let parts = text.recipeGroups(#"^([\p{L} ’'-]+?)(?:\h*[:=]\h*|\h+|\h*\()("# + measure + #")\)?$"#)
                    guard parts.count == 2, text.contains("(") == text.hasSuffix(")") else { return nil }
                    pairs.append((parts[0].recipeTrim, parts[1]))
                }
            }
            retainOriginalOrder = fields.allSatisfy { !$0.contains("(") && !$0.contains("=") && !$0.contains(", ") }
        }
        guard (2...32).contains(pairs.count) else { return nil }
        let entries = pairs.map { $0.dose + " " + $0.label }
        let excluded = entries.map(RecipePortion.parse).filter {
            invalidQuantity($0) || $0.name.recipeContains(#"\b(?:per serving|net (?:wt|weight)|prizes?)$"#) ||
            ($0.unit.ingredientKey == "mg" && $0.name.ingredientKey == "caffeine")
        }
        // Menus and product panels sometimes have both a beverage title
        // and measurements. Do not let the title claim a later list.
        if excluded.count >= 2, excluded.count * 2 > entries.count {
            return lines[boundary...].joined(separator: "\n")
        }
        guard !retainOriginalOrder else { return nil }
        guard pairs.indices.allSatisfy({ index in
            let name = pairs[index].label
            guard !name.recipeContains(action), !name.recipeContains(listHeading),
                  !name.recipeContains(#"\b(?:serves?|yields?|makes?|per|size|price|total|calories|net|nutrition|about|order)\b"#),
                  let item = portion(entries[index], standalone: false) else { return false }
            return item.amount != nil && !item.unit.isEmpty && item.name.ingredientKey == name.ingredientKey
        }) else {
            return isolated.contains(true) ? replacingFields(pairs.map(\.label)) : nil
        }
        return replacingFields(entries)
    }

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
        let lines = measureText(block)
            // Arrows delimit commands, including several on one line.
            // A symbol between two measurements cannot decide a dose.
            .recipeReplacing(#"(?i)[\u2190-\u21FF\u2794-\u27BF]\uFE0F?\h*(?="# + action.dropFirst() + ")",
                                  with: "\n")
            // In a narrated introduction, the command after the comma is
            // the first step. Keep commas inside ingredients and doses.
            .recipeReplacing("(?im)^(" + introduction + #"\h+[^.,!?\n]{2,90}),\h+(?="# +
                                  action.dropFirst() + ")", with: "$1\n")
            .recipeReplacing(#"(?im)\b((?:^(?:the|recipe|drink)\h+)?ingr[eé]dients?|method|directions|steps|instructions|ingredientes|preparaci[oó]n|pr[eé]paration)\h*:"#,
                                  with: "\n$1:\n")
            .recipeReplacing(#"(?im)^\h*(?:[•*]\h*)?([\p{L}][\p{L} ’'-]{1,65}?)\h*[-–—:•·]\h*([\d,./½¼¾⅓⅔⅛⅜⅝⅞]{1,24}\h*"# + unit + #")\.?\h*$"#,
                                  with: "$2 $1")
            // A title introduces a whole portion, including its ingredient.
            // A bare quantity after the colon measures the label on its left.
            .recipeReplacing(#"(?i)(\b(?:"# + preparation + #"|recipe))\h*:\h*(?=[\d.,/½¼¾⅓⅔⅛⅜⅝⅞\h]{1,24}"# + unit + #"\.?\h+\p{L})"#,
                                  with: "$1\n")
            .recipeReplacing(#"(?i)\h+(?=(?:step\h+)?\d{1,2}[.)]\h+\p{L})"#, with: "\n")
            .recipeReplacing(rowBreaks, with: "\n")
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

    // Trim a short invitation only from a proposed title. Commands
    // in the method stay intact. A different title still stops the join.
    private static func invitationTitle(_ line: String) -> String? {
        let lead = #"^(?:(?:you (?:have|need) to )?(?:make|recreate|prepare|try|enjoy|sip|craving|have|meet) (?:your|this|my|our|the|an?) (?:favou?rite )?|"# +
            #"(?:my|our) favou?rite |(?:i|we) (?:made (?:(?:the|this|my|our) )?|love (?:my|our|this) ))"#
        guard line.count <= 110,
              let name = line.recipeGroups(lead + #"([\p{L}][\p{L}\p{M} &’'-]{1,64})[.!?:]*$"#).first,
              name.split(separator: " ").count >= 2, !name.recipeContains(#"\b(?:own|more|instead|some|extra|another|as|into|over|without)\b"#),
              let heading = title(name, namedServing: false), heading.recognized,
              heading.name.ingredientKey == name.ingredientKey else { return nil }
        return heading.name
    }

    // A method verb can refer to another named preparation. Don't
    // promote it to a title or silently accept it as the pictured drink.
    private static func unlistedPreparation(_ caption: String, draft: RecipeImport) -> Bool {
        let command = #"^(?:pour|serve|blend|brew|mix|shake|stir|add) (?:the|your|our|my|this) "#
        guard let name = String(caption.prefix(110)).recipeGroups(
            command + #"([\p{L}][\p{L}\p{M} ’'-]{2,64})(?=[.!?\n]|$)"#).first,
              name.split(separator: " ").count >= 2, let heading = title(name, namedServing: false),
              heading.recognized, name.placeWords == heading.name.placeWords else { return false }
        let parts = [draft.drink] + draft.selected
        return !parts.contains { part in
            ([part.name] + part.items.map(\.name)).contains {
                $0.placeWords == name.placeWords || $0.placeWords.hasSuffix(" " + name.placeWords)
            }
        }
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

    /// A line break on a single card can hide the distinctive part of
    /// a name. Restore literal words only when a measured portion agrees.
    /// Never assemble a title from separate scenes, speakers or recipes.
    static func readWrappedTitle(in findings: inout SocialFindings, caption: String, evidence: [SocialEvidence]) {
        guard findings.recipes.count == 1, let draft = findings.recipes.first,
              !draft.asComponent, draft.multipleFromPost != true, draft.components.isEmpty,
              draft.drink.name.utf8.count <= 96, !draft.drink.name.isEmpty else { return }
        let body = draft.drink.name.placeWords
        let portions = draft.drink.items.filter {
            $0.amount != nil && !$0.unit.isEmpty && !$0.isMeasuredVessel && !invalidQuantity($0)
        }
        guard portions.count >= 2 else { return }

        func heading(_ text: String) -> String? {
            let rows = text.recipeTrim.split(maxSplits: 2, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            guard rows.count >= 2, rows[0].utf8.count <= 72, rows[1].utf8.count <= 96 else { return nil }
            let base = String(rows[1]).recipeTrim
            guard base.placeWords == body else { return nil }
            let first = String(rows[0]).recipeTrim
            let key = first.placeWords
            guard key.count >= 2, key.split(separator: " ").count <= 3, !(" " + body + " ").contains(" " + key + " "),
                  plausibleName(first), !isInstruction(first), !beginsMeasurement(first),
                  portions.contains(where: { part in
                      let item = part.name.placeWords
                      return item == key || (item.hasPrefix(key + " ") && kitchenIngredient(part.name))
                  }) else { return nil }
            let full = first + " " + base
            guard let joined = title(full, namedServing: false), !joined.introduced,
                  joined.recognized || joined.name.recipeContains(drinkHeading),
                  joined.name.placeWords == full.placeWords else { return nil }
            return joined.name
        }

        let written = heading(caption)
        let firstLine = String(caption.recipeTrim.prefix(while: { !$0.isNewline }))
        if written == nil, firstLine.utf8.count <= 192,
           firstLine.placeWords == body || separateServingTitle(firstLine) != nil || explicitTitle(firstLine) != nil { return }
        var best = written
        for sample in evidence where sample.kind != .speech && sample.channel == nil {
            guard let other = heading(sample.text) else { continue }
            if let best, best.placeWords != other.placeWords {
                findings.recipes[0].warn("Check the drink name. The post shows different titles.")
                return
            }
            if best == nil { best = other }
        }
        if let best {
            findings.recipes[0].drink.name = best
            if draft.warnings.isEmpty {
                findings.recipes[0].warn("Check the drink name against the original title.")
            }
        }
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
            !text.recipeContains(#"\b(?:or|and|with|then|until|into|for|over|while|but|instead|wrong|incorrect|follow|shop|minutes?|seconds?|times|views?|likes?|servings?|recipe|sold)\b"#)
    }

    private static func normalized(_ value: String) -> String {
        switch value.ingredientKey {
        case "tsps", "tspn", "tspns", "teaspoonsful", "teaspoon", "teaspoons", "cucharadita", "cucharaditas": return "tsp"
        case "tbs", "tbl", "tbls", "tblsp", "tbsps", "tbspn", "tbspns", "tablespoonsful", "tablespoon", "tablespoons", "cucharada", "cucharadas": return "tbsp"
        case "ltr", "ltrs", "liter", "liters", "litre", "litres": return "l"
        case "mls", "milliliter", "milliliters", "millilitre", "millilitres": return "ml"
        case "gm", "gms", "gram", "grams", "gramo", "gramos": return "g"
        case "fluid oz", "fluid ounce", "fluid ounces", "fl oz", "fl. oz", "floz": return "fl oz"
        case "ozs", "ounce", "ounces": return "oz"
        case "taza", "tazas": return "cup"
        case "rama", "ramas", "sticks": return "stick"
        case "leaves": return "leaf"
        case "slices", "cubes", "pods", "bags", "sprigs": return String(value.ingredientKey.dropLast())
        case "shots", "cups", "drops", "scoops", "pumps": return String(value.ingredientKey.dropLast())
        default: return value.ingredientKey
        }
    }

    private static func targets(_ name: String, in titles: [String], collection: String?, allowSuffix: Bool = true) -> [Int] {
        let label = name.replacingOccurrences(of: #"(?i)^(?:our|my|an?|the|that|this) "#,
                                              with: "", options: .regularExpression)
        let key = label.ingredientKey
        let exact = titles.indices.filter { titles[$0] == key }
        // A collection may print the type only on the cover. Accept
        // the complete card label plus that type, never a partial label.
        if exact.isEmpty, let collection {
            let full = (label + " " + collection).ingredientKey
            let cards = titles.indices.filter { titles[$0] == full }
            if !cards.isEmpty { return cards }
        }
        return exact.isEmpty && allowSuffix ? titles.indices.filter { titles[$0].hasSuffix(" " + key) } : exact
    }

    // The same dose can appear on a card and in speech. Strip serving
    // and time phrases identically before comparing or adding the object.
    // A named preparation or different batch must retain its own scope.
    private static let servingSuffix = #"(?i)(?:\h+(?:(?:per|for|in|into)\h+(?:(?:my|our|your|the|a|this|each|one)\h+)?(?:cup|glass|mug|serving|drink|mine)|(?:in|into|for) (?:my|our|your|this) (?:tea|coffee|latte|mocha|smoothie)|from (?:my|our|the) (?:fridge|freezer|refrigerator)|today|this time|here)\b){1,2}[.!?]*$"#

    private static let batchSuffix = #"(?i)\h+(?:per|for|in)\h+(?:(?:my|our|the|a|this|each|one)\h+)?batch[.!?]*$"#

    /// Strip only grammatical framing around a measurement. Restrict
    /// this to comparisons with an existing ingredient, so a stray number
    /// in narration can never introduce a serving or fill a missing dose.
    private static func measurement(_ line: String, for titles: [String], collection: String? = nil) -> (text: String, targets: [Int]) {
        guard line.recipeContains(number) else { return (line, []) }
        let field = line.replacingOccurrences(of: #"(?i)^correction\h*:\h*|\h+instead(?:\h+of\b.*|[.!?]*$)"#,
                                              with: "", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)^(?:(?:i|we|you)\h+(?:actually\h+)?)?(?:use|used|using|need|needed|(?:[\p{L}]+\h+){0,5}(?:shows?|showing|lists?|listing))\h+(?:(?:just|only|exactly)\h+)?(?="# + number + ")",
                with: "", options: .regularExpression)
            .replacingOccurrences(of: servingSuffix, with: "", options: .regularExpression)
            .replacingOccurrences(of: batchSuffix, with: "", options: .regularExpression)
        let directed = field.recipeGroups(#"^(.+?)\h+(?:in|into|for)\h+([\p{L}\p{M} &’'-]{2,75})[.!?]*$"#)
        if directed.count == 2 {
            let matches = targets(directed[1], in: titles, collection: collection)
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
    private static let servingLead = #"(?:mine|ours|it|this(?: one)?|(?:my|our|the|this) (?:version|recipe|drink|serving))\h+(?:takes|calls for|needs|uses|is made with|starts with)|"# +
        #"(?:(?:here|first|usually|today),?\h+)?(?:i|we|you)(?:(?:['’]ll| will) use|['’](?:m|re) (?:adding|using)|\h+(?:used|like to use|am adding|are adding))|"# +
        #"(?:what (?:i|we|you) use is|(?:my|our|this) (?:drink|recipe|version) contains|(?:my|our) cup needs|for my version,?|"# +
        #"(?:i|we) (?:make (?:mine|ours|this) with|go with)|(?:i['’]m|we['’]re) starting with)"#
    private static let leadIn = #"(?i)^(?:(?:for (?:a|one|this|each|the) (?:drink|cup|glass|serving|one)|for mine|in (?:a|the|my|your) (?:(?:little|small|large|tall) )?(?:cup|jug|bowl|glass|jar|mug|blender)),?\h+)?"# +
        #"(?:(?:(?:all )?(?:i|we|you)\h+(?:started with|use|need|have|want|like|(?:am |are )?using|made (?:this|it) with|(?:nearly )?forgot to mention)|there(?:['’]s| is| are)|"# +
        #"(?:i|we|you)(?:['’]ll| will) need|i['’]m using|(?:i|we|you)['’]ve (?:got|chilled|brewed|prepared)|"# +
        #"(?:my )?recipe(?: card)? (?:reads|says|lists|is)|it['’]s|use|using|gather|then|and|next|first,?|"# +
        #"(?:(?:first|then|next|now|finally|on top of (?:the )?ice),?\h+)(?:(?:i|we|you)\h+)?use|"# +
        #"for (?:this|(?:my|our|this|the) (?:base|drink|serving)(?: today)?),?|(?:this|it) is made from|"# +
        #"make (?:the|this|your) (?:drink|serving) by (?:mixing|combining|adding|blending)|"# + servingLead +
        #")(?: is| the)?\h+)?(?="# + number + #"|(?:about|approximately|roughly|exactly|precisely|just|only|a)\b)"#
    private static let mixedFraction = #"(?i)\b(\d{1,5}|"# + cardinal +
        #")\h+(?:and|y|et)\h+(\d{1,5}/\d{1,5}|[½¼¾⅓⅔⅛⅜⅝⅞]|(?:a |one )?(?:half|quarter))(?=\h*"# + unit + #"\b)"#
    private static let boundary: String = {
        let join = #"(?i)(?<!hundred)(?<!just)(?<!little)(?:\s+(?:and(?: then)?|along with|followed by|with|plus|in|into|on|onto|over|con|y)|[,&](?:\s+(?:and(?: then)?|then|followed by|along with))?)\s+"#
        let command = "(?:" + action.dropFirst() + #"\s+(?:(?:in|with|over|into|on|onto)\s+)?)?"#
        // A spoken fraction can also be part of an ingredient name.
        let fraction = #"(?!half\b(?!\h+(?:(?:of )?an?\h+)?"# + unit + #"\b))"#
        return "(?:" + join + command + #"|\h*\+\h*)"# + fraction +
            "(?=" + number + "|" + informal + "|" + approximate + #"|(?:just|only|precisely|exactly|a couple)\b)"#
    }()

    private static let vessel = #"(?:cups?|glass(?:es)?|mugs?|jars?|bowls?|blenders?|kettles?|pots?|pans?|saucepans?|pitchers?|decanters?|tumblers?|shakers?|bottles?|highballs?|jugs?|flasks?|carafes?)"#
    static let tool = #"(?:blenders?|frothers?|mixers?|whisks?|grinders?|kettles?|shakers?|steamers?|strainers?|sieves?|wands?|scales?|thermometers?)"#

    /// Parse just the object of a measure. Timers, equipment and the
    /// destination of a pour stay in the original instruction. All measured
    /// targets have already been split off as separate fields at this point.
    private static func measurementField(_ phrase: String, isAction: Bool) -> String {
        var field = phrase.recipeReplacing(servingSuffix, with: "")
            .recipeReplacing(batchSuffix, with: "")
            .recipeReplacing(
                #"(?i),?\h+(?:to taste|last|overnight|in there|here$|on top|(?:in|into|to) it|depend(?:s|ing) on|(?:in|into|to|around)\h+(?:an? |your |the )?(?:[\p{L}-]+\h+){0,2}"# +
                    vessel + #"|(?:and|then)\s+(?:"# + action.dropFirst() + #"|you['’]re done))\b.*$"#,
                with: "")
            .recipeReplacing(#"^,(?!\d)\h*|[, ]+$"#, with: "")
        if field.localizedCaseInsensitiveContains(" per ") {
            field = field.replacingOccurrences(of: "(?i)(" + preparationType + #")\h+per\h+(?:cup|serving|drink|glass|mug)$"#,
                                               with: "$1", options: .regularExpression)
        }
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

    // These describe how the creator portioned an ingredient. Their
    // capacity is unknown, so retain the entire measure for review.
    private static let informalUnit = #"(?:spoons?|caps?|capfuls?|vials?|sachets?|lumps?|splashes|squirts?|dollops?|handfuls?|squeezes?|smidg(?:e|en)s?)"#
    private static let sizeWord = #"(?:(?:slightly )?(?:heaped|heaping|rounded)|level|flat|packed|scant|generous|good|large|small|mini|big|long)"#
    private static let approximate = #"(?:about|around|roughly|approximately|almost|nearly|at least|up to|(?:just|a little) (?:under|over)|a little (?:less|more) than)"#
    private static let doseWord = #"\b(?:"# + sizeWord + "|" + approximate + "|" + informalUnit + #"|a couple|or|to)\b"#

    /// Keep the stated count with an exact, qualified unit. An estimate,
    /// alternative or nonstandard scoop stays literal, including its size.
    private static func describedMeasure(_ field: String, isAction: Bool) -> RecipePortion? {
        guard field.count <= 156, field.recipeContains(doseWord) else { return nil }
        let parts = field.recipeGroups(#"^((.{1,70})(?<!\p{L})("# + unit + "|" + informalUnit + #"))\h+(?:of\h+)?(.+)$"#)
        guard parts.count == 4 else { return nil }
        let name = measurementField(parts[3], isAction: isAction)
        guard plausibleName(name),
              !name.recipeContains(#"\b(?:"# + vessel + "|" + tool + #"|capacity|size|serving|container|cart|basket)\b"#)
        else { return nil }
        let unitName = parts[2]
        let raw = parts[1].recipeTrim
        let count = "(?:" + numericMeasure + "|" + spokenCount + #")(?:\h+and\h+(?:a |one )?(?:half|quarter))?"#
        let form = raw.recipeGroups("^(" + approximate + #"\h+)?("# + count + #"|a couple of)(?:\h+("# + sizeWord + "))?$")
        if form.count == 3 {
            if unitName.recipeContains("^" + informalUnit + "$"), form[1].lowercased() != "a" {
                return RecipePortion(name: name, unit: parts[0])
            }
            guard !form[0].isEmpty || !form[2].isEmpty || form[1].recipeContains("^a couple of$") else { return nil }
            let standard = (form[1] + " " + unitName + " " + name)
                .replacingOccurrences(of: mixedFraction, with: "$1 $2", options: .regularExpression)
            let base = portion(standard, standalone: false)
            guard base != nil || unitName.recipeContains("^spoons?$") || form[1].recipeContains("^a couple of$") else { return nil }
            if form[0].isEmpty, form[2].recipeContains("^(?:level|flat)$"), var item = base, item.amount != nil {
                item.unit = form[2] + " " + unitName
                return item
            }
        } else {
            let choice = "^(?:" + approximate + #"\h+)?"# + count + #"(?:\h+(?:"# + sizeWord + #"\h+)?"# + unit + #")?(?:\h+(?:to|or)\h+|\h*[-–—]\h*)"# +
                count + #"(?:\h+"# + sizeWord + ")?$"
            guard raw.recipeContains(choice) else { return nil }
        }
        return RecipePortion(name: name, unit: parts[0])
    }

    // The count belongs to the named coffee. A double boiler, a serving
    // size and a suggestion to double a batch cannot name a shot.
    private static let shotWords = try? NSRegularExpression(
        pattern: #"(?i)\b(?:single|double|triple|quad(?:ruple)?|shots?|doppio|twice)\b"#)
    private static let coffeeShots = try? NSRegularExpression(
        pattern: #"(?i)\b(?:(?:an?|one|the)\h+)?(?:(?:fresh|freshly (?:pulled|brewed))\h+)?"# +
            #"(?:(single|double|triple|quad(?:ruple)?)[-‐‑\h]+(?:shot(?:\h+of)?[-‐‑\h]+)?"# +
            #"((?:(?:decaf|decaffeinated|blonde)\h+)?(?:espresso|ristretto|lungo))(?:[-‐‑\h]+shots?)?|"# +
            #"(one|two|three|four|a|[1-4])\h+((?:(?:decaf|decaffeinated|blonde)\h+)?espresso)\h+shots?)\b"#)
    private static func mentionsShots(_ text: String) -> Bool {
        shotWords?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Convert only the local measure parser's copy. The complete direction
    /// still carries the creator's words, punctuation, and order of operations.
    private static func countedShots(_ words: String) -> String {
        guard words.count <= 512, let coffeeShots, mentionsShots(words), !ambiguousShot(words) else { return words }
        let matches = coffeeShots.matches(in: words, range: NSRange(words.startIndex..., in: words))
        guard matches.count == 1, let match = matches.first, let range = Range(match.range, in: words) else { return words }
        let index = match.range(at: 1).location == NSNotFound ? 3 : 1
        let before = String(words[..<range.lowerBound]), after = String(words[range.upperBound...])
        guard before.isEmpty || before.recipeContains(#"(?:[,;+&]|\b(?:add|brew|pull|pour|and|plus|with|into|in|over|to))\h*$"#),
              after.isEmpty || after.recipeContains(#"^(?:[,.!]| +(?:and|then|plus|with|into|in|over|to|for|until|slowly|gently|immediately)\b)"#),
              let quantity = Range(match.range(at: index), in: words),
              let name = Range(match.range(at: index + 1), in: words) else { return words }
        let count: Int
        switch words[quantity].lowercased() {
        case "single", "a", "one", "1": count = 1
        case "double", "two", "2": count = 2
        case "triple", "three", "3": count = 3
        case "quad", "quadruple", "four", "4": count = 4
        default: return words
        }
        let lead = before.recipeContains(#"^(?:it|the drink|the remainder)\h+with\h+$"#) ? "" : before
        let tail = after.recipeContains(#"^\h+to (?:the |your )?(?:milk|coffee|drink|mixture)$"#) ? "" : after
        return lead + "\(count) " + (count == 1 ? "shot " : "shots ") + words[name] + tail
    }

    private static let shotWarning = "Check the measurements in the directions."

    private static func ambiguousShot(_ words: String) -> Bool {
        words.recipeContains(#"\b(?:or|instead|if|either|optional|other|another|without|except|batch|each|apiece|per shot|total|skip|unless|"# +
            #"(?:her|his|their) (?:glass|drink|order)|for (?!\d|(?:one|two|three|four|five|ten|twenty|thirty) (?:minute|second)))\b"#)
    }

    /// A complete-looking list cannot vouch for a disputed count, an
    /// unassigned shot or a multiplier in a later cue. Check the full
    /// source, even when a different parser supplied the visible method.
    private static func uncheckedShot(_ text: String, in items: [RecipePortion]) -> Bool {
        guard mentionsShots(text) else { return false }
        let lines = text.replacingOccurrences(of: rowBreaks, with: "\n", options: .regularExpression)
        for raw in lines.split(whereSeparator: \.isNewline) {
            let line = String(raw).recipeTrim
            guard mentionsShots(line) else { continue }
            if line.recipeContains(#"^(?:(?:now|then|next) )?(?:(?:double|triple|quadruple) (?:it|that|the|my|our|your)\b|"# +
                #"make (?:it|that) a (?:double|triple|quad)\b|(?:add|use) twice (?:as much|the)\b)"#) { return true }
            let direction = isInstruction(line)
            guard direction || line.recipeContains(#"^(?:(?:i|we|you) )?(?:take|use|extract|make|finish the drink with)\b"#),
                  line.recipeContains(#"\b(?:shots?|espresso|lungo|ristretto|doppio|(?:double|single|triple|quad(?:ruple)?)(?=[.!]?$| (?:portion|scoop|pump|dose|measure|ice cube)))\b"#)
            else { continue }
            // A machine or glass can follow a real shot in the same
            // direction. Ignore the equipment label only on its own.
            if line.recipeContains(#"\b(?:shot glass(?:es)?|espresso (?:machines?|makers?|cups?|glasses?|grinders?|beans?|grounds?|baskets?|filters?)|double (?:boiler|cream))\b"#),
               !line.recipeContains(#"\b(?:shots?|espresso|lungo|ristretto) (?:and|with|using|in|into|from)\b"#) { continue }
            // A new shorthand reading can be the only thing making a
            // sparse list eligible. Keep that new draft private for review.
            if items.lazy.filter({ $0.amount != nil && normalized($0.unit) != "shot" }).prefix(2).count < 2,
               coffeeShots?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil,
               !line.recipeContains(#"\bdouble (?:shot of )?espresso(?:[.!]?$| (?:over|into|and|then)\b)"#) { return true }
            if line.count > 512 || ambiguousShot(line) || line.recipeContains(#"\b(?:wrong|incorrect)\b"#) { return true }
            let shots = quantities(line, isAction: direction).filter { normalized($0.unit) == "shot" && $0.amount != nil }
            if shots.isEmpty || shots.contains(where: { missingDose($0, in: items, instruction: true) }) { return true }
        }
        return text.recipeContains(#"\bwrong (?:drink|glass|dose|quantity|amount)\b"#)
    }

    private static func quantities(_ input: String, isAction: Bool, unmeasured: (String) -> Void = { _ in },
                                   unresolved: () -> Void = {}) -> [RecipePortion] {
        let command = isAction && !input.recipeContains(action) ? introductoryDirection(input) : nil
        var words = (command ?? input).replacingOccurrences(of: #"[.!?]+$"#, with: "", options: .regularExpression)
        guard words.recipeContains(number) || words.recipeContains(#"\ba (?:couple|level|flat|heaping|heaped|rounded|scant)\b"#) ||
                (isAction && mentionsShots(words)) else {
            return isAction ? [] : portion(words, standalone: true).map { [$0] } ?? []
        }
        let prefix = isAction ? "(?i)" + action + #"(?:\s+(?:in|with|over|into|on|onto|together)\b)?\s*"# : leadIn
        // A pour *from* a batch can belong to this serving. Exclude
        // instructions *for* an earlier one. Compare a local copy
        // so the stated origin stays in the original direction.
        let scope = words.replacingOccurrences(of: #"(?i)\bfrom (?:the|my|our) previous batch\b"#, with: "", options: .regularExpression)
        guard !scope.recipeContains(#"\b(?:other|different|second|previous)\h+(?:drink|recipe|batch|serving)\b|"# +
                                    #"\b(?:cart|basket|capacity|nutrition facts|savings|(?:my|your|each) order|off each)\b"#)
        else { return [] }
        let exact = #"(?i)^(?:exactly|precisely|only|just|the)\h+(?="# + number + #")"#
        words = words.recipeReplacing(prefix, with: "")
            .recipeReplacing(exact, with: "")
        if isAction, mentionsShots(words) {
            if words.recipeContains(#"\b(?:shots?|espresso|ristretto|lungo)\b"#) {
                let serving = words.replacingOccurrences(of: #"(?i)(?:,\h*|\h*\()(?:about\h+)?"# + measurePattern +
                    #"(?:\h+(?:each|apiece|per shot|in total|total))?\)?$"#, with: "", options: .regularExpression)
                if serving != words { words = serving; unresolved() }
            }
            let expanded = countedShots(words)
            // A count beside another kitchen dose needs review. A timer
            // in the same direction does not supply a second measure.
            if expanded != words, words.recipeContains(#"\b(?:double|triple|quad(?:ruple)?)\b"#),
               words.recipeContains(#"\b(?:one|1)\h+(?:double|triple|quad(?:ruple)?)\b"#) ||
                measureStarts?.firstMatch(in: words, range: NSRange(words.startIndex..., in: words)) != nil {
                unresolved()
            }
            words = expanded
        }
        if input.localizedCaseInsensitiveContains("dissolv"), isAction || input.recipeContains(#"^(?:(?:i|we) )?use\b"#) {
            words = words.replacingOccurrences(of: #"(?i),?\h+dissolved(?=\h+(?:in|into)\h+)"#, with: "", options: .regularExpression)
            let pair = words.recipeGroups(#"^(.+?)\h+(?:in|into)\h+(?:the\h+)?(.+)$"#)
            if pair.count == 2 {
                let first = portion(pair[0], standalone: false), second = portion(pair[1], standalone: false)
                if let first, first.amount != nil, kitchenIngredient(first.name), second == nil {
                    let name = pair[1].replacingOccurrences(of: "(?i)^" + informal + #"\h+"#, with: "", options: .regularExpression)
                    if kitchenIngredient(name) { unmeasured(name); return [first] }
                }
                if let second, second.amount != nil, kitchenIngredient(second.name), first == nil, kitchenIngredient(pair[0]) {
                    unmeasured(pair[0])
                    return [second]
                }
            }
        }
        if let item = describedMeasure(words, isAction: isAction) { return [item] }
        if words.contains("+") || words.contains("(") {
            let pair = words.recipeGroups("^(" + numericMeasure + #"\h*"# + unit +
                #"\h*(?:\+\h*"# + numericMeasure + #"\h*"# + unit +
                #"|\((?:adjust\h+)?to taste\)))\h+(.+)$"#)
            if pair.count == 2, plausibleName(pair[1]) {
                return [RecipePortion(name: pair[1], unit: pair[0])]
            }
        }
        // Keep the integer and fraction together before separating doses.
        let clauses = words.recipeReplacing(mixedFraction, with: "$1 $2")
            .recipeReplacing(boundary, with: "\n")
            .split(whereSeparator: \.isNewline)
        // A second dose does not by itself establish a recipe. A
        // co-ordinated kitchen list can start with an unmeasured item.
        // Keep a disavowal, label or unknown sentence out of the list.
        if !isAction, clauses.count > 1, let lead = clauses.first.map(String.init),
           !lead.recipeContains("^(?:" + number + "|" + approximate + #"|a couple\b)"#),
           !isIngredientLabel(lead) {
            let object = lead.replacingOccurrences(of: "(?i)^" + informal + #"\h+"#, with: "", options: .regularExpression)
            if lead == object || !isIngredientLabel(object) {
                // A discarded positive measure must not make an
                // incomplete procedure eligible for one-tap confirmation.
                if clauses.dropFirst().contains(where: {
                    guard let item = portion(String($0).recipeTrim, standalone: false) else { return false }
                    return item.amount != nil && !item.unit.isEmpty && kitchenIngredient(item.name)
                }) { unresolved() }
                return []
            }
        }
        return clauses
            .flatMap { phrase -> [RecipePortion] in
                let text = String(phrase).recipeTrim.replacingOccurrences(of: exact, with: "", options: .regularExpression)
                // A spoken list can put an indefinite addition between two
                // doses. Keep it on the same deduplicating path as a
                // separate cue, without borrowing either neighbor's unit.
                if !isAction, clauses.count > 1, let name = text.recipeGroups(#"^some\h+(.+)$"#).first,
                   let label = namedIngredient(name) {
                    unmeasured(label)
                    return []
                }
                if text != words, let item = describedMeasure(text, isAction: isAction) { return [item] }
                // A comma or plus can separate a bare ingredient before
                // the next measure. Keep that label on the same review
                // path as a separate unmeasured row. Never lend it a dose.
                // After an earlier object, a later comma can describe
                // serving order (layer tea, the measured milk, syrup).
                // The named objects may already be prepared mixtures.
                if text.contains(", ") || text.contains("+"), !isAction || beginsMeasurement(words) {
                    let fields = text.recipeReplacing(#",\h+|\h*\+\h*"#, with: "\n").components(separatedBy: "\n")
                    if (2...4).contains(fields.count), let item = portion(fields[0], standalone: false),
                       statedMeasure(item),
                       fields.dropFirst().allSatisfy({ label in
                           isIngredientLabel(label) && ingredientIdentity(label) != ingredientIdentity(item.name) &&
                               !label.recipeContains(#"\b(?:skip|omit|minus|excluding|except|avoid|never)\b"#)
                       }) {
                        if kitchenIngredient(item.name) {
                            fields.dropFirst().forEach(unmeasured)
                            return [item]
                        }
                        // A skipped mixed row still prevents confirmation.
                        unresolved()
                    }
                }
                let field = measurementField(text, isAction: isAction)
                if field.recipeContains("^(?:" + approximate + #")\h+[\d.,/]+\h*"# + unit + #"$|\b(?:in|for) an? (?:hour|minute|second)s?$"#) { return [] }
                if field != text, let item = describedMeasure(field, isAction: isAction) { return [item] }
                // Both sides need a full dose and an ingredient. This
                // keeps ranges, unit equivalents and reduction targets
                // distinct from adding one measured liquid to another.
                let additive = isAction && field.contains(" to ") && input.recipeContains(#"\b(?:add|pour)\b"#)
                if field.contains(" / ") || additive {
                    let sides = field.components(separatedBy: additive ? " to " : " / ")
                    let items = sides.compactMap { portion($0.recipeTrim, standalone: !isAction) }
                    if items.count == sides.count && items.allSatisfy({ $0.amount != nil }) { return items }
                    // Don't let the compact-list fallback absorb the join
                    // into a rejected noun. A bare number can be a range.
                    if additive, sides.count == 2, sides.allSatisfy(beginsMeasurement) { return items }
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
                if let item = portion(field, standalone: !isAction) { return [item] }
                if isAction, field.recipeContains(number), field.recipeContains(#"\b(?:"# + unit + #"|spoons?)\h+\p{L}"#),
                   !field.recipeContains(#"\b(?:"# + vessel + "|" + tool + #"|capacity|size|serving|container)\b"#) {
                    unresolved()
                }
                return []
            }
    }

    // Vision sometimes drops the space in a mixed fraction. Only hold
    // a multi-digit improper fraction if splitting its numerator could
    // yield a whole number and a nonzero proper fraction.
    static func mayBeMixedFraction(_ dose: String) -> Bool {
        guard dose.contains("/") else { return false }
        let parts = dose.recipeGroups(#"^(\d{2,4})/(\d{1,3})"#)
        guard parts.count == 2, let numerator = Int(parts[0]),
              let denominator = Int(parts[1]), numerator > denominator else { return false }
        return parts[0].indices.dropFirst().contains { index in
            guard let remainder = Int(parts[0][index...]) else { return false }
            return remainder > 0 && remainder < denominator
        }
    }

    static func heldVisualAmount(_ line: String) -> RecipePortion? {
        guard line.contains(" [?] "), line.utf8.count <= 512 else { return nil }
        let pair = line.recipeGroups(#"^([0-9]{1,4}) \[\?\] (.+)$"#)
        guard pair.count == 2, let amount = Double(pair[0]), amount > 0,
              plausibleName(pair[1]), !isInstruction(pair[1]) else { return nil }
        return RecipePortion(name: pair[1], amount: amount)
    }

    /// Detached, inline and reversed columns can all lose the space.
    /// Keep the unit and label as an unresolved row. A typed fraction
    /// or a subtitle has no such OCR ambiguity.
    static func visualFractions(_ block: SocialEvidence, unresolved: inout Bool) -> String {
        guard block.kind != .speech, (block.text.contains(" | ") && block.text.contains("?")) ||
            (block.text.contains("/") && block.text.recipeContains(#"\d{2}/\d"#))
        else { return block.text }
        let dose = #"(\d{2,4}/[1-9]\d{0,2})\h*("# + unit + #")\.?"#
        let rows = block.text.components(separatedBy: "\n")
        let marked = rows.map { $0.utf8.count <= 512 ? $0.recipeTrim.recipeGroups(#"^(.+) \| (.+) \?$"#) : [] }
        let local = SocialMeasuredRecipe.localizedVisualAmounts(in: zip(rows, marked).map { $1.last ?? $0 })
        return rows.enumerated().map { index, raw in
            guard raw.utf8.count <= 512 else { return raw }
            let line = raw.recipeTrim
            if line.contains(" | "), line.contains("?") {
                // A disputed reading can preserve the printed dose for
                // review. Never supply the alternate value.
                let value = #"(?:[0-9]{1,4}(?:[.,][0-9]{1,3})?|(?:[0-9]{1,4}\h+)?[0-9]{1,4}/[1-9][0-9]{0,2}|\d?\h*[½¼¾⅓⅔⅛⅜⅝⅞])"#
                let printed = line.recipeGroups(#"^(.+) \| ("# + value + #")\h*("# + unit + #"\.?) \?$"#)
                if printed.count == 3, plausibleName(printed[0]), !isInstruction(printed[0]) {
                    unresolved = true
                    if mayBeMixedFraction(printed[1]) || hasAmbiguousScale(printed[1]) {
                        return "?" + printed[2] + " " + printed[0]
                    }
                    return printed[1] + " " + printed[2] + " " + printed[0]
                }
                if local.contains(index), marked[index].count == 2, plausibleName(marked[index][0]),
                   !isInstruction(marked[index][0]), !mayBeMixedFraction(marked[index][1]) {
                    unresolved = true
                    return marked[index][1] + " " + marked[index][0]
                }
                let pair = line.recipeGroups(#"^(.+) \| ([0-9]{1,4} \?|\? "# + unit + #"\.?)$"#)
                guard pair.count == 2, plausibleName(pair[0]), !isInstruction(pair[0]) else { return raw }
                unresolved = true
                if pair[1].hasPrefix("? ") { return "?" + pair[1].dropFirst(2) + " " + pair[0] }
                // Keep the question mark away from a word boundary so
                // the sentence reader cannot split this row in two.
                return pair[1].dropLast(2) + " [?] " + pair[0]
            }
            guard raw.contains("/") else { return raw }
            var match = line.recipeGroups("^" + dose + #"\h+(?:of\h+)?(.+)$"#)
            if match.isEmpty {
                let reversed = line.recipeGroups(#"^(.+?)\h*[|:·–—-]\h*"# + dose + "$")
                if reversed.count == 3 { match = [reversed[1], reversed[2], reversed[0]] }
            }
            guard match.count == 3, mayBeMixedFraction(match[0]), plausibleName(match[2]),
                  !isInstruction(match[2]) else { return raw }
            unresolved = true
            return "?" + match[1] + " " + match[2]
        }.joined(separator: "\n")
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
        var item = RecipePortion.parse(row)
        guard item.amount != nil else { return nil }
        if item.unit.isEmpty {
            let dose = item.name.recipeGroups("^(" + otherUnits + #")\.?\h+(?:of\h+)?(.+)$"#)
            if dose.count == 2 {
                item.unit = normalized(dose[0])
                item.name = dose[1]
            }
        }
        return item
    }

    /// Measured nouns need no ingredient dictionary. Keep a bare noun or
    /// imprecise kitchen measure only on a standalone ingredient row.
    private static func portion(_ value: String, standalone: Bool) -> RecipePortion? {
        if value.recipeContains(#"^(?:an? )?double (?:shot of )?espresso$"#) {
            return RecipePortion(name: "espresso", amount: 2, unit: "shots")
        }
        if standalone {
            if let item = informalPortion(value) { return item }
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

        row = row.recipeReplacing(#"(?i)^([\p{L}][\p{L} ’'-]{1,65}?)\s+([\d,./½¼¾⅓⅔⅛]+\s*"# + unit + #")$"#,
                                       with: "$2 $1")
            .recipeReplacing("(?i)(" + unit + #")\s+de\s+"#, with: "$1 ")
        guard var item = listedAmount(row) else { return nil }
        if item.amount == nil { return item }
        if item.unit.isEmpty, let local = item.name.recipeGroups(
            #"^((?:tea|table)?spoonfuls?|tazas?|cucharadas?|cucharaditas?|ramas?|gramos?)\s+"#).first {
            item.name = String(item.name.dropFirst(local.count)).recipeTrim
                .replacingOccurrences(of: #"(?i)^of\h+"#, with: "", options: .regularExpression)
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

    /// A civic number can lead or follow a street. Isolate the address
    /// before a recommendation so its wording never becomes an ingredient.
    static func streetRow(_ line: String) -> Bool {
        guard line.utf8.count <= 512, !line.hasRecipeAction else { return false }
        let item = RecipePortion.parse(line)
        if !item.unit.isEmpty { return letteredStreet(item) }
        let head = line.recipeGroups(#"^(.{1,76}?)[\h\p{Pd}.,|•·]+(?:try|order|serves?|recommend)\b"#).first
        if let head, head.recipeContains(#"^(?:\d{1,5}\h+[\p{L} ]+|[\p{L} ]+\h+\d{1,5})$"#),
           head.contains(where: \.isUppercase), !isIngredientLabel(RecipePortion.parse(head).name) { return true }
        if head == nil, item.amount != nil, item.name.recipeContains(#"\b"# + unit + #"$"#) ||
            (item.name.split(separator: " ").count <= 3 && isIngredientLabel(item.name)) { return false }
        if SocialCafeTag.containsStreet(line) { return true }
        let words = line.split(whereSeparator: \.isWhitespace)
        if words.count > 3, SocialCafeTag.containsStreet(words.prefix(3).joined(separator: " ")) { return true }
        var fields = line.components(separatedBy: ",").map(\.recipeTrim)
        return fields.count >= 2 && SocialCafeTag.takeStreet(from: &fields) != nil
    }

    // A road letter can look like a unit. Check the street type immediately
    // after it so a measured product named for its street stays intact.
    private static func letteredStreet(_ item: RecipePortion) -> Bool {
        guard item.amount != nil, item.unit.count == 1, item.unit == item.unit.uppercased(),
              let first = item.name.split(separator: " ").first,
              SocialCafeTag.containsStreet(item.quantity + " " + first) else { return false }
        return item.name.recipeContains(#"\b(?:try|order|serves?|recommend)\b"#) || !isIngredientLabel(item.name)
    }

    private static func invalidQuantity(_ item: RecipePortion) -> Bool {
        if letteredStreet(item) { return true }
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

    static let preparationType = #"\b(?:syrup|cordial|sauce|foam|paste|concentrate|cream|puree|topping|spice mix)\b"#

    private static let preparationWarning = "Check the separate preparation and its serving before saving."

    // Keep both literal and grammatical references. A serving can say
    // "my homemade …" while the heading names just the preparation.
    private static let referencePrefix = #"(?i)^(?:(?:the|this|that|my|our|your)\h+)?(?:home[- ]?made\h+)?"#

    // A time can follow the name in a measured pour. A different
    // person or supplier is not a reference to this preparation.
    private static let referenceTail = #" (?:from (?:yesterday|(?:the|our|my) (?:previous |earlier )?batch)|(?:(?:that )?(?:i|we) )?made (?:in advance|ahead|earlier|yesterday|last night))$"#

    private static func preparationReference(_ key: String) -> String? {
        guard key.count <= 100, key.contains(" ") else { return nil }
        let name = key.replacingOccurrences(of: referenceTail, with: "", options: .regularExpression)
        return name != key && name.contains(" ") ? name : nil
    }

    /// Separate accounts may name another portion, a replacement
    /// or a retracted instruction. They cannot expand the first drink.
    private static func differentServing(_ caption: String, _ evidence: [SocialEvidence]) -> Bool {
        let text = ([caption] + evidence.map(\.text)).joined(separator: " ")
        return text.recipeContains(#"\b(?:not|never|no|(?:don|didn|won|isn)['’]t|without|avoid|omit\w*|skip\w*|leav\w* out|left out|"# +
            #"remov\w*|discard\w*|ignore|forgot|instead|substitut\w*|replac\w*|swap\w*|correction|corrected|wrong|meant|actually|"# +
            #"rather than|alternative|different|another|variation|separate|other|version|optional|only for|for (?:his|her|their|someone)|"# +
            #"(?:his|her|their|\p{L}+['’]s) (?:glass|cup|drink|order)|for (?:a|my|our) (?:friend|guest|sister|brother|partner|neighbor|roommate))\b"#)
    }

    private static func references(_ item: RecipePortion) -> [String] {
        guard item.amount != nil, !item.unit.isEmpty else { return [] }
        let key = item.name.placeWords
        let label = key.replacingOccurrences(of: referencePrefix, with: "", options: .regularExpression)
        var names = key == label || label.isEmpty ? [key] : [key, label]
        if let name = preparationReference(label) { names.append(name) }
        return names
    }

    /// The later read may link this pour by its short heading. Require
    /// that the original phrase will still be visible in the same method.
    static func refersToBatch(_ batch: String, item: RecipePortion, in serving: RecipePart) -> Bool {
        let literal = item.name.placeWords
        guard !literal.isEmpty, references(item).contains(batch.placeWords) else { return false }
        return serving.steps.contains { (" " + $0.placeWords + " ").contains(" " + literal + " ") }
    }

    // An instruction can introduce a subordinate preparation. A separately
    // titled recipe is still a recipe, even if another card mentions it.
    private static let preparationLead = #"(?i)^(?:(?:(?:the\h+)?recipe\h+)?for|start\h+by\h+(?:making|preparing)|(?:(?:(?:how|(?:we|i)\h+need)\h+)?to\h+)?(?:make|prepare))\h+"#

    private struct Preparation {
        let name: String
        let generic: Bool
        var lines: [String] = []

        func observations(named label: String) -> Observations {
            var batch = Observations()
            batch.part.name = label
            batch.read(lines.joined(separator: "\n"))
            // A retracted amount can otherwise disappear from the
            // method, allowing an earlier frame to supply the old dose.
            if lines.contains(where: {
                $0.recipeContains(#"\b(?:don['’]t|do not|never|shouldn['’]t|mustn['’]t)\h+(?:use|measure|add|mix|pour|include)\b"#) &&
                    $0.recipeContains(number)
            }) {
                batch.ambiguous = true
                batch.conflicts.append(correctionWarning)
            }
            return batch
        }

        /// A demonstrative may refer back to a named preparation in the
        /// same sequence. A different flavor or an ordinary ingredient
        /// with no reference back to the batch is not an abbreviation.
        func matches(_ keys: [String], allowShortName: Bool) -> Bool {
            let label = name.placeWords
            if keys.contains(label) || (generic && keys.contains(where: { $0.hasSuffix(" " + label) })) { return true }
            guard allowShortName, let key = keys.last, key.recipeContains(preparationType + "$") else { return false }
            let short = key.replacingOccurrences(of: #"^(?:cooled|prepared|strained)\h+"#, with: "", options: .regularExpression)
            return short != keys.first && (label == short || label.hasSuffix(" " + short))
        }

        /// A creator can measure the finished preparation immediately
        /// before naming the drink. Require an earlier method, a single
        /// named dose and a corresponding title before moving that row.
        func trailingUse(for title: String, introduced: Bool) -> String? {
            guard let line = lines.last, line.recipeContains(number),
                  !line.recipeContains(#"\b(?:correction|instead|except|optional|if|never|not|without|pan|pot|saucepan|jar|bottle)\b"#),
                  lines.dropLast().contains(where: isInstruction) else { return nil }
            let action = isInstruction(line)
            guard !action || line.recipeContains(#"\b(?:add|pour|spoon|stir|mix|layer|drizzle|top|start with)\b"#) else { return nil }
            let field = measurement(line, for: [title.ingredientKey])
            let items = quantities(field.text, isAction: action)
            let flavor = name.placeWords.replacingOccurrences(of: "(?:^| )(?:cold foam|" + preparationType + ")$",
                                                             with: "", options: .regularExpression)
            let sameTitle = !flavor.isEmpty && (" " + title.placeWords + " ").contains(" " + flavor + " ")
            guard introduced || !field.targets.isEmpty || sameTitle,
                  items.count == 1, let item = items.first, matches(references(item), allowShortName: true)
            else { return nil }
            return action ? line : field.text
        }

        /// A single spoken cue or text line may contain a heading plus
        /// the first measured ingredient. A trailing amount alone belongs
        /// to the label on its left and cannot start a new section.
        static func inline(_ line: String, written: Bool, references: Set<String>) -> Preparation? {
            // A transcript may run a name into the first direction.
            // Only a dose that already names it can identify a label
            // which is not itself a recognizable beverage heading.
            if !written, !references.isEmpty, let pair = RecipeStream.titledCommand(line, references: references),
               references.contains(pair[0].placeWords),
               var section = Preparation(pair[0], written: false, references: references) {
                section.lines.append(pair[1])
                return section
            }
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
            let title = heading.trimmingCharacters(in: .symbols.union(CharacterSet(charactersIn: ":.! \u{fe0f}")))
            var literal = title.replacingOccurrences(of: preparationLead, with: "", options: .regularExpression)
            if literal != title {
                literal = literal.replacingOccurrences(of: #"(?i)\s+(?:first|next|beforehand)$"#, with: "", options: .regularExpression)
            }
            literal = literal.replacingOccurrences(of: #"(?i)\s+(?:batch|recipe)$"#, with: "", options: .regularExpression)
            let label = references.contains(literal.placeWords) ? literal :
                literal.replacingOccurrences(of: referencePrefix, with: "", options: .regularExpression)
            guard plausibleName(label), label.recipeContains(preparationType + "$") || references.contains(label.placeWords),
                  label.split(separator: " ").count <= 6 else { return nil }
            // A creator's own name may be a single word. Only a
            // generic category may use the weaker written suffix rule.
            generic = !label.contains(" ") && !references.contains(label.placeWords)
            guard !generic || (written && (heading.hasSuffix(":") || heading.recipeContains(#"^for\b"#))) else { return nil }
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

        static func titledCommand(_ line: String, references: Set<String> = []) -> [String]? {
            guard line.first?.isLetter == true, line.count <= 512,
                  let cuts = commandStart?.matches(in: line, range: NSRange(line.startIndex..., in: line)),
                  !cuts.isEmpty, !isInstruction(line) else { return nil }
            for cut in cuts where cut.range.location < 88 {
                guard let range = Range(cut.range, in: line) else { continue }
                let name = String(line[..<range.lowerBound])
                let command = String(line[range.upperBound...])
                if references.contains(name.placeWords) || (Observations.isStandaloneHeading(name) && headingPhrase(name) == name),
                   command.recipeContains(number) {
                    return [name, command]
                }
            }
            return nil
        }

        mutating func append(_ text: String) {
            // Keep punctuation in each command. A period in a decimal
            // has no following whitespace and cannot end a section.
            let separated = measureText(text).replacingOccurrences(of: rowBreaks, with: "\n", options: .regularExpression)
            for row in separated.split(whereSeparator: \.isNewline) {
                let line = String(row).recipeTrim
                guard !line.isEmpty else { continue }
                // The creator can put a heading and a command in one cue.
                // A comma inside a list of measured items isn't a section.
                if line.count <= 512, line.contains(":") || line.contains(",") {
                    let pair = line.recipeGroups(#"^((?:for\h+1\h+)?[\p{L}][\p{L} ’'-]{1,75})([,:])\h*(.+)$"#)
                    if pair.count == 3, !isInstruction(pair[0]),
                       ((pair[1] == ":" || pair[0].recipeContains(preparationLead)) && isInstruction(pair[2])) ||
                        (pair[0].recipeContains(#"^for\b"#) && pair[2].recipeContains("^" + number)) {
                        lines += [pair[0], pair[2]]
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

        /// An independent method must repeat the serving title and
        /// every ingredient. Never borrow an untitled batch step.
        func method(for serving: RecipePart) -> String? {
            guard (2...33).contains(lines.count),
                  lines.first?.placeWords == serving.name.placeWords else { return nil }
            let commands = lines.dropFirst()
            guard commands.allSatisfy({ isInstruction($0) && !$0.recipeContains(number) }) else { return nil }
            let method = commands.joined(separator: "\n")
            let words = " " + method.placeWords + " "
            guard serving.items.allSatisfy({ words.contains(" " + $0.name.placeWords + " ") }) else { return nil }
            return method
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
        private mutating func startServing(_ name: String, introduced: Bool) -> Bool {
            let generic = name.recipeContains(#"^(?:drink|serving|glass|cup)$"#)
            guard !serving.contains(where: {
                isInstruction($0) || $0.recipeContains(listHeading) ||
                    ($0.recipeContains(#"(?<![\p{L}\d])"# + measurePattern) && !$0.recipeContains(servingSize))
            }) else { return generic }

            let headings = serving.compactMap { line -> String? in
                guard let heading = title(line.socialTitleText, namedServing: true),
                      heading.recognized || heading.name.recipeContains(drinkHeading) else { return nil }
                // A yield sentence may repeat a drink name. Compare that
                // full name so a different flavor still closes the section.
                return heading.name.replacingOccurrences(
                    of: #"(?i)^(?:makes|serves|yields?)\h+(?:a single|"# + cardinal + #")\h+"#,
                    with: "", options: .regularExpression)
            }
            let labels = headings + (generic ? [] : [name])
            guard let best = labels.max(by: { $0.count < $1.count }) else { return true }
            // A short beverage type may refer back to a more specific
            // title. Two competing named drinks must remain distinct.
            guard labels.allSatisfy({ label in
                label.placeWords == best.placeWords ||
                    (label.recipeContains("^" + preparation + "$") && best.placeWords.hasSuffix(" " + label.placeWords))
            }) else { return false }
            // Keep a serving count on the cover, including counts in cups.
            // The normal serving reader also checks for conflicting counts.
            serving = [best] + serving.filter { $0.recipeContains(servingSize) }
            if batches.count == 1, let dose = batches[0].trailingUse(for: best, introduced: introduced || !headings.isEmpty) {
                batches[0].lines.removeLast()
                serving.append(dose)
            }
            return true
        }

        // Compare the beverage name, including all flavor qualifiers,
        // after removing the infinitive that introduces assembly.
        private static func servingHeading(_ line: String) -> String? {
            let label = line.replacingOccurrences(
                of: #"(?i)^to\h+(?:build|assemble|make|prepare|brew|mix|serve)\h+(?:(?:an?|the|my|our|your)\h+)?"#,
                with: "", options: .regularExpression)
            return Observations.isStandaloneHeading(label) ? explicitTitle(label) ?? label.socialTitleText : nil
        }

        // A drink type can also be a measured ingredient. Its heading
        // introduces a serving only when the very next command uses both
        // that ingredient and the finished batch in stated amounts.
        private func usesBoth(_ heading: Preparation, after index: Int, in lines: [String]) -> Bool {
            guard lines[index].recipeContains(#"^to\h+"#), index + 1 < lines.count,
                  let batch = batches.last, batch.name.placeWords != heading.name.placeWords,
                  isInstruction(lines[index + 1]),
                  Self.servingHeading(lines[index]) != nil else { return false }
            let uses = quantities(lines[index + 1], isAction: true).map(SocialRecipeDrafts.references)
            guard let dose = uses.firstIndex(where: { $0.contains(batch.name.placeWords) }) else { return false }
            return uses.indices.contains { $0 != dose && uses[$0].contains(heading.name.placeWords) }
        }

        init?(_ stream: RecipeStream, references: Set<String>, cover: String? = nil, secondary: Bool = false) {
            guard stream.lines.count <= SocialEvidence.blockLimit,
                  stream.lines.allSatisfy({ $0.count <= 512 }) else { return nil }
            var inBatch = false
            let written = stream.kind == .caption
            for (index, line) in stream.lines.enumerated() {
                if let heading = Preparation(line, written: written, references: references) ??
                    Preparation.inline(line, written: written, references: references),
                   !inBatch || !usesBoth(heading, after: index, in: stream.lines) {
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
                    if !secondary && !startServing(name, introduced: true) { return nil }
                    inBatch = false
                } else if inBatch, let name = Self.servingHeading(line) {
                    // A heading after a method can repeat the cover.
                    // It cannot silently replace a measured serving.
                    if !secondary {
                        guard batches.last?.lines.contains(where: isInstruction) == true,
                              !serving.contains(where: {
                                  $0.recipeContains(number) && $0.recipeContains(#"\b"# + unit + #"\b"#) && !$0.recipeContains(servingSize)
                              }), startServing(name, introduced: line.recipeContains(#"^to\h+"#)) else { return nil }
                    }
                    inBatch = false
                } else if inBatch {
                    // The first measured use of a finished preparation
                    // starts the serving, even if the creator only named
                    // the drink on the cover. Move adjacent list rows
                    // after the last command, never the command itself.
                    if !secondary, cover != nil || serving.contains(where: Observations.isStandaloneHeading),
                       let batch = batches.last, let stop = batch.lines.lastIndex(where: isInstruction),
                       line.recipeContains(number),
                       quantities(line, isAction: isInstruction(line)).contains(where: {
                           batch.matches(SocialRecipeDrafts.references($0), allowShortName: batches.count == 1)
                       }), index + 1 == stream.lines.count || Self.servingHeading(stream.lines[index + 1]) == nil {
                        var rest = batch.lines.dropFirst(stop + 1)
                        // A labelled infinitive may introduce the serving.
                        // The measured use above is still required.
                        if let marker = rest.first, marker.recipeContains(#"^to \p{L}+:$"#),
                           isInstruction(String(marker.dropFirst(3))) { rest = rest.dropFirst() }
                        guard rest.allSatisfy({ $0.recipeContains(number) || $0.recipeContains(listHeading) }) else { return nil }
                        batches[batches.count - 1].lines.removeSubrange((stop + 1)...)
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
            if let cover, let first = serving.first,
               first.recipeContains(number) || isInstruction(first) {
                serving.insert(cover, at: 0)
            }
        }
    }

    /// Multiple servings need their own measured lists and
    /// directions. Never treat a second drink's use of a shared ingredient
    /// as a correction to the first drink's dose.
    private static func servings(_ lines: [String], source: String, otherTracks: [RecipeStream]) -> [RecipeImport] {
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
            guard main.usable else { return [] }
            // A single, explicitly titled list can state the component
            // dose without repeating directions for the finished drink.
            // Only keep it below if a complete preparation actually links.
            if !main.part.hasMethod {
                guard groups.count == 1, let first = group.first, Observations.isStandaloneHeading(first),
                      main.part.items.allSatisfy(statedMeasure) else { return [] }
                let methods = otherTracks.compactMap { $0.method(for: main.part) }
                if methods.count == 1, let method = methods.first { main.read(method) }
            }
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
        let streams = ([written] + RecipeStream.tracks(evidence)).filter { !$0.lines.isEmpty }
        var cover = written.lines.count == 1 ? written.lines.first(where: Observations.isStandaloneHeading) : nil
        // An isolated opening title can scope a spoken serving while
        // the caption supplies its batch. A later suggestion cannot.
        if cover == nil, !written.lines.isEmpty,
           streams.filter({ $0.kind == .speech }).count == 1,
           let first = evidence.first(where: { $0.kind == .frame }), first.position >= 0,
           evidence.filter({ $0.kind != .speech }).count == 1,
           let start = evidence.lazy.filter({ $0.kind == .speech }).map(\.position).min(),
           start >= first.position, start - first.position <= 10,
           Observations.isStandaloneHeading(first.text) {
            cover = first.text
        }
        for stream in streams {
            let writtenServing = stream.kind == .caption
            let others = streams.filter { $0.kind != stream.kind }
            guard !others.isEmpty || stream.lines.count >= 4,
                  stream.hasUnit, stream.lines.contains(where: { $0.recipeContains(number) }),
                  let sections = RecipeSections(stream, references: stream.explicitReferences, cover: writtenServing ? nil : cover),
                  !sections.serving.isEmpty else { continue }
            if sections.batches.isEmpty && others.isEmpty { continue }
            var drafts = servings(sections.serving, source: source, otherTracks: others)
            guard !drafts.isEmpty else { continue }
            var batches = sections.batches
            let names = Set(drafts.flatMap(\.drink.items).flatMap(references))
            for other in others where other.hasLabel(for: names) {
                guard let additional = RecipeSections(other, references: names, secondary: true) else { continue }
                batches += additional.batches
            }
            guard !batches.isEmpty, batches.count <= 16, context(caption, evidence) != .listing else { continue }
            if sections.batches.isEmpty, differentServing(caption, evidence) {
                // An aside cannot let an incomplete image list
                // outrank the written instructions it contradicts.
                guard writtenServing, drafts.count == 1, drafts[0].drink.hasMethod else { continue }
                for index in drafts.indices { drafts[index].warn(preparationWarning) }
                return drafts
            }
            var used = Set<String>()
            var matched = false
            let local = drafts.count == 1 && batches.count == 1 && sections.batches.count == 1
            for index in drafts.indices {
                // SocialReader shares this same component identity with
                // every other explicitly measured use in the collection.
                let candidates = batches.filter { !used.contains($0.name.placeWords) }
                if attach(candidates, to: &drafts[index], allowShortName: local) { matched = true }
                used.formUnion(drafts[index].selected.map { $0.name.placeWords })
            }
            if drafts.count == 1, drafts[0].selected.isEmpty,
               !drafts[0].drink.hasMethod || !sections.serving.contains(where: isInstruction) { continue }
            if !matched {
                // A command can name the preparation without giving a
                // dose. Keep both methods for review without guessing it.
                if local, let section = sections.batches.first, section.name.recipeContains(preparationType + "$"),
                   stream.lines.first?.placeWords.hasSuffix(section.name.placeWords) == true,
                   drafts[0].drink.steps.contains(where: { mentionsPreparation($0, named: section.name.placeWords) }) {
                    let batch = section.observations(named: section.name)
                    if batch.usable, batch.part.hasMethod {
                        var separate = batch.draft(source: source)
                        separate.asComponent = true
                        return [separate, drafts[0]]
                    }
                }
                // Unrelated later scenes cannot replace a complete caption.
                guard writtenServing, sections.batches.isEmpty, drafts.count == 1 else { continue }
                drafts[0].warn("Check the drink against the other preparations in the post.")
            }
            return drafts
        }
        return splitServing(streams, source: source, caption: caption, evidence: evidence).map { [$0] } ?? []
    }

    // No track established a serving. One can show a named drink and
    // its single dose while another gives the measured pour. Keep the
    // batch independent and require an explicit link between both tracks.
    private static func splitServing(_ streams: [RecipeStream], source: String, caption: String,
                                     evidence: [SocialEvidence]) -> RecipeImport? {
        guard (2...3).contains(streams.count), Set(streams.map(\.kind)).count == streams.count,
              streams.allSatisfy({ $0.lines.count <= 32 && $0.hasUnit }),
              let first = evidence.map(\.position).min(), first >= 0,
              evidence.allSatisfy({ $0.position - first <= 10 && $0.text.utf8.count <= 3200 &&
                  !$0.text.recipeTrim.isEmpty && ($0.kind == .speech || ($0.kind == .frame && $0.position > 0)) }),
              context(caption, evidence) == .ordinary, !retractsMeasurement(caption, evidence) else { return nil }

        let names = Set(streams.flatMap(\.explicitReferences))
        var fragments = [[String]]()
        var batches = [Preparation]()
        for stream in streams {
            // A skipped row may be a cut, a third drink or a contradiction.
            guard let section = RecipeSections(stream, references: names),
                  section.serving.count + section.batches.reduce(0, { $0 + 1 + $1.lines.count }) == stream.lines.count
            else { return nil }
            batches += section.batches
            if !section.serving.isEmpty { fragments.append(section.serving) }
        }
        guard batches.count == 1, let batch = batches.first, !batch.generic,
              batch.name.placeWords.contains(" "), names.contains(batch.name.placeWords),
              batch.lines.allSatisfy({ isInstruction($0) || beginsMeasurement($0) ||
                  $0.recipeContains(listHeading) || $0.recipeContains(methodHeading) }),
              fragments.count == 2,
              let index = fragments.firstIndex(where: { $0.count == 2 && beginsMeasurement($0[1]) }),
              let heading = fragments[index].first, Observations.isStandaloneHeading(heading),
              headingPhrase(heading) == heading, let title = title(heading, namedServing: false)?.name,
              title.placeWords.contains(" "), !title.recipeContains("^" + preparation + "$") else { return nil }

        var serving = Observations()
        serving.read(fragments[index].joined(separator: "\n"))
        guard serving.part.items.count == 1, let listed = serving.part.items.first else { return nil }
        var commands = fragments[1 - index]
        let repeated = commands.first?.placeWords == title.placeWords
        if repeated { commands.removeFirst() }
        guard !commands.isEmpty, commands.allSatisfy(isInstruction) else { return nil }
        let key = batch.name.placeWords
        var anchored = repeated
        for step in commands {
            let objects = directedIngredients(step, methodOnly: true, prepared: key)
            if references(listed).contains(key), objects.contains(where: { $0.placeWords == key }) {
                anchored = true
            } else if quantities(step, isAction: true).isEmpty { return nil }
        }
        guard anchored else { return nil }

        serving.read(commands.joined(separator: "\n"))
        serving.resolveHeading()
        serving.includeNamedIngredients()
        guard serving.usable, serving.part.name.placeWords == title.placeWords, serving.part.items.count == 2,
              serving.conflicts.isEmpty, serving.part.steps.count == commands.count else { return nil }
        var draft = serving.draft(source: source)
        guard !draft.asComponent, attach(batches, to: &draft), draft.selected.count == 1,
              draft.hasMeasuredParts, SocialReader.supportsAutomaticSave(draft),
              ([draft.drink] + draft.selected).flatMap(\.items).allSatisfy({
                  $0.amount != nil && statedMeasure($0) && !invalidQuantity($0)
              }), !SocialVenueTimeline.isTour(caption, .init(caption: caption, media: evidence, cues: []))
        else { return nil }
        draft.warn("The measurements came from different parts of the post. Check that they belong to the same drink.")
        return draft
    }

    private static func attach(_ batches: [Preparation], to draft: inout RecipeImport, allowShortName: Bool = false) -> Bool {
        var candidates = [Int: [Observations]]()
        var uncertain = Set<Int>()
        let names = draft.drink.items.map(references)
        for section in batches {
            let matches = names.indices.filter { section.matches(names[$0], allowShortName: allowShortName) }
            guard matches.count == 1, let index = matches.first else {
                uncertain.formUnion(matches)
                continue
            }
            let item = draft.drink.items[index]
            let name = !section.generic && names[index].first != section.name.placeWords ? section.name : item.name
            candidates[index, default: []].append(section.observations(named: name))
        }
        for index in candidates.keys.sorted() where !uncertain.contains(index) {
            guard let sections = candidates[index], let component = joinedBatch(sections, warnings: &draft) else {
                uncertain.insert(index)
                continue
            }
            draft.drink.items[index].name = component.name
            draft.drink.items[index].componentID = component.id
            draft.components.append(component)
            if let original = names[index].first, !original.hasSuffix(component.name.placeWords) {
                draft.warn(preparationWarning)
            }
        }
        if !uncertain.isEmpty { draft.warn(preparationWarning) }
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

    /// A one-line cover may title the immediately following serving.
    /// Do not move an ingredient, a preparation or an invitation across pages.
    static func separateServingTitle(_ raw: String) -> String? {
        let line = explicitTitle(raw) ?? raw.socialTitleText
        guard Observations.isStandaloneHeading(line),
              let name = title(line, namedServing: false)?.name, name.placeWords == line.placeWords,
              !name.recipeContains(preparationType + "$"), !name.recipeContains(#"\b"# + tool + "$"),
              !name.recipeContains(#"\b(?:for|use|make|sale|discount|subscribe|visit|available|recipes|collection|menu|equipment|machines?|makers?|tools?)\b"#)
        else { return nil }
        return name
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

    /// Two complete cards on opposite sides of a cut are independently
    /// useful. Recover each list from its own image. A measured reference
    /// is a reason to review them together, never to link across the gap.
    private static func interruptedCards(_ evidence: [SocialEvidence], source: String) -> [RecipeImport]? {
        guard (2...10).contains(evidence.count), let kind = evidence.first?.kind, kind != .speech,
              evidence.allSatisfy({ $0.kind == kind && $0.position >= 0 && $0.text.utf8.count <= 3200 })
        else { return nil }
        let cards = evidence.filter { !$0.text.recipeTrim.isEmpty }
        guard cards.count == 2, cards[0].position < cards[1].position,
              cards[1].position - cards[0].position > (kind == .slide ? 1 : 10),
              cards.allSatisfy({ $0.text.split(maxSplits: 3, whereSeparator: \.isNewline).count == 4 })
        else { return nil }
        let streams = cards.map { card in
            var stream = RecipeStream(kind: .images)
            stream.append(card.text)
            return stream
        }
        for (drink, preparation) in [(streams[0], streams[1]), (streams[1], streams[0])] {
            guard let first = drink.lines.first, Observations.isStandaloneHeading(first) else { continue }
            let drinks = servings(drink.lines, source: source, otherTracks: [])
            guard drinks.count == 1, var glass = drinks.first, glass.hasMeasuredParts,
                  glass.drink.items.filter(statedMeasure).count >= 2 else { continue }
            let doses = glass.drink.items.map(references)
            guard let sections = RecipeSections(preparation, references: Set(doses.joined())),
                  sections.batches.count == 1, let batch = sections.batches.first,
                  !sections.serving.contains(where: { isInstruction($0) || beginsMeasurement($0) }),
                  batch.name.placeWords != glass.drink.name.placeWords,
                  doses.filter({ $0.contains(batch.name.placeWords) }).count == 1 else { continue }
            let reading = batch.observations(named: batch.name)
            guard reading.usable, reading.part.hasMethod, reading.part.items.filter(statedMeasure).count >= 2
            else { continue }
            var separate = reading.draft(source: source)
            separate.asComponent = true
            separate.warn(preparationWarning)
            glass.warn(preparationWarning)
            return [glass, separate]
        }
        return nil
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
        if drafts.count <= 1, drafts.first?.components.isEmpty != false, caption.recipeTrim.isEmpty,
           var isolated = interruptedCards(evidence, source: source), context(caption, evidence) == .ordinary {
            // Preserve the independently recognized card, including
            // any portion the second pass did not pick up.
            if let original = drafts.first {
                if let index = isolated.firstIndex(where: {
                    $0.drink.name.placeWords == original.drink.name.placeWords &&
                        $0.asComponent == original.asComponent
                }), original.hasMeasuredParts {
                    var prior = original
                    prior.warn(preparationWarning)
                    isolated[index] = prior
                } else {
                    isolated = drafts
                    isolated[0].warn(preparationWarning)
                }
            }
            drafts = isolated
        }
        if drafts.isEmpty, let cards = SocialPhotoRecipes.separateVideoCards(caption, frames: evidence),
           context(caption, evidence) == .ordinary { drafts = cards }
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
            .replacingOccurrences(of: #"^[.,! ]+(?!\d)|[.,! ]+$"#, with: "", options: .regularExpression)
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

    /// A mention is a reason to review, never enough to infer a dose.
    private static func mentionsPreparation(_ text: String, named name: String) -> Bool {
        guard let category = name.split(separator: " ").last else { return false }
        let words = " " + text.placeWords + " "
        return words.contains(" " + name + " ") || words.recipeContains(
            #"\b(?:the|this|that|our|homemade|prepared|"# + measurePattern +
                #"(?:\h+of)?)\h+(?:(?:cooled|cold|chilled|reserved|prepared|strained|spice)\h+)?(?:"# + category + #"|batch)\b"#)
    }

    static let mediaWarning = "Check the amounts read from the shared media."

    private static func preparationLabel(_ part: RecipePart) -> (name: String, explicit: Bool)? {
        guard part.hasMethod, let first = part.items.first, first.amount == nil, first.unit.isEmpty,
              first.savedVersionID == nil, first.componentID == nil, !isServingMeasure(first), first.name.count <= 88,
              part.items.dropFirst().contains(where: { $0.amount != nil }) else { return nil }
        let heading = first.name.recipeTrim
        let marked = heading.hasSuffix(":") || heading.recipeContains(preparationLead) ||
            heading.recipeContains(#"\b(?:recipe|batch)$"#)
        let process = part.steps.contains {
            $0.recipeContains(#"\b(?:simmer|strain|boil|dissolve|reduce|steep|infuse|reserve|bottle|refrigerate|store|set aside|let cool)\b"#)
        }
        let served = part.steps.contains { $0.recipeContains(#"\b(?:serve|enjoy|drink immediately)\b"#) }
        let name = heading.trimmingCharacters(in: CharacterSet(charactersIn: ":.! "))
            .replacingOccurrences(of: preparationLead, with: "", options: .regularExpression)
            .replacingOccurrences(of: referencePrefix, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\h+(?:batch|recipe)$"#, with: "", options: .regularExpression)
        let key = name.placeWords
        guard plausibleName(name), !key.isEmpty, !name.recipeContains(listHeading),
              process || (marked && !served && name.recipeContains(preparationType + "$")) else { return nil }
        return (name, marked && process && !served && key.contains(" "))
    }

    /// Used both when reading a card and when comparing the untouched
    /// preview with a batch in the full result. Keep field and row IDs.
    static func preparationSection(of part: RecipePart) -> RecipePart? {
        guard let label = preparationLabel(part), label.explicit,
              !Observations.isStandaloneHeading(part.name) || part.name.recipeContains("^" + preparation + "$"),
              part.items.dropFirst().filter({ $0.amount != nil }).count >= 2,
              part.items.dropFirst().allSatisfy({ $0.componentID == nil && $0.savedVersionID == nil &&
                  ($0.amount != nil || isServingMeasure($0)) })
        else { return nil }
        var batch = part
        batch.name = label.name
        batch.items.removeFirst()
        return batch
    }

    /// An introductory title can displace a section heading into the
    /// first ingredient row. Look for an actual method and a dose in a
    /// different serving before interpreting that row as a preparation.
    /// A shared ingredient in two ordinary servings is not a dependency.
    static func checkNestedPreparations(in result: inout SocialFindings, evidence: [SocialEvidence]? = nil) {
        guard result.recipes.count > 1 else { return }
        for index in result.recipes.indices {
            let candidate = result.recipes[index]
            let part = candidate.drink
            guard let heading = preparationLabel(part) else { continue }
            let key = heading.name.placeWords
            for other in result.recipes.indices where other != index && !result.recipes[other].asComponent {
                let serving = result.recipes[other]
                let uses = serving.drink.items.indices.filter { row in
                    let item = serving.drink.items[row]
                    guard item.amount != nil, item.componentID == nil else { return false }
                    let label = item.name.placeWords
                    let short = label.replacingOccurrences(of: referencePrefix, with: "", options: .regularExpression)
                    if short == key { return true }
                    return (label != short || short.recipeContains("^" + preparationType + "$")) &&
                        key.hasSuffix(" " + short)
                }
                guard !uses.isEmpty else { continue }
                result.recipes[index].warn(preparationWarning)
                result.recipes[other].warn(preparationWarning)
                result.captionRecipe = nil
                result.draftSource = nil

                // Only move a marked, uniquely measured section with
                // no competing title. Keep both readings when a short
                // reference, another variant, or another dose is possible.
                guard result.recipes.count == 2, uses.count == 1, let dose = uses.first,
                      references(serving.drink.items[dose]).contains(key), serving.drink.hasMethod,
                      !candidate.asComponent, candidate.components.isEmpty, serving.components.isEmpty,
                      let batch = preparationSection(of: part), let evidence, !result.incomplete
                else { continue }
                if !candidate.warnings.isEmpty || !serving.warnings.isEmpty {
                    guard candidate.warnings == [mediaWarning], serving.warnings == [mediaWarning],
                          (1...2).contains(evidence.count), let first = evidence.first, first.kind != .speech,
                          first.position >= 0, evidence.allSatisfy({
                              $0.kind == first.kind && $0.position >= first.position &&
                                  $0.position - first.position <= (first.kind == .slide ? 1 : 10)
                          }) else { continue }
                }
                var linked = result.recipes[other]
                linked.drink.items[dose].componentID = batch.id
                linked.components.append(batch)
                linked.multipleFromPost = nil
                result.recipes = [linked]
                return
            }
        }
    }

    /// Explicitly titled cards stay separate. If a serving uses another
    /// card's preparation or the batch absorbed a serving dose, neither
    /// partial recipe is safe to file on its own.
    private static func checkSeparatePreparations(_ recipes: inout [RecipeImport], unlisted: Set<Int>) {
        guard recipes.count > 1 else { return }
        for index in recipes.indices {
            let batch = recipes[index].drink
            let name = batch.name.replacingOccurrences(of: #"(?i)\h+\((?:makes?|yields?)\b.*$"#,
                                                        with: "", options: .regularExpression)
                .placeWords.replacingOccurrences(of: referencePrefix, with: "", options: .regularExpression)
            let component = recipes[index].asComponent || name.recipeContains(preparationType + "$")
            let setup = batch.steps.contains {
                $0.recipeContains(#"\b(?:simmer|strain|cool|reserve|set aside|bottle|refrigerate|store|reduce|infuse)\b"#)
            }
            func mentionsBatch(_ text: String) -> Bool {
                if component { return mentionsPreparation(text, named: name) }
                return name.contains(" ") && (" " + text.placeWords + " ").contains(" " + name + " ")
            }
            let selfDose = (component || name.contains(" ")) && batch.items.contains { references($0).contains(name) }
            let absorbedDose = selfDose || batch.steps.contains {
                if unlisted.contains(index), beginsMeasurement($0) { return true }
                guard $0.recipeContains(measurePattern) else { return false }
                return mentionsBatch($0) || (component && $0.recipeContains(#"\b(?:correction|instead)\b"#)) || $0.recipeContains(
                    #"\b(?:per|(?:for|in)\h+(?:each|your|my|the|a|one))\h+(?:glass|drink|serving|cup|mug|"# + preparation + #")\b"#)
            }
            for other in recipes.indices where other != index && !recipes[other].asComponent {
                let drink = recipes[other].drink
                // A drink can itself be a prepared ingredient. Require its
                // full title, or a reference back to the adjacent method.
                let adjacent = other == index + 1
                let items = drink.items.map { $0.quantity + " " + $0.name }
                let use = items + drink.steps
                let refersBack = adjacent && (drink.items.contains {
                    $0.name.recipeContains(#"^(?:it|this|that)$|\babove$"#)
                } ||
                    use.contains {
                        $0.recipeContains(#"\b(?:(?:this|that|the (?:first|earlier|previous|prepared|reserved)) (?:batch|mixture|mix|base|blend|drink|preparation)|from (?:the )?(?:first|previous|earlier|above)|(?:what )?we (?:just )?made|(?:listed|shown) above)\b"#)
                    })
                let assembled = adjacent && setup && (unlisted.contains(index) || unlisted.contains(other) ||
                    drink.items.contains {
                        ($0.name.placeWords.split(separator: " ").last == name.split(separator: " ").last &&
                            mentionsPreparation($0.quantity + " " + $0.name, named: name)) ||
                        $0.name.recipeContains(#"^(?:(?:the|our|prepared|homemade) ){0,2}(?:mixture|mix|base|blend|"# + preparationType + ")$")
                    } || drink.steps.contains { step in
                        guard step.recipeContains(#"\b(?:add|pour|top|assemble|stir (?:in|through)|mix in)\b"#) else { return false }
                        // An instruction can repeat its own listed ingredient.
                        let words = " " + step.placeWords
                        if drink.items.contains(where: { words.hasSuffix(" " + $0.name.placeWords) }) { return false }
                        return mentionsPreparation(step, named: name) ||
                            step.recipeContains(#"\b(?:the|prepared|homemade) (?:mixture|mix|base|blend|"# + preparationType + #")\b"#)
                    })
                guard (adjacent && absorbedDose) || refersBack || assembled || use.contains(where: mentionsBatch) else { continue }
                recipes[index].warn(preparationWarning)
                recipes[other].warn(preparationWarning)
            }
        }
    }

    /// Every parser can return a different representation of the same
    /// serving. A repeated heading followed by one changed measurement
    /// must not start a second recipe and clear the first for unattended
    /// filing. Only absorb a fragment wholly accounted for in the main
    /// recipe. Independent preparations and variations keep their cards.
    static let additionalMeasureWarning = "Check the extra ingredients shown with this drink."

    // An otherwise matching drink can be followed by a different
    // activity. Even familiar ingredients may be for another dish.
    private static func dividedList(_ evidence: [SocialEvidence]) -> Bool {
        let narration = evidence.filter { $0.kind == .speech }.map(\.text).joined(separator: " ")
        return narration.recipeContains(#"\b(?:only|solely|just (?:add|use|pour)|(?:save|set aside|reserve)\w*|"# +
            #"(?:is|are|was|were|goes|go|meant|used|using|need\w*) for\b|(?:goes|go|went) (?:in|on|into|onto) (?:my|the|a)\b|"# +
            #"(?:he|she|they|my \p{L}+) (?:uses?|adds?|needs?|gets?|takes?))\b"#)
    }

    private static let garnishUnit = #"(?:splash|pinch|dash|drizzle|handful|spoonful)"#

    static func informalPortion(_ line: String) -> RecipePortion? {
        let parts = line.recipeGroups(#"^(?:a )?("# + garnishUnit + #")\h+(?:of\h+)?(.+)$"#)
        guard parts.count == 2, plausibleName(parts[1]) else { return nil }
        return RecipePortion(name: parts[1], unit: parts[0].lowercased())
    }

    /// An indefinite quantity also introduces commentary. Keep unfamiliar
    /// ingredient labels for review without giving a whole clause a row.
    private static func checkInformalPortions(in recipe: inout RecipeImport) {
        var check = false
        func screen(_ part: inout RecipePart) {
            let measured = Set(part.items.lazy.filter { $0.amount != nil }.map { $0.name.ingredientKey })
            part.items.removeAll { item in
                guard item.amount == nil, item.unit.recipeContains("^" + garnishUnit + "$") else { return false }
                let name = item.name.recipeTrim
                if name.recipeContains(#"\b(?:is|are|was|were|be|makes?|brings?|in|on|from|to|by|through|our|that|this|every|we|your|us|will|can|would)\b"#) {
                    check = true
                    return true
                }
                if !kitchenIngredient(name) || measured.contains(name.ingredientKey) { check = true }
                return false
            }
        }
        screen(&recipe.drink)
        for index in recipe.components.indices { screen(&recipe.components[index]) }
        if check { recipe.warn("Check the unmeasured ingredients against the original post.") }
    }

    private static func kitchenIngredient(_ name: String) -> Bool {
        guard !SocialMeasuredRecipe.otherUse(name),
              !name.recipeContains(#"\b(?:skin|hair|body|face|facial|shav\w*|nail|hand|foot|eye|aftershave|makeup|lotion|scalp|beauty|"# +
                #"cosmetic\w*|repair|fragrance|scented|perfume|bath|lip|soap|balm|wash|wax|laundry|moisturi\w*|clean\w*|detergent)\b"#)
        else { return false }
        return namedIngredient(name) != nil || name.recipeContains(preparationType + "$") ||
            name.recipeContains(#"\b(?:extract|cordial|nectar|bitters|preserves?|marmalade|curd|compote|emulsion|spices?|cinnamon|nutmeg|cardamom)$"#)
    }

    /// A caption with two measures and a method can still be missing
    /// a row from a written list. Require the same title and at least
    /// one matching dose in a continuous sequence. A partial list must
    /// also name the new ingredient in the title or instructions.
    private static func compareServingList(_ evidence: [SocialEvidence], caption: String, draft: inout RecipeImport,
                                           earlierCard: inout [RecipePortion]?) {
        let part = draft.drink, title = part.name.placeWords
        guard !draft.asComponent, draft.components.isEmpty, part.hasMethod, part.items.count >= 2,
              part.alternatives == nil, part.tools == nil, part.yield.isEmpty, title.contains(" "),
              caption.utf8.count <= 8192, caption.split(whereSeparator: \.isNewline).first.map({ String($0).placeWords }) == title,
              evidence.contains(where: { $0.kind == .frame && $0.text.placeWords.hasPrefix(title) }),
              !evidence.contains(where: { $0.kind == .slide }), context(caption, evidence) == .ordinary else { return }
        let lists = RecipeStream.tracks(evidence.filter { $0.kind == .frame }).filter {
            $0.lines.contains { $0.placeWords == title }
        }
        guard lists.count == 1, let track = lists.first, let start = track.lines.firstIndex(where: { $0.placeWords == title }),
              start <= 2, (3...36).contains(track.lines.count - start) else { return }
        let lines = track.lines.dropFirst(start + 1)
        guard !lines.contains(where: { $0.placeWords == title }) else {
            draft.warn("Check the ingredients in each version of this drink.")
            return
        }
        var rows = [RecipePortion](), matches = Set<String>(), doses = [String: String]()
        var disputed = false
        var printedOrder = [RecipePortion]()
        for row in lines where !row.recipeContains(listHeading) {
            guard row.count <= 160, !isInstruction(row), !hasAmbiguousDose(row) else { return }
            let items = quantities(row, isAction: false)
            guard items.count == 1, let item = items.first, item.amount != nil, statedMeasure(item),
                  !invalidQuantity(item), plausibleName(item.name) else { return }
            let key = ingredientIdentity(item.name)
            if let previous = doses[key] {
                if previous != doseKey(item) { disputed = true }
                continue
            }
            doses[key] = doseKey(item)
            let printed = part.items.filter { ingredientIdentity($0.name) == key }
            if printed.isEmpty { rows.append(item) }
            else if printed.count == 1, let original = printed.first, doseKey(original) == doseKey(item) {
                matches.insert(key)
                printedOrder.append(original)
            } else { disputed = true }
        }
        if rows.isEmpty {
            // The complete read already contains the card in source order.
            // Preserve that provenance only when the caption, title and
            // continuous spoken directions describe one unchanged serving.
            if !disputed, start == 0, caption.placeWords == title,
               verifiesOpening(printedOrder, in: part, evidence: evidence) {
                earlierCard = printedOrder
            }
            return
        }
        draft.warn(additionalMeasureWarning)
        let method = " " + part.steps.joined(separator: " ").placeWords + " "
        guard !disputed, !matches.isEmpty, part.items.count + rows.count <= 32,
              !differentServing(caption, evidence), !dividedList(evidence),
              rows.allSatisfy({ item in
                  guard kitchenIngredient(item.name) else { return false }
                  if matches.count == part.items.count || method.contains(" " + item.name.placeWords + " ") { return true }
                  return item.name.placeWords.split(separator: " ").contains {
                      $0.count >= 4 && title.split(separator: " ").contains($0) &&
                          !["iced", "cold", "warm", "milk", "drink", "coffee"].contains($0)
                  }
              }) else { return }
        // A spoken dose may contradict a new row. It did not exist
        // in the written recipe, so the usual comparison misses it.
        for block in evidence where block.kind == .speech && block.text.recipeContains(number) {
            let words = " " + block.text.placeWords + " "
            for item in rows where words.contains(" " + item.name.placeWords + " ") {
                let heard = quantities(block.text, isAction: isInstruction(block.text))
                guard heard.contains(where: {
                    ingredientIdentity($0.name) == ingredientIdentity(item.name) && doseKey($0) == doseKey(item)
                }) else { return }
            }
        }
        draft.drink.items += rows
    }

    /// A complete caption can omit a measured addition spoken or shown
    /// during preparation. Accept one uninterrupted account, consuming
    /// every clause. A heading needs a shared dose. Without the heading
    /// require two distinct shared doses. Never replace the written method.
    private static func compareServingDirections(_ evidence: [SocialEvidence], caption: String, draft: inout RecipeImport) {
        let part = draft.drink, title = part.name.placeWords
        guard draft.warnings.contains(unlistedMeasureWarning),
              draft.warnings.allSatisfy({ $0 == unlistedMeasureWarning || $0 == "Check the amounts and steps from the post." }),
              !draft.asComponent, draft.components.isEmpty, draft.pendingText == nil, draft.multipleFromPost != true, part.hasMethod,
              part.alternatives == nil, part.tools == nil, part.yield.isEmpty, title.contains(" "),
              (2...30).contains(part.items.count), part.items.allSatisfy({
                  $0.amount != nil && statedMeasure($0) && $0.componentID == nil && $0.savedVersionID == nil
              }),
              caption.utf8.count <= 8192, caption.split(whereSeparator: \.isNewline).first.map({ String($0).placeWords }) == title,
              !hasAmbiguousDose(caption), context(caption, evidence) == .ordinary,
              evidence.count <= 24, evidence.allSatisfy({ $0.position >= 0 && !$0.text.recipeTrim.isEmpty && $0.text.utf8.count <= 900 }),
              !differentServing(caption, evidence), !dividedList(evidence), !retractsMeasurement(caption, evidence) else { return }
        func sameDose(_ a: RecipePortion, _ b: RecipePortion) -> Bool {
            a.amount == b.amount && normalized(a.unit) == normalized(b.unit)
        }
        // A trailing qualification, unused paragraph, or measurement
        // that originated in this very track is not an independent match.
        let printed = part.items.map { ingredientIdentity($0.name).placeWords }
        let method = part.steps.map(\.placeWords)
        let body = caption.split(whereSeparator: \.isNewline).dropFirst().map { String($0).recipeTrim }
            .filter { !$0.recipeContains(listHeading) && !$0.recipeContains(methodHeading) }
        guard Set(printed).count == printed.count,
              !caption.recipeContains(#"\b(?:batches|batch|divided|reserve|yield|bottle|dessert|batter|halve|double|makes|servings|"# +
                #"pitcher|only|solely|strictly|just|except|exclude|nothing else|or|either|unless|if|instead)\b"#),
              let step = body.firstIndex(where: isInstruction),
              body[step...].joined(separator: " ").placeWords == method.joined(separator: " ") else { return }
        let listed = (step == 0 ? part.steps[...] : body[..<step]).flatMap { quantities($0, isAction: step == 0) }
        guard listed.count == part.items.count, zip(part.items, listed).allSatisfy({
            ingredientIdentity($0.name) == ingredientIdentity($1.name) && sameDose($0, $1)
        }) else { return }

        let tracks = RecipeStream.tracks(evidence)
        guard (1...2).contains(tracks.count), var lines = tracks.last?.lines else { return }
        if tracks.count == 2 {
            guard tracks[0].kind == .images, tracks[0].lines.count == 1, tracks[1].kind == .speech,
                  let image = evidence.filter({ $0.kind == .frame }).map(\.position).min(),
                  let first = evidence.filter({ $0.kind == .speech }).map(\.position).min(),
                  first >= image, first - image <= 5 else { return }
            lines.insert(tracks[0].lines[0], at: 0)
        }
        guard let start = lines.first, lines.count <= 18 else { return }
        let named = start.placeWords.replacingOccurrences(of: #"^(?:for|here is|let s make) (?:(?:the|my|our) )?"#,
                                                         with: "", options: .regularExpression) == title
        guard named || tracks.count == 1 else { return }
        if named { lines.removeFirst() }
        var matches = Set<String>(), additions = [RecipePortion]()
        var closing = false
        let lead = #"(?i)^(?:(?:first|now|then|next|finally),?\h+)?(?:(?:i|we|you)\h+)?"# +
            #"(?:add|use|pour|mix|combine|whisk|stir|blend|pull|brew|start with|finish with|top with)(?: in)?\h+"#
        let qualifier = #"\b(?:batch|separate|second|more|extra|another|twice|double|if|or|for|to|reserve|save|"# +
            #"set aside|about|nearly|almost|only|half of|remaining|divided|added sugar)\b"#
        for line in lines {
            if method.contains(line.placeWords) && !line.recipeContains(number) { closing = true; continue }
            guard !closing || line.recipeContains(#"^(?:top|finish) with\b"#) else { return }
            guard line.count <= 320, !hasAmbiguousDose(line), line.recipeContains(lead),
                  !line.recipeContains(qualifier) else { return }
            let measures = line.replacingOccurrences(of: lead, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"[.!]+$"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: mixedFraction, with: "$1 $2", options: .regularExpression)
                .replacingOccurrences(of: boundary, with: "\n", options: .regularExpression)
            for field in measures.components(separatedBy: "\n") {
                guard beginsMeasurement(field), let item = portion(field.recipeTrim, standalone: false),
                      item.amount != nil, statedMeasure(item),
                      !isNutrient(item), kitchenIngredient(item.name), field.placeWords.hasSuffix(" " + item.name.placeWords) else { return }
                let key = ingredientIdentity(item.name).placeWords
                if let index = printed.firstIndex(of: key) {
                    guard sameDose(part.items[index], item) else { return }
                    matches.insert(key)
                } else {
                    guard additions.count < 2, !(part.items + additions).contains(where: { prior in
                        let label = ingredientIdentity(prior.name).placeWords
                        if (" " + key + " ").contains(" " + label + " ") ||
                            (" " + label + " ").contains(" " + key + " ") { return true }
                        return sameDose(prior, item) && key.split(separator: " ").last == label.split(separator: " ").last
                    }) else { return }
                    additions.append(item)
                }
            }
        }
        guard !additions.isEmpty, matches.count >= (named ? 1 : 2) else { return }
        draft.drink.items += additions
        draft.warnings.removeAll { $0 == unlistedMeasureWarning }
        draft.warn(additionalMeasureWarning)
    }

    private static func verifiesOpening(_ card: [RecipePortion], in part: RecipePart, evidence: [SocialEvidence]) -> Bool {
        guard card.count >= 2, part.items.count <= 32, part.items.count > card.count,
              part.items.starts(with: card), card.allSatisfy({ kitchenIngredient($0.name) }),
              Set(part.items.map { ingredientIdentity($0.name) }).count == part.items.count,
              let lastImage = evidence.filter({ $0.kind == .frame }).map(\.position).max(),
              let firstWord = evidence.filter({ $0.kind == .speech }).map(\.position).min(),
              lastImage >= 0, firstWord >= lastImage, firstWord - lastImage <= 10,
              evidence.allSatisfy({ $0.position >= 0 && !$0.text.recipeTrim.isEmpty && $0.text.utf8.count <= 3200 }),
              RecipeStream.tracks(evidence).count == 2, !differentServing("", evidence),
              !dividedList(evidence), !retractsMeasurement("", evidence) else { return false }
        let cues = ordered(evidence.filter { $0.kind == .speech }).map(\.text)
        let narration = cues.joined(separator: " ")
        let words = " " + narration.placeWords + " "
        let remaining = part.items.dropFirst(card.count)
        let directions = " " + part.steps.joined(separator: " ").placeWords + " "
        // A cue can list doses immediately before the directions. Every
        // cue must contribute to this method or its measured ingredients.
        guard !narration.recipeContains(#"\b(?:batch|yield|makes|servings|halve|double|reserve|bottle|set aside|save for)\b"#),
              !narration.recipeContains(#"\b(?:make|prepare|for) (?:the |a |our )?(?:\p{L}+ ){0,2}"# + preparationType),
              part.steps.allSatisfy({ words.contains(" " + $0.placeWords + " ") }),
              remaining.contains(where: statedMeasure),
              cues.allSatisfy({ cue in
                  let clause = " " + cue.placeWords + " "
                  // Two readings for the same ingredient are not evidence
                  // of an independent opening list, even in different units.
                  if cue.recipeContains(number), card.contains(where: {
                      clause.contains(" " + $0.name.placeWords + " ")
                  }) { return false }
                  return directions.contains(clause) || (cue.recipeContains(number) && remaining.contains {
                      statedMeasure($0) && clause.contains(" " + $0.name.placeWords + " ")
                  })
              }) else { return false }
        return remaining.allSatisfy { item in
            let key = ingredientIdentity(item.name)
            guard statedMeasure(item) || isServingMeasure(item),
                  words.contains(" " + item.name.placeWords + " ") else { return false }
            return !card.contains {
                let earlier = ingredientIdentity($0.name)
                return key.hasSuffix(" " + earlier) || earlier.hasSuffix(" " + key)
            }
        }
    }

    // Check the unsplit post. A bullet, question mark or plus sign can
    // otherwise leave only the last number, or turn an estimate into an exact dose.
    private static let uncertainAmount = try? NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\d.,/])(?:"# +
            #"[~≈]\h*"# + numericMeasure + #"\h*"# + unit +
            "|" + numericMeasure + #"\h*tb?\.?|(?<!to )(?<!at )(?!\d\d)"# + numericMeasure + #"\h*(?-i:C)\.?|"# +
            numericMeasure + #"\h*(?:(?:\?|\+|-?ish)\h*"# + unit + "|" + unit + #"\.?\h*\?|"# +
            "(?:" + unit + #"\h*)?[+*]\h*"# + numericMeasure + #"\h*"# + unit + "|" + unit + #"\h+plus\h+(?:extra|more)))\h+(?=\p{L})"#)

    // Compare a direct addition only. A shortened reference to the
    // listed coffee, milk or a linked preparation is still the same item.
    private static func missingAddition(_ text: String, in listed: [RecipePortion]) -> Bool {
        let lead = #"^(?:(?:for|in) (?:a|my|your|the) (?:cup|glass|mug|drink),?\h+)?(?:(?:i|we|you)\h+)?"# +
            #"(?:add|use|stir in|whisk in|fold in|mix in|pour in|(?:pour|shake|combine|top(?: it)?|sprinkle|dust) with)\h+"#
        for raw in text.split(whereSeparator: \.isNewline) where raw.count <= 112 {
            let original = String(raw).trimmingCharacters(in: CharacterSet(charactersIn: " .!"))
            let line = continuedCommand(original) ?? original
            guard let object = line.recipeGroups(lead + "(?:" + informal + #"\h+)?([\p{L} ’'-]{2,80})$"#).first else { continue }
            let ingredients = object.components(separatedBy: " and ")
            guard ingredients.count <= 3, !object.recipeContains(#"^half and half$"#) else { continue }
            if ingredients.contains(where: missing) { return true }
        }
        return false

        func missing(_ ingredient: String) -> Bool {
            // Keep a garnish with no stated amount in the instruction.
            // It still needs to be checked against the ingredient list.
            let garnish = #"\h(?:leaves|seeds|sprigs)$|^(?:vanilla|(?:fresh|dried|ground|grated|chopped)\h+[\p{L}-]{3,24})$"#
            guard !ingredient.recipeContains(#"^(?:the|our|my|your|this|that|remaining|rest of)\b|^ice$"#),
                  !ingredient.recipeContains(number), kitchenIngredient(ingredient) ||
                    (plausibleName(ingredient) && ingredient.recipeContains(garnish)) else { return false }
            // A direction can refer to a listed base after brewing,
            // steaming or chilling it. Skip plain foam from that milk.
            let key = ingredientIdentity(ingredient).replacingOccurrences(
                of: #"^(?:warm(?:ed)?|hot|steamed|frothed|chilled|cooled|fresh|brewed)\h+(?=(?:milk|coffee|tea|espresso)$)"#,
                with: "", options: .regularExpression)
            return !listed.contains(where: {
                let label = ingredientIdentity($0.name)
                if key == "fresh " + label { return true }
                if (key == "foam" || key == "milk foam"), label == "milk" || label.hasSuffix(" milk") { return true }
                return label == key || label.hasSuffix(" " + key) || key.hasSuffix(" " + label) || label == key + " powder"
            })
        }
    }

    private static let unlistedMeasureWarning = "Check the extra amounts in the post against the ingredients."

    /// A shorter name at the same dose may repeat a listed ingredient.
    /// Another measured ingredient can prevent confirmation, but cannot
    /// supply a new row or change a complete written recipe.
    private static func missingDose(_ item: RecipePortion, in listed: [RecipePortion], instruction: Bool) -> Bool {
        let key = ingredientIdentity(item.name)
        let measured = statedMeasure(item)
        // An approximate dose in a direction still names an ingredient.
        // Withhold a shortcut if the ingredient itself is missing. A
        // rough repetition cannot contradict or replace a listed dose.
        guard measured || (instruction && !item.unit.isEmpty && (item.amount != nil || item.unit.recipeContains(number))),
              !invalidQuantity(item), !isServingMeasure(.init(name: key)),
              kitchenIngredient(key) || (instruction && plausibleName(item.name)) else { return false }
        return !listed.contains { prior in
            let label = ingredientIdentity(prior.name)
            let repeated = key == label || key.hasSuffix(" " + label) || label.hasSuffix(" " + key)
            return repeated && (!measured || doseKey(item) == doseKey(prior))
        }
    }

    private static let embeddedAction = try? NSRegularExpression(pattern: #"(?i)\b"# + action.dropFirst())

    // Reading only "a cup" in "a third of a cup" can make an
    // exact repeat look like a new dose. Resolve a fraction directly
    // before a unit for comparisons only. Keep the stated dose and
    // method in the user's draft. Never combine separate additions.
    private static let denominators = [
        "half": 2, "third": 3, "quarter": 4, "fourth": 4, "fifth": 5,
        "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10, "sixteenth": 16
    ]

    private static let measuredFraction: NSRegularExpression? = {
        let numeric = #"(?:\d{1,5}/\d{1,5}|[½¼¾⅓⅔⅛⅜⅝⅞])"#
        let whole = #"(?:("# + integer + #"|\d{1,5})\h+(?:and\h+|(?="# + numeric + ")))?"
        let part = #"(?:(a|an|"# + cardinal + #"|\d{1,2})[ -])?("# + denominators.keys.sorted().joined(separator: "|") + ")s?"
        return try? NSRegularExpression(
            pattern: #"(?i)(?<![\p{L}\d/.,])"# + whole + "(?:(" + numeric + ")|" + part +
                #")(?:\h+(?:of\h+)?(?:a|an|one))?(?=\h+"# + unit + #"\b)"#)
    }()

    private static func comparisonText(_ text: String) -> String {
        guard text.utf8.count <= RecipeReader.limit, let measuredFraction,
              text.recipeContains(#"[/½¼¾⅓⅔⅛⅜⅝⅞]|\b(?:half|third|quarter|fourth|fifth|sixth|seventh|eighth|ninth|tenth|sixteenth)s?\b"#)
        else { return text }
        let found = measuredFraction.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard (1...64).contains(found.count) else { return text }
        var result = text
        for match in found.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            func value(_ index: Int) -> String {
                guard let span = Range(match.range(at: index), in: text) else { return "" }
                return text[span].lowercased()
            }
            var quantity = value(2)
            if quantity.isEmpty {
                let numerator = value(3)
                guard let bottom = denominators[value(4)],
                      let top = ["", "a", "an"].contains(numerator) ? 1 : Int(numerator) ?? cardinalValue(numerator),
                      (1..<bottom).contains(top) else { continue }
                quantity = "\(top)/\(bottom)"
            }
            let prefix = value(1)
            if !prefix.isEmpty {
                guard let whole = Int(prefix) ?? cardinalValue(prefix) else { continue }
                quantity = "\(whole) \(quantity)"
            }
            result.replaceSubrange(range, with: quantity)
        }
        return result
    }

    /// A condition can be split across adjacent images or cues. It
    /// cannot supply a correction or scope an unrelated track.
    private static func conditionalDose(_ note: SocialEvidence, among track: [SocialEvidence]) -> Bool {
        guard note.kind != .slide, note.position >= 0 else { return false }
        return track.contains { nearby in
            guard nearby.kind == note.kind, nearby.channel == note.channel, nearby.text != note.text,
                  nearby.position >= 0, abs(nearby.position - note.position) <= 4 else { return false }
            let context = nearby.text.recipeTrim
            if nearby.position > note.position { return context.recipeContains(#"^(?:if|unless|when)\b"#) }
            return context.recipeContains(#"\b(?:if|unless|when)\b|^for\b|[:?]$"#) || differentServing(context, [])
        }
    }

    /// A correction can name the old ingredient and give only a number
    /// for the replacement. Compare a complete clause to exactly one
    /// listed portion. A missing unit cannot supply a new measurement.
    private static func revisedPortion(_ text: String, in listed: [RecipePortion]) -> String? {
        guard text.recipeContains(#"\b(?:replace|swap|change|use|ignore|disregard|should|amount|dose)\b"#) else { return nil }
        // A wrapped condition or a heading for another serving can
        // change the subject. Require a single note or the final line
        // immediately following the steps of a measured recipe.
        let lines = text.split(whereSeparator: \.isNewline)
        guard let last = lines.last, last.utf8.count <= 160,
              lines.count == 1 || (lines.count > 3 && isInstruction(String(lines[lines.count - 2]))) else { return nil }
        let row = String(last)
        let label = #"([\p{L}\p{M} ’'-]{2,60}?)"#
        let dose = "(" + measurePattern + "|" + numericMeasure + "|" + integer + ")"
        let original = #"(?:(?:the\h+)?("# + measurePattern + #")\h+(?:of\h+)?)?"# + label
        let denial = #"^(?:(?:do not|don['’]t|never) use|ignore|disregard)\h+(?:the\h+)?("# +
            measurePattern + #")\h+(?:of\h+)?"# + label + #"(?:\h+(?:on screen|in the (?:video|caption)))?$"#
        let change = #"^(?:replace|swap|change)\h+"# + original + #"\h+(?:with|for|to)\h+"# + dose + "$"
        let revision = "^" + original + #"\h+should be\h+"# + dose + #"(?:\h+(?:instead of|rather than|not)\h+"# + dose + ")?$"
        let quantity = #"^(?:the\h+)?(?:(?:right|correct)\h+)?(?:amount|dose)\h+(?:of|for)\h+"# +
            label + #"\h+is\h+"# + dose + "$"
        func amount(_ field: String) -> RecipePortion? {
            if let value = cardinalValue(field.lowercased()) { return .init(name: "", amount: Double(value)) }
            let value = field + " ingredient"
            guard let portion = listedAmount(value) ?? portion(value, standalone: false),
                  portion.name == "ingredient", portion.amount != nil else { return nil }
            return portion
        }
        let line = comparisonText(row.recipeTrim)
            .recipeReplacing(#"(?i)^(?:correction|edit|update|typo)\h*:\h*|[.!]+$"#, with: "")
        var fields = line.recipeGroups(denial)
        if fields.isEmpty { fields = line.recipeGroups(change) }
        if fields.isEmpty { fields = line.recipeGroups(revision) }
        if fields.isEmpty {
            let stated = line.recipeGroups(quantity)
            if stated.count == 2 { fields = [""] + stated }
        }
        guard fields.count >= 2 else { return nil }
        let name = ingredientIdentity(fields[1])
        let matches = listed.filter { ingredientIdentity($0.name) == name }
        guard matches.count == 1, let prior = matches.first, prior.amount != nil, !prior.unit.isEmpty else { return nil }
        func matchesPrior(_ item: RecipePortion) -> Bool {
            item.unit.isEmpty ? item.amount == prior.amount : agrees(item, prior, approximate: false)
        }
        if !fields[0].isEmpty {
            guard let old = amount(fields[0]), matchesPrior(old) else { return nil }
        }
        if fields.count > 2 {
            guard let revised = amount(fields[2]), !matchesPrior(revised) else { return nil }
        }
        if fields.count == 4, !fields[3].isEmpty {
            guard let old = amount(fields[3]), matchesPrior(old) else { return nil }
        }
        return prior.name
    }

    /// Compare a measured noun inside a longer direction even when it
    /// cannot supply a whole method step. Never use it to edit the draft.
    private static func unrepresentedDose(_ block: String, in listed: [RecipePortion]) -> String? {
        let block = comparisonText(block)
        guard let measureStarts,
              measureStarts.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)) != nil else { return nil }
        // “Next … drop” is often a product release. An explicit
        // measured addition can still challenge an existing list.
        let text = block.recipeReplacing(#"(?i)\b(?:drop|throw|tip) in\h+(?="# + measurePattern + ")", with: "add ")
        for line in rows(text) {
            let matches = measureStarts.matches(in: line, range: NSRange(line.startIndex..., in: line))
            guard (1...12).contains(matches.count),
                  !line.recipeContains(#"\b(?:batch|bottle|makes?|yields?|servings?|per|nutrition|cart|orders?|buy|capacity|size|"# +
                      #"(?:next|second) (?:drink|cup|mug|glass)|tomorrow|yesterday)\b"#)
            else { continue }
            let starts = matches.compactMap { Range($0.range, in: line)?.lowerBound } + [line.endIndex]
            for (begin, end) in zip(starts, starts.dropFirst()) {
                let lead = String(line[..<begin]).recipeTrim
                guard !lead.isEmpty,
                      embeddedAction?.firstMatch(in: lead, range: NSRange(lead.startIndex..., in: lead)) != nil ||
                        lead.recipeContains(#"\b(?:sweeten|tip|finish|use|need|ingredient|secret|then|plus|using|adding|mixing|stirring|pouring|whisking|prefer)\b|"# +
                            #"\b(?:goes|comes|gets|takes|mine with|flavou?r with)$|^with$"#),
                      !lead.recipeContains(#"\b(?:if|or|suggest|could|would|might|cost|contains|has|consider\w*|people|they|others|menu|shopping)\b"#)
                else { continue }
                let extra = lead.recipeContains(#"\b(?:another|extra|additional)$"#)
                let scope = lead.recipeReplacing(#"(?i)\banother$|^for this version\b"#, with: "")
                guard !differentServing(scope + " " + line[begin...], []) else { continue }
                let phrase = String(line[begin..<end])
                    .recipeReplacing(#"(?i)(?:\h+(?:then|and|with|before|after|followed by|along with|plus|goes in)\b|,\h+).*$|[.!, +&]+$"#, with: "")
                let field = measurementField(phrase, isAction: true)
                guard let item = portion(field, standalone: false), item.amount != nil, statedMeasure(item),
                      kitchenIngredient(item.name) || item.name.recipeContains(#"\b(?:ginger|cloves?|vanilla)$"#),
                      !isServingMeasure(.init(name: item.name)) else { continue }
                let key = ingredientIdentity(item.name)
                let related = listed.filter {
                    let label = ingredientIdentity($0.name)
                    return label == key || label.hasSuffix(" " + key) || key.hasSuffix(" " + label)
                }
                if extra && related.count < 2 { return item.name.placeWords }
                let customary = ["cup", "oz", "fl oz"]
                if !related.contains(where: {
                    let units = [normalized(item.unit), normalized($0.unit)]
                    let conversion = units[0] != units[1] && units.contains(where: customary.contains)
                    return doseKey($0) == doseKey(item) || agrees($0, item, approximate: conversion || lead.recipeContains(approximate + "$"))
                }) { return item.name.placeWords }
            }
        }
        return nil
    }

    /// Adjacent frames can separate a label from its measure. The pair
    /// can justify review only. Never assign a quantity across images.
    private static func detachedIngredient(_ evidence: [SocialEvidence], in listed: [RecipePortion]) -> Bool {
        let frames = evidence.filter { $0.kind == .frame && $0.position >= 0 }.sorted { $0.position < $1.position }
        for (first, next) in zip(frames, frames.dropFirst()) where (1...4).contains(next.position - first.position) {
            guard first.text.utf8.count <= 80, next.text.utf8.count <= 80,
                  first.text.recipeTrim.recipeContains(#"^(?:(?:add|use|pour|mix|stir)(?: in)?\h+)?"# + measurePattern + #"(?:\h+of)?$"#) else { continue }
            let name = next.text.recipeTrim.recipeReplacing(#"(?i)^of\h+|[.!]+$"#, with: "")
            guard kitchenIngredient(name), plausibleName(name), !isServingMeasure(.init(name: name)) else { continue }
            let key = ingredientIdentity(name)
            if !listed.contains(where: {
                let label = ingredientIdentity($0.name)
                return label == key || label.hasSuffix(" " + key) || key.hasSuffix(" " + label)
            }) { return true }
        }
        return false
    }

    /// Some rows count the source of the ingredient or describe a
    /// measured kitchen portion. Compare only against the stated count.
    /// Juice from two fruits has no implied volume.
    private static func missingNestedDose(_ field: String, in listed: [RecipePortion]) -> Bool {
        guard field.count <= 100, field.recipeContains(#"\b(?:from|of)\b"#) else { return false }
        let line = field.trimmingCharacters(in: CharacterSet(charactersIn: ".! "))
            .replacingOccurrences(of: "(?i)" + action + #"\h+(?:(?:in|with)\h+)?"#, with: "", options: .regularExpression)
        let source = line.recipeGroups(#"^(?:the\h+)?([\p{L}]+(?:\h+\p{L}+){0,2})\h+(?:from|of)\h+(.+)$"#)
        let item: RecipePortion?
        if source.count == 2, kitchenIngredient(source[0]) || source[0].recipeContains(#"^(?:leaves|pulp)$"#) {
            item = portion(source[1], standalone: false)
        } else {
            let pair = line.recipeGroups(#"^(?:(?:a|an|one)\h+)?("# + measurePattern +
                                         #")\h+(?!a\h)"# + kitchenDose + #"\h+of\h+(.+)$"#)
            guard pair.count == 2 else { return false }
            item = portion(pair[0] + " " + pair[1], standalone: false)
        }
        guard let item, item.amount != nil else { return false }
        return !listed.contains {
            ingredientIdentity($0.name) == ingredientIdentity(item.name) && doseKey($0) == doseKey(item)
        }
    }

    /// Instructions for making a measured ingredient cannot silently
    /// become the serving method when the preparation is still unlinked.
    private static func unlinkedMethod(_ line: String, in listed: [RecipePortion]) -> Bool {
        guard line.recipeContains(preparationType),
              let match = measureStarts?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              (3...120).contains(match.range.location), let start = Range(match.range, in: line)?.lowerBound
        else { return false }
        let lead = String(line[..<start]).recipeTrim
        let prefix = lead.replacingOccurrences(
            of: #"(?i)(?:[:,]|\h+(?:with|using|from|by|(?:is |was )?made|needs?|requires?|calls? for)\b).*$"#,
            with: "", options: .regularExpression)
        guard prefix != lead || lead.recipeContains(preparationLead) else { return false }
        let names = Set(listed.filter { $0.componentID == nil }.flatMap(references))
        guard let heading = Preparation(prefix, written: true, references: names) else { return false }
        return names.contains(heading.name.placeWords)
    }

    /// A card may still look complete after a damaged row drops out.
    /// Require one closed ingredient list, the same title and at least
    /// two matching doses. Never pair neighboring lines or change a dose.
    private static func skippedCardRow(_ draft: RecipeImport, caption: String, in evidence: [SocialEvidence]) -> Bool {
        let part = draft.drink
        guard draft.warnings.count == 1, draft.components.isEmpty, part.tools == nil,
              part.alternatives == nil, part.yield.isEmpty, (2...32).contains(part.items.count) else { return false }
        let title = part.name.placeWords
        let listed = Dictionary(grouping: part.items, by: { ingredientIdentity($0.name) })
        let blocks = [caption] + evidence.map(\.text)
        cards: for (index, text) in blocks.enumerated() where text.utf8.count <= 3200 {
            let visual = index > 0 && evidence[index - 1].kind != .speech
            let fields = text.split(maxSplits: 40, whereSeparator: \.isNewline)
            guard fields.count > part.items.count + 2, fields.count <= 40,
                  String(fields[0]).placeWords == title else { continue }
            let lines = fields.dropFirst().map { String($0).recipeTrim }
            guard let end = lines.firstIndex(where: { isInstruction($0) || $0.recipeContains(methodHeading) }),
                  end > part.items.count, end <= 34 else { continue }
            // A qualifier or alternative can make an entire measured row
            // unreadable. Count distinct lines, without guessing the dose.
            let amounts = lines.prefix(end).filter { $0.recipeContains(measurePattern) && !$0.recipeContains(servingSize) }
            let extraRow = Set(amounts.map(\.placeWords)).count > part.items.count
            var matches = Set<String>()
            var missing = false
            var unmatchedDose = false
            var interiorDose = false
            for line in lines.prefix(end) where !line.recipeContains(listHeading) {
                guard line.utf8.count <= 120 else { continue cards }
                if let item = listedAmount(line), item.amount != nil, !item.unit.isEmpty,
                   !invalidQuantity(item), plausibleName(item.name) {
                    let key = ingredientIdentity(item.name)
                    if listed[key]?.contains(where: { doseKey($0) == doseKey(item) }) == true {
                        matches.insert(key)
                        if unmatchedDose { interiorDose = true }
                    } else if missingDose(item, in: part.items, instruction: false) {
                        missing = true
                    }
                } else if plausibleName(line), kitchenIngredient(line) {
                    let key = ingredientIdentity(line)
                    if !listed.keys.contains(where: { $0 == key || $0.hasSuffix(" " + key) || key.hasSuffix(" " + $0) }),
                       !isServingMeasure(.init(name: key)) { missing = true }
                } else if visual, line.recipeContains(#"^[½¼¾⅓⅔⅛⅜⅝⅞]\d{1,3}$"#) ||
                            line.recipeContains(#"^(?:[a-z]|[\d½¼¾⅓⅔⅛⅜⅝⅞]*[*/%])\h+"# + unit + #"\.?$"#) ||
                            line.recipeContains(#"^(?:[\d½¼¾⅓⅔⅛⅜⅝⅞/ ]{1,10}|[\p{S}#*%])\h+(?:\d[a-z]{1,3}|[a-z]\d[a-z]?)$"#) {
                    // A damaged unit or an isolated symbol in the amount
                    // column can hide a row. Do not infer its quantity.
                    missing = true
                } else if line.recipeContains("^" + measurePattern + #"\.?$"#) ||
                            line.recipeContains(#"^(?:\d+/\d+|[½¼¾⅓⅔⅛⅜⅝⅞])$"#) {
                    if !matches.isEmpty { unmatchedDose = true }
                } else if extraRow, line.recipeContains(measurePattern) {
                    missing = true
                } else if !line.recipeContains("^" + numericMeasure + #"\h*\p{L}{0,3}$"#),
                          !line.recipeContains("^" + unit + "$") {
                    continue cards
                }
            }
            if matches.count >= 2, missing || (interiorDose && matches.count == listed.count) { return true }
        }
        return false
    }

    private static func heading(_ draft: RecipeImport) -> String {
        let raw = draft.drink.name.socialTitleText
        return (title(raw, namedServing: false)?.name ?? raw).ingredientKey
            .replacingOccurrences(of: #"^(?:our|my|the) "#, with: "", options: .regularExpression)
    }

    // A number word is allowed in a card name when the whole title
    // matches. Keep actual measures, instructions and list labels in
    // the current card. Other unidentified headings clear the scope.
    private static func cardScope(_ line: String, in titles: [String], collection: String?) -> [Int]? {
        guard !line.contains(where: \.isNumber), !line.recipeContains(listHeading),
              !line.recipeContains(methodHeading), !isInstruction(line), !line.recipeContains(cardYield) else { return nil }
        let containsNumber = line.recipeContains(number)
        let name = title(line, namedServing: false)?.name ?? line
        let matches = targets(name, in: titles, collection: collection, allowSuffix: !containsNumber)
        return matches.isEmpty && (containsNumber || SocialPhotoRecipes.isCardNote(line, afterTitle: true)) ? nil : matches
    }

    struct Correction: Hashable {
        let text: String
        let targets: Set<Int>
        // A directed row is checked here as a whole, before the ordinary
        // portion reader can split its sentences and lose their subjects.
        var directedRow: String?
    }

    private static let correctionBreak = try? NSRegularExpression(
        pattern: #"(?i)[;!?]\h*|\.\h+(?!oz\b)|,\h+|\h+(?:and|but)\h+"#)

    /// Keep each explicit subject attached to its own dose. An unlabeled
    /// correction still belongs to its slide, or to all plausible lists.
    static func correctionTargets(_ recipes: [RecipeImport], caption: String, evidence: [SocialEvidence],
                                  collection: String?, cue: String, hasDose: (String) -> Bool) -> [Correction] {
        let all = Set(recipes.indices)
        let titles = recipes.count > 1 ? recipes.map(heading) : []
        var names = [String: Set<Int>]()
        for (i, title) in titles.enumerated() {
            names[title.placeWords, default: []].insert(i)
            if let collection, title.hasSuffix(" " + collection.ingredientKey) {
                let short = String(title.dropLast(collection.ingredientKey.count + 1)).placeWords
                names[short, default: []].insert(i)
            }
        }
        let labels = names.keys.filter { !$0.isEmpty }.map { $0.components(separatedBy: " ") }
            .sorted { $0.count > $1.count }

        func subjects(_ line: String) -> Set<Int>? {
            // A known title may be a prefix of a different preparation.
            // Keep field boundaries while normalizing punctuation in names.
            let words = line.components(separatedBy: CharacterSet(charactersIn: ",;.!?"))
                .flatMap { $0.placeWords.components(separatedBy: " ") + [""] }
            var found = Set<Int>()
            var partial = false
            var lastEnd = -1
            for i in words.indices where i >= lastEnd {
                // A conjunction only extends a list of adjacent titles.
                // It cannot turn a later ingredient into a second subject.
                let linked = i > 0 && (["in", "into", "for"].contains(words[i - 1]) ||
                    (i - 1 == lastEnd && ["and", "or"].contains(words[i - 1])))
                let initial = i == 0 || (i == 1 && ["correction", "typo", "edit"].contains(words[0]))
                guard linked || initial else { continue }
                let start = ["my", "our", "an", "a", "the", "that", "this"].contains(words[i]) ? i + 1 : i
                guard let match = labels.first(where: { words[start...].starts(with: $0) }),
                      linked || match.count > 1 else { continue }
                let end = start + match.count
                // “Only” can close a subject at a field boundary. Inside a
                // longer name it cannot turn a prefix into a known card.
                if end < words.count, !words[end].isEmpty, words[end].first?.isNumber != true,
                   !words[end...].starts(with: ["only", ""]),
                   !["and", "or", "use", "add", "needs", "takes", "is", "was", "should", "not", "instead"].contains(words[end]) {
                    partial = partial || linked
                    continue
                }
                lastEnd = end
                found.formUnion(names[match.joined(separator: " ")] ?? [])
            }
            if partial || !found.isEmpty { return found }
            let directed = measurement(line, for: titles, collection: collection).targets
            if !directed.isEmpty { return Set(directed) }
            // An explicitly named, absent preparation is not an anonymous
            // correction to every other card in the collection.
            if let collection, let name = line.recipeGroups(#"\b(?:for|in|into)\h+([\p{L}\p{M} &'’-]{2,75})\h+"# +
                NSRegularExpression.escapedPattern(for: collection) + #"(?=(?:\h+only)?\h*(?:[.,;:!?]|$))"#).first,
               !["this", "that", "the", "our", "my", "your"].contains(name.placeWords) { return [] }
            return nil
        }

        var result = [Correction]()
        let blocks = [(caption, false)] + evidence.map { ($0.text, $0.kind == .slide) }
        for (text, card) in blocks where text.recipeContains(cue) {
            var scope = [Int]()
            for row in text.split(whereSeparator: \.isNewline) {
                guard !Task.isCancelled else { return [] }
                let raw = String(row), line = raw.recipeTrim
                guard line.recipeContains(cue) else {
                    if card, !titles.isEmpty, let indices = cardScope(line, in: titles, collection: collection) {
                        scope = indices
                    }
                    continue
                }
                guard !titles.isEmpty, let named = subjects(line) else {
                    result.append(.init(text: raw, targets: scope.isEmpty ? all : Set(scope)))
                    continue
                }
                // Split only between two independently named measures.
                // Otherwise preserve the joint statement for review.
                var start = line.startIndex
                var remaining = named
                if line.utf8.count <= 1024, let correctionBreak {
                    let cuts = correctionBreak.matches(in: line, range: NSRange(line.startIndex..., in: line))
                        .compactMap { Range($0.range, in: line) }
                    let ends = cuts.map(\.lowerBound).filter { ".!?;".contains(line[$0]) }
                    for span in cuts.prefix(16) where span.lowerBound > start {
                        let sentence = ends.contains(span.lowerBound)
                        // A conjunction can join titles with a shared dose.
                        // A later sentence cannot supply the missing pair.
                        if !sentence, let end = ends.first(where: { $0 > span.lowerBound }) {
                            let nearby = String(line[span.upperBound..<end])
                            guard hasDose(nearby), subjects(nearby) != nil else { continue }
                        }
                        let left = String(line[start..<span.lowerBound]), right = String(line[span.upperBound...])
                        guard hasDose(left), hasDose(right), let before = subjects(left), let after = subjects(right),
                              before.union(after) == remaining || sentence else { continue }
                        result.append(.init(text: left, targets: before, directedRow: raw))
                        start = span.upperBound
                        remaining = after
                    }
                }
                result.append(.init(text: String(line[start...]), targets: remaining, directedRow: raw))
            }
        }
        return result
    }

    static func checkReadings(in result: inout SocialFindings, evidence: [SocialEvidence], caption: String = "",
                              allowDirectionAdditions: Bool = false) {
        result.earlierCardItems = nil
        guard !result.recipes.isEmpty else { return }
        let before = result.recipes.map(\.warnings)
        let collection = result.recipes.count > 1 ? evidence.first.flatMap {
            $0.kind == .slide ? SocialPhotoRecipes.collectionKind(caption, cover: $0.text) : nil
        } : nil
        defer {
            if result.recipes.count == 1 {
                SocialReader.checkCorrections(in: &result, evidence: evidence, collection: collection)
            }
            for index in result.recipes.indices {
                preferMeasuredPortions(in: &result.recipes[index])
                checkInformalPortions(in: &result.recipes[index])
            }
            if result.recipes.map(\.warnings) != before {
                result.captionRecipe = nil
                result.draftSource = nil
            }
        }
        checkNestedPreparations(in: &result, evidence: evidence)
        // A structured card can bypass ordinary title detection. Use
        // the same invitation grammar only on a single measured drink.
        if result.recipes.count == 1, result.recipes[0].components.isEmpty, result.recipes[0].hasMeasuredParts {
            let name = result.recipes[0].drink.name
            if let offered = invitationTitle(name) {
                result.recipes[0].drink.name = offered
                if result.recipes[0].warnings.isEmpty {
                    result.recipes[0].warn("Check the drink name against the post.")
                }
            } else if name.recipeContains(#"\b(?:i|we|you)\h+(?:\p{L}+(?:ed|ing)|am|are|made)\h+|^\p{L}+(?:ed|ing) with (?:this|my|our)\h+"#) ||
                name.recipeContains(#"^(?:(?:for|in) (?:a|the|your|this)\h+|part (?:\d+|"# + cardinal + ")$)") {
                result.recipes[0].warn("Check the drink name against the post.")
            }
        }
        var unlisted = Set<Int>()
        // The list and the method are independent readings even when
        // they arrived in the same caption. Keep batch and serving apart.
        for index in result.recipes.indices {
            let draft = result.recipes[index]
            // An extra heading immediately before a linked batch may
            // have been read as the serving's final instruction. Preserve
            // the text for review without signing off on the method.
            if !draft.selected.isEmpty, let end = draft.drink.steps.last, !isInstruction(end),
               end.recipeContains(#"\brecipe\s*:?$"#) || Observations.isStandaloneHeading(end) {
                result.recipes[index].warn(preparationWarning)
            }
            for part in [draft.drink] + draft.selected {
                if needsMethodReview(part) {
                    result.recipes[index].warn("Check the preparation steps in the original post.")
                }
                if draft.asComponent || part.id != draft.drink.id {
                    let name = part.name.placeWords
                    if name.contains(" "), part.items.contains(where: { references($0).contains(name) }) {
                        result.recipes[index].warn(preparationWarning)
                    }
                }
                for step in part.steps where step.recipeContains(number) || mentionsShots(step) {
                    let field = measurement(step, for: [part.name.ingredientKey]).text
                    let command = isInstruction(field)
                    if unlinkedMethod(field, in: part.items) { result.recipes[index].warn(preparationWarning) }
                    for item in quantities(field, isAction: command) {
                        check(item, against: part.items, in: &result.recipes[index])
                        // A second measured list can be swallowed by the
                        // first method. Compare abbreviated names locally
                        // before treating a dose as a separate serving.
                        guard part.id == draft.drink.id, item.amount != nil, statedMeasure(item),
                              !invalidQuantity(item), !isServingMeasure(RecipePortion(name: item.name)) else { continue }
                        let key = ingredientIdentity(item.name)
                        guard !part.items.contains(where: { ingredientIdentity($0.name) == key }) else { continue }
                        let aliases = part.items.filter { ingredientIdentity($0.name).hasSuffix(" " + key) }
                        if aliases.count == 1, let prior = aliases.first {
                            var comparison = item
                            comparison.name = prior.name
                            check(comparison, against: aliases, in: &result.recipes[index])
                            continue
                        }
                        if missingDose(item, in: part.items, instruction: command) {
                            result.recipes[index].warn(unlistedMeasureWarning)
                        }
                        if draft.asComponent || !command || unlisted.contains(index) || references(item).contains(part.name.placeWords) {
                            result.recipes[index].warn(preparationWarning)
                        }
                        unlisted.insert(index)
                    }
                }
            }
        }
        checkSeparatePreparations(&result.recipes, unlisted: unlisted)
        guard !evidence.isEmpty || (result.recipes.count == 1 && !caption.isEmpty),
              evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(0, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return }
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
                var earlier: [RecipePortion]?
                compareServingList(evidence, caption: caption, draft: &result.recipes[0], earlierCard: &earlier)
                flagConflicts(in: &result.recipes[0], evidence: evidence, checkingCaption: caption)
                if allowDirectionAdditions, !result.incomplete, result.cafes.isEmpty, before.count == 1 {
                    compareServingDirections(evidence, caption: caption, draft: &result.recipes[0])
                }
                let draft = result.recipes[0]
                if draft.components.isEmpty, !draft.asComponent, draft.drink.alternatives == nil,
                   draft.warnings.isEmpty || (draft.warnings.count == 1 && (result.draftSource != nil || result.captionRecipe != nil)) {
                    var checked = Set<String>()
                    let readings = ordered(evidence)
                    for (index, text) in ([caption] + readings.map(\.text)).enumerated() where checked.insert(text).inserted {
                        if let label = revisedPortion(text, in: draft.drink.items),
                           index == 0 || !conditionalDose(readings[index - 1], among: readings) {
                            // Give the ordinary correction reader first chance to
                            // describe both measures. Emit just one review note.
                            SocialReader.checkCorrections(in: &result, evidence: [], caption: text)
                            if result.recipes[0].warnings == draft.warnings {
                                result.recipes[0].warn("Check the amount of \(label) against the original post.")
                            }
                            break
                        }
                        if let label = unrepresentedDose(text, in: draft.drink.items) {
                            result.recipes[0].warn("Check the amount of \(label) against the original post.")
                            break
                        }
                    }
                    if result.recipes[0].warnings == draft.warnings, detachedIngredient(evidence, in: draft.drink.items) {
                        result.recipes[0].warn(unlistedMeasureWarning)
                    }
                }
                if result.draftSource != nil, !result.incomplete, result.cafes.isEmpty,
                   skippedCardRow(result.recipes[0], caption: caption, in: evidence) {
                    result.recipes[0].warn("Check the ingredient list against the original post.")
                }
                if result.draftSource == .narration, result.recipes[0].warnings == before.first {
                    result.earlierCardItems = earlier
                }
            }
            return
        }

        // Keep the heading local to its card or utterance. A dose without
        // a title can challenge every matching list but cannot insert,
        // remove or move an ingredient or step in any of them.
        let directed = SocialReader.checkCorrections(in: &result, evidence: evidence, collection: collection)
        let titles = result.recipes.map(heading)
        let lists = result.recipes.map { $0.drink.items + $0.selected.flatMap(\.items) }
        var seen = Set<String>()
        for block in ordered(evidence) where seen.insert(block.text).inserted && block.text.recipeContains(number) {
            var scope: [Int] = []
            let ordinary = directed.isEmpty ? block.text : block.text.split(whereSeparator: \.isNewline)
                .filter { !directed.contains(String($0)) }.joined(separator: "\n")
            for line in rows(ordinary) {
                if line.recipeContains(listHeading) || line.recipeContains(methodHeading) { continue }
                if let indices = cardScope(line, in: titles, collection: collection) {
                    scope = indices
                    continue
                }
                let field = measurement(line, for: titles, collection: collection)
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
