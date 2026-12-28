#if DEBUG
import Foundation

/// Text supplied during this share only. There is deliberately no Codable
/// conformance. Never copy a provider payload into the deferred work queue.
struct SocialHostEvidence: Sendable {
    let caption: String
    let evidence: [SocialEvidence]
    let incomplete: Bool

    var extendedTitle: SocialEvidence? {
        evidence.first { $0.kind == .slide && $0.position == 0 && $0.text.count > 200 }
    }

    /// Keep the existing place search boundary. An extended title can
    /// supply its first complete place label, never an extra address.
    var placeEvidence: [SocialEvidence] {
        guard extendedTitle != nil else { return evidence }
        return evidence.compactMap { block in
            guard block.kind == .slide, block.position == 0 else { return block }
            let line = String(block.text.recipeTrim.prefix(while: { !$0.isNewline })).recipeTrim
            guard String(block.text.prefix(200)).recipeTrim.hasPrefix(line),
                  !SocialReader.labelledTitle(line).isEmpty else { return nil }
            return .init(kind: .slide, position: 0, text: line)
        }
    }

    func read(source: String) -> SocialFindings {
        var result = SocialReader.read(source: source, caption: caption, supplemental: placeEvidence)
        guard let label = extendedTitle else { return result }
        let notices = SocialReader.rejections(caption, evidence)
        notices.apply(to: &result)
        result.incomplete = true
        guard !notices.recipes else { return result }
        Self.includeTitleRecipe(label, source: source, in: &result)
        SocialRecipeDrafts.checkReadings(in: &result, evidence: evidence, caption: caption)
        notices.apply(to: &result)
        return result
    }

    /// Review a complete labelled serving on its own. Never splice the
    /// end of a title onto a different recipe or send its rows to Maps.
    static func includeTitleRecipe(_ label: SocialEvidence, source: String, in result: inout SocialFindings) {
        if result.recipes.isEmpty,
           let title = SocialRecipeDrafts.explicitTitle(String(label.text.recipeTrim.prefix(while: { !$0.isNewline }))) {
            let isolated = SocialReader.read(source: source, caption: label.text.recipeTrim)
            if isolated.recipes.count == 1, var recipe = isolated.recipes.first, recipe.hasMeasuredParts,
               recipe.drink.name.placeWords == title.placeWords {
                recipe.sourceText = ""
                recipe.pendingText = nil
                recipe.warn(SocialRecipeDrafts.mediaWarning)
                result.recipes = [recipe]
                result.captionRecipe = nil
                result.draftSource = nil
                result.earlierCardItems = nil
            }
        }
    }
}

extension String {
    /// Work in whole characters. A variation selector in a decorative
    /// emoji can be an alphanumeric Unicode scalar on its own.
    var socialTitleText: String {
        guard let first = firstIndex(where: { $0.isLetter || $0.isNumber }),
              let last = lastIndex(where: { $0.isLetter || $0.isNumber }) else { return "" }
        return String(self[first...last])
    }
}

/// All of this is transient. Keep the publisher's track, local speech and
/// visible spellings separate until the point where each is interpreted.
struct SocialPostEvidence: Sendable {
    let frames: [SocialEvidence]
    let audio: [SocialEvidence]
    let subtitles: [SocialEvidence]
    let notices: SocialReader.Rejections
    private(set) var blocks: [SocialEvidence] = []
    private(set) var truncated = false

    init(caption: String, media: [SocialEvidence], cues: [SocialEvidence],
         cover: String? = nil, description: String? = nil, additionalDescription: String? = nil,
         noticeContext: [SocialEvidence] = [], taggedBusiness: String? = nil) {
        let limit = Int(SocialPublicPost.maxSeconds)
        func ordered(_ input: [SocialEvidence], _ kind: SocialEvidence.Kind) -> [SocialEvidence] {
            input.filter { $0.kind == kind && (0...limit).contains($0.position) && !$0.text.isEmpty }
                .sorted { $0.position < $1.position }
        }
        frames = ordered(media, .frame)
        let recordings = ordered(media, .speech)
        audio = recordings.filter { $0.channel == nil || $0.channel == .spoken || $0.channel == .dictation }
        let embedded = recordings.filter { $0.channel == .timed }
        let published = ordered(cues, .speech).filter { $0.channel != .noticeOnly }
        subtitles = published.isEmpty ? embedded : published
        // Never splice a translated or conflicting subtitle into a
        // published track. A disagreement can still veto a suggestion.
        let competing = !published.isEmpty && !embedded.isEmpty && !published.elementsEqual(embedded) {
            $0.position == $1.position && $0.text == $1.text
        }
        let discarded = (competing ? embedded : []) + (recordings + cues).filter { $0.channel == .noticeOnly }

        // A long utterance, a repeated card, a footer or the last
        // subtitle can contain the only warning. Check before filtering,
        // deduplication and ranking. Only the two decisions flow forward.
        let details = [cover, description, additionalDescription].compactMap { text in
            text.map { SocialEvidence(kind: .frame, position: 0, text: $0, isSupportingDetail: true) }
        }
        let visible = details + frames + subtitles + audio
        let included = SocialReader.rejections(caption, visible, fragment: true)
        if discarded.isEmpty {
            notices = included
        } else {
            // A street can be on the sign or in the share while only
            // a different track says whose home it is. Compare everything
            // for vetoes before dropping the disputed words. Never feed
            // that combination to recipe extraction or directory search.
            let related = SocialReader.rejections(caption, noticeContext + visible + discarded,
                                                  taggedBusiness: taggedBusiness, fragment: true)
            let separate = SocialReader.rejections(caption, discarded, taggedBusiness: taggedBusiness, fragment: true)
            notices = included.including(related).including(separate)
        }

        // Deduplicate whole observations, preserving decimals, units and
        // repeated lines inside one observation. Never join different frames.
        var seen = Set<String>()
        var input = [SocialEvidence]()
        var dropped = !discarded.isEmpty
        func add(_ item: SocialEvidence) {
            var rows = [String]()
            var size = 0
            func flush() {
                guard !rows.isEmpty else { return }
                let text = rows.joined(separator: "\n")
                // A title or dose repeated in both recordings is necessary
                // to understand each of them independently. Do not give
                // the first transcript ownership of the other's words.
                let track: String
                switch item.channel {
                case .spoken, .dictation: track = "spoken"
                case .timed: track = "timed"
                case .noticeOnly: return
                case nil: track = item.kind.rawValue
                }
                let key = track + " " + text.lowercased()
                if seen.insert(key).inserted {
                    input.append(.init(kind: item.kind, position: item.position, text: text, channel: item.channel,
                                       isSupportingDetail: item.isSupportingDetail))
                }
                size = 0
                rows.removeAll(keepingCapacity: true)
            }
            // Preserve paragraph breaks on cards. Removing an empty
            // row can bind a shop name to an unrelated street below it.
            var separated = false
            // Speech can arrive as a single long utterance. Keep complete
            // sentences at the same timestamp. Never cut through a number
            // or turn part of an oversized unbroken line into a fact.
            let text: String
            if item.kind == .speech, item.text.utf8.count > 900, item.text.utf8.count <= RecipeReader.limit {
                text = item.text.replacingOccurrences(
                    of: #"(?<!\bSt\.)(?<!\bMt\.)(?<!\bFt\.)(?<=[.?!。！？])\h+"#, with: "\n", options: .regularExpression)
            } else {
                text = item.text
            }
            for row in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
                let line = String(row).recipeTrim
                guard !line.isEmpty, !SocialVisualEvidence.isInterfaceLabel(line) else {
                    separated = item.kind != .speech
                    continue
                }
                let bytes = line.utf8.count
                guard bytes <= 900 else { dropped = true; separated = true; continue }
                if size + bytes + 1 + (separated ? 1 : 0) > 1600 { flush() }
                if separated && !rows.isEmpty { rows.append(""); size += 1 }
                separated = false
                rows.append(line)
                size += bytes + 1
            }
            flush()
        }
        // An accessibility description is supporting text. It is never
        // evidence of a decoded frame, a checked movie, or an address tag.
        // A matching decoded frame owns the timestamp. Deduplicating
        // against an earlier preview must not throw that frame away.
        let actual = Set(frames.map { $0.text.recipeTrim.lowercased() })
        for item in details where !item.text.isEmpty && !actual.contains(item.text.recipeTrim.lowercased()) {
            add(item)
        }
        for item in frames { add(item) }
        for item in Self.phrases(subtitles, channel: .timed) { add(item) }
        for item in Self.phrases(audio, channel: .spoken) { add(item) }

        // Keep the downstream reader's block and 32 KiB limits.
        // A busy menu must not crowd out a last instruction or the narration.
        var remaining = RecipeReader.limit - caption.utf8.count
        if input.count > SocialEvidence.blockLimit || input.reduce(0, { $0 + $1.text.utf8.count }) > remaining {
            let ranked = input.enumerated().map { index, item -> (Int, Int) in
                var score = item.kind == .speech ? 2 : 0
                if item.position <= 6 || index == input.count - 1 { score += 1 }
                if item.text.recipeContains(#"📍|(?:^|\s)(?:location|address|ingredients?|recipe|directions?)\s*:|\d\s*(?:ml|oz|g|tsp|tbsp|cups?|shots?)\b"#) ||
                    SocialCafeTag.hasCoffeeContext(item.text) || item.text.hasRecipeAction { score += 4 }
                return (index, score)
            }
            var keep = IndexSet()
            for (index, _) in ranked.sorted(by: { $0.1 > $1.1 }) {
                let size = input[index].text.utf8.count
                if keep.count < SocialEvidence.blockLimit && size <= remaining {
                    remaining -= size
                    keep.insert(index)
                }
            }
            input = keep.map { input[$0] }
            dropped = true
        }
        blocks = input
        truncated = dropped
    }

    /// Join a split phrase within one recording. Preserve timestamps and
    /// pause boundaries so another step or language cannot finish it.
    private static func phrases(_ source: [SocialEvidence], channel: SocialEvidence.Channel) -> [SocialEvidence] {
        var result = [SocialEvidence]()
        var previous = 0
        var lastText = ""
        for item in source {
            let text = spokenClauses(item.text.recipeTrim)
            guard !text.isEmpty else { continue }
            // A repeated cue at the same instant is not a continuation.
            if item.position == previous && text == lastText { continue }
            if let last = result.last, item.position - previous <= 4, item.position - last.position <= 10,
               last.text.utf8.count + text.utf8.count < 512, mayContinue(last.text, with: text) {
                result[result.count - 1] = .init(kind: .speech, position: last.position, text: last.text + " " + text, channel: channel)
            } else {
                result.append(.init(kind: .speech, position: item.position, text: text, channel: channel))
            }
            previous = item.position
            lastText = text
        }
        return result
    }

    /// A single timed cue may cover several instructions. Keep list and
    /// decimal commas and split only before a new preparation action.
    /// Preserve the original utterance separately for place matching.
    private static func spokenClauses(_ text: String) -> String {
        guard text.utf8.count <= 900, text.contains(", ") else { return text }
        let pieces = text.components(separatedBy: ", ")
        guard pieces.count <= 32,
              pieces.lazy.filter({ SocialRecipeDrafts.isInstruction($0) }).prefix(2).count == 2
        else { return text }
        return pieces.dropFirst().reduce(pieces[0]) { prior, next in
            prior + (SocialRecipeDrafts.isInstruction(next) ? "\n" : ", ") + next
        }
    }

    /// Consecutive cues frequently split a sentence mid-measure. They
    /// can also be a list in which each cue is already a complete row.
    /// Keep a named preparation separate from its measured ingredients.
    private static func mayContinue(_ prior: String, with next: String) -> Bool {
        guard !next.hasRecipeAction, !prior.recipeContains(#"[.!?。！？]$"#) else { return false }
        // Keep a new stop's ordinal out of the previous locality. A
        // missing full stop is common between a heading and the first cue.
        if next.recipeContains(#"^(?:(?:our|my|the) )?(?:first|second|third|next|last|final) (?:coffee )?stop\b"#),
           SocialCafeTag.hasCoffeeContext(prior) { return false }
        if SocialRecipeDrafts.separateMeasuredRows(prior, next) { return false }
        let dose = SocialRecipeDrafts.beginsMeasurement(next)
        guard dose || SocialRecipeDrafts.isInstruction(next) else { return true }
        if prior.recipeContains(#"(?:[,/+&]|\b(?:with|and|of|into|to|for|or|de|di|con|avec|et|y|e))\s*$"#) { return true }
        if SocialRecipeDrafts.beginsMeasurement(prior) { return false }
        guard !SocialRecipeDrafts.isInstruction(prior), prior.split(separator: " ").count <= 9 else { return true }
        let title = prior.socialTitleText
        return !title.recipeContains(SocialRecipeDrafts.preparationType + "$") &&
            !title.recipeContains(#"\b"# + SocialRecipeDrafts.preparation + "$") &&
            !title.recipeContains(SocialRecipeDrafts.drinkHeading)
    }
}

/// A measured line and a method can be in different channels and in a
/// different language from the phone. Keep the words as written. This
/// supplement recognizes parts of Romance-language cooking syntax. It
/// cannot translate, infer a conversion or make a draft eligible to file.
enum SocialMeasuredRecipe {
    private static let method = #"^(?:(?:despues|luego|ensuite|puis|depois|entao|poi|ora)[ ,]+)?"# +
        #"(?:mezcla|bate|licua|calienta|hierve|cuela|filtra|agrega|anade|vierte|pon|sirve|revuelve|remueve|"# +
        #"melang(?:e|er|ez)|fouett(?:e|er|ez)|ajout(?:e|er|ez)|vers(?:e|er|ez)|chauff(?:e|er|ez)|infus(?:e|er|ez)|serv(?:ir|ez)|"# +
        #"mistur(?:e|a|ar)|junt(?:e|a|ar)|aquec(?:a|er)|adicione|despeje|coloque|ferva|coe|sirva|bata|"# +
        #"mescol(?:a|ate|are)|aggiung(?:i|ete|ere)|vers(?:a|ate|are)|mont(?:a|ate|are)|scald(?:a|ate|are)|serv(?:i|ite|ire))\b"#
    private static let drink = #"^(?:cafe|caffe|cafes|cacao|cioccolata|chocolat|chocolate|the|te|cha|infusion|agua|acqua|eau|limonada|citronnade|latte|leche|lait|leite|batido|frappe|bebida|matcha|chai|espresso|cortado|cappuccino|capuchino|mocha|macchiato|sirope|jarabe|sirop|sciroppo|xarope)\b"#
    private static let batch = #"^(?:sirope|jarabe|sirop|sciroppo|xarope)\b"#

    static func hasDrinkHeading(_ name: String) -> Bool {
        !name.lowercased().hasPrefix("the ") && name.ingredientKey.recipeContains(drink)
    }
    private static let measure = try? NSRegularExpression(pattern:
        #"(?<![\p{L}\d/.,-])(\d+\h+\d+/\d+|\d+/\d+|\d{0,3}\h*[½¼¾⅓⅔⅛⅜⅝⅞]|\d{1,5}(?:[.,]\d{1,4})?)\h*"# +
        #"(ml|cl|dl|mg|kg|g|l|oz|shots?|gram(?:os?|as?|mes?|mi)|millilitres?|mililitros?|tazas?|tasses?|xícaras?|tazz(?:e|a|ine?)|cucharad(?:it)?as?|cuill[eè]res?(?: à (?:caf[eé]|soupe))?|cucchiai(?:n[oi]|o)?|colher(?:es)?(?: de (?:ch[aá]|sopa))?|pizcas?|pinc[eé]es?|pitadas?|gotas?|gouttes?|ramas?|feuilles?|doses?|"# +
        #"cub(?:os?|itos?|ett[oi]|es?)|rodajas?|rodelas?|fatias?|tranches?|fett[ae]|hojas?|folhas?|fogli[ae]|ramos?|brins?|rametti)\b"#,
        options: [.caseInsensitive])

    /// Use this same grammar for a detached amount on a labeled recipe
    /// card. A heading and a direction must support the same language
    /// family. Only a whole box can be used as a measure.
    static func localizedVisualAmounts(in rows: [String]) -> Set<Int> {
        guard (4...128).contains(rows.count), let measure, let heading = rows.first,
              heading.utf8.count <= 156, hasDrinkHeading(heading), !otherUse(heading),
              heading.recipeContains(#"\b(?:de|di|du|da|do|del|della|das|dos|des|con|com|avec|d['’])\b"#),
              rows.contains(where: { $0.utf8.count <= 512 && $0.ingredientKey.recipeContains(method) })
        else { return [] }
        return Set(rows.indices.filter { index in
            let text = rows[index]
            guard text.utf8.count <= 64, text.contains(where: \.isNumber) else { return false }
            let range = NSRange(text.startIndex..., in: text)
            return measure.firstMatch(in: text, range: range)?.range == range
        })
    }


    static func otherUse(_ title: String) -> Bool {
        let key = title.ingredientKey
        if key.recipeContains(#"\b(?:per il viso|para (?:el |o )?(?:pelo|cabello|rostro|piel|corpo|cabelo)|pour (?:le visage|les cheveux))\b"#) { return true }
        return key.recipeContains(#"^(?:pan|pao|galletas?|pastel|tarta|torta|bizcocho|sopa|soupe|pain|gateau|biscuits?|zuppa|pasta|bolo|ensalada)\b"#) &&
            !key.recipeContains(#"\b(?:latte|mocha|chai|shake|coffee|matcha|cold brew)\s*$"#)
    }

    static func refine(_ result: inout SocialFindings, source: String, caption: String, evidence: [SocialEvidence]) {
        guard result.recipes.count <= 1, result.recipes.first?.components.isEmpty != false,
              evidence.count <= SocialEvidence.blockLimit else { return }
        let text = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        guard text.utf8.count <= RecipeReader.limit, text.recipeContains(#"\d"#),
              text.recipeContains(#"\b(?:de|di|du|da|do|del|della|das|dos|des|con|com|avec|d['’])\b"#),
              !text.recipeContains(#"\d\h*(?:[-–—/]\h*$|[-–—]\h*\d|\h+(?:a|ou|o|entre)\h+\d)"#)
        else { return }
        var title = ""
        var opening: String?
        var items = [RecipePortion]()
        var steps = [String]()
        var seen = Set<String>()
        var disputes = [(RecipePortion, RecipePortion)]()
        let lines = text.split(whereSeparator: \.isNewline)
        guard lines.count <= 512 else { return }
        for raw in lines {
            let line = String(raw.prefix(while: { $0 != "#" && $0 != "@" }))
                .trimmingCharacters(in: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "½¼¾⅓⅔⅛⅜⅝⅞.!?")))
            guard !line.isEmpty, line.utf8.count <= 820, seen.insert(line.ingredientKey).inserted else { continue }
            let sentences = line.replacingOccurrences(of: #"(?<=[.!?;])\h+"#, with: "\n", options: .regularExpression)
            for phrase in sentences.split(separator: "\n") {
                let sentence = String(phrase).recipeTrim
                let instruction = sentence.ingredientKey.recipeContains(method)
                if instruction && !steps.contains(sentence) { steps.append(sentence) }
                if let measures = portions(in: sentence, instruction: instruction) {
                    for value in measures {
                        if let previous = items.first(where: { $0.name.ingredientKey == value.name.ingredientKey }) {
                            if previous.amount != value.amount || previous.unit.ingredientKey != value.unit.ingredientKey {
                                disputes.append((previous, value))
                            }
                        } else { items.append(value) }
                    }
                } else if !instruction, let heading = heading(sentence) {
                    if !title.isEmpty && title.ingredientKey != heading.ingredientKey { return }
                    title = heading
                } else if items.isEmpty && !instruction {
                    opening = sentence
                }
            }
            guard items.count <= 32, steps.count <= 24, disputes.count <= 4 else { return }
        }
        // A short heading can name the flavors instead of the beverage.
        // Both words must independently reappear in different measured
        // ingredients. A method and an identifiable drink base are still
        // required. Keep the writer's title and language.
        if title.isEmpty, let opening, !otherUse(opening),
           items.contains(where: { hasDrinkHeading($0.name) }) {
            let words = opening.ingredientKey.recipeGroups(#"^(\p{L}{3,24}) (?:y|e|et|con|avec|com) (\p{L}{3,24})$"#)
            if words.count == 2 && words[0] != words[1] {
                let matches = words.map { key in
                    items.indices.filter { items[$0].name.ingredientKey.split(separator: " ").contains(Substring(key)) }
                }
                if matches.allSatisfy({ $0.count == 1 }), matches[0] != matches[1] { title = opening }
            }
        }
        guard !title.isEmpty, items.count >= 2, !steps.isEmpty, let lead = lines.first,
              !otherUse(String(lead)) else { return }
        var warnings = [String]()
        for (first, other) in disputes {
            let warning = "Check \(other.name). The post mentions \(first.quantity) and \(other.quantity)."
            warnings.append(warning)
            // Even when the richer list cannot replace the original,
            // an exact conflicting portion still prevents quick approval.
            guard let original = result.recipes.first, original.drink.name.ingredientKey == title.ingredientKey,
                  original.drink.items.contains(where: { sameRow($0, first) || sameRow($0, other) }) else { continue }
            result.recipes[0].warn(warning)
            result.captionRecipe = nil
            result.draftSource = nil
        }
        var draft = RecipeImport(source: source, drink: RecipePart(name: title, items: items, steps: steps),
                                 asComponent: title.ingredientKey.recipeContains(batch))
        if let old = result.recipes.first {
            // Do not discard a row, a competing dose, or a linked method
            // in order to make a more compact version of the same facts.
            let measured = old.drink.items.filter { $0.amount != nil }
            var remaining = items
            for value in measured {
                // Reparse only the *same* quantity and ingredient. In
                // particular, two items can easily have the same amount.
                let raw = value.quantity + " " + value.name
                let previous = remaining.first(where: { sameRow(value, $0) }) ??
                    portions(in: raw, instruction: false)?.first ?? value
                guard let index = remaining.firstIndex(where: {
                    $0.amount == previous.amount && $0.unit.ingredientKey == previous.unit.ingredientKey &&
                    $0.name.ingredientKey == previous.name.ingredientKey
                }) else { return }
                remaining.remove(at: index)
            }
            // Recognizing a method does not mean every unit was parsed.
            // Split a unit out of an ingredient only if this is the same
            // complete list, in order, with no lost words or changed doses.
            if old.drink.hasMethod, remaining.isEmpty {
                guard old.drink.name.ingredientKey == title.ingredientKey,
                      old.drink.steps.joined(separator: " ").ingredientKey == steps.joined(separator: " ").ingredientKey,
                      old.drink.items.count == items.count, measured.contains(where: \.unit.isEmpty) else { return }
                draft = old
                for (index, item) in items.enumerated() {
                    guard sameRow(old.drink.items[index], item) else { return }
                    draft.drink.items[index].name = item.name
                    draft.drink.items[index].amount = item.amount
                    draft.drink.items[index].unit = item.unit
                }
                draft.drink.steps = steps
            }
            for step in old.drink.steps where !steps.contains(step) {
                if !steps.joined(separator: " ").ingredientKey.contains(step.ingredientKey) { return }
            }
            warnings.append(contentsOf: old.warnings)
        }
        draft.warn("Check the amounts and steps in the original language.")
        if items.contains(where: { $0.amount == nil }) { draft.warn(SocialRecipeDrafts.separatorWarning) }
        for warning in warnings { draft.warn(warning) }
        result.recipes = [draft]
        result.captionRecipe = nil
        result.draftSource = nil
    }

    private static func heading(_ line: String) -> String? {
        let name = line.replacingOccurrences(of: #"(?i)^(?:receta|receita|recette|ricetta)\h*(?::|de|di)\h*"#,
                                              with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\h+(?:para|antes|después|après|per|pra|depois|pour)\b.*$"#,
                                  with: "", options: .regularExpression)
            .socialTitleText
        guard name.count <= 66, name.split(separator: " ").count <= 9,
              hasDrinkHeading(name), !name.recipeContains(#"[\d()=:|/]|://|\b(?:shop|bar|casa|menu)\b"#)
        else { return nil }
        return name
    }

    private static func ingredient(_ text: String) -> String {
        text.recipeTrim.replacingOccurrences(of: #"(?i)^(?:(?:de|di|du|da|do|del|della|das|dos|des)\h+|d['’])"#,
                                             with: "", options: .regularExpression)
    }

    /// Compare the original number directly. Printed thirds lose precision.
    /// Require the connecting word for a unit inside the name, so an object
    /// such as a wooden cup cannot supply a serving measure.
    private static func sameRow(_ prior: RecipePortion, _ item: RecipePortion) -> Bool {
        guard prior.amount != nil else { return false }
        var unit = item.unit
        if item.amount == nil {
            // Reproduce the earlier decimal interpretation only to identify
            // its source row. Keep the literal and remove the numeric guess.
            guard prior.unit.isEmpty, let start = unit.firstIndex(where: \.isLetter),
                  SocialRecipeDrafts.hasAmbiguousScale(String(unit[..<start]).recipeTrim),
                  RecipePortion.parse(unit + " " + item.name).amount == prior.amount else { return false }
            unit = String(unit[start...])
        } else if prior.amount != item.amount { return false }
        if !prior.unit.isEmpty { return prior.unit == unit && ingredient(prior.name) == item.name }
        guard prior.name.hasPrefix(unit + " ") else { return false }
        let suffix = String(prior.name.dropFirst(unit.count)).recipeTrim
        return suffix != item.name && ingredient(suffix) == item.name
    }

    private static func portions(in sentence: String, instruction: Bool) -> [RecipePortion]? {
        guard let matches = measure?.matches(in: sentence, range: NSRange(sentence.startIndex..., in: sentence)),
              let first = matches.first, instruction || first.range.location == 0 else { return nil }
        var result = [RecipePortion]()
        let ns = sentence as NSString
        for (index, match) in matches.enumerated() {
            let start = NSMaxRange(match.range)
            let end = index + 1 < matches.count ? matches[index + 1].range.location : ns.length
            var name = ingredient(ns.substring(with: NSRange(location: start, length: end - start)))
            name = name.replacingOccurrences(of: #"(?i)(?:\h+(?:con|com|avec|y|e|et|en|per|até|hasta|dans|sul|a|al|sur)\b|[,;]).*$"#,
                                              with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            guard name.count >= 2, name.count <= 56, name.split(separator: " ").count <= 7,
                  !name.recipeContains(#"[\d/:=]|\b(?:minutes?|minutos?|secondes?|segundos?|paso|grados|precio|calories)\b"#)
            else { continue }
            let number = ns.substring(with: match.range(at: 1))
            if SocialRecipeDrafts.hasAmbiguousScale(number) {
                // The language of an instruction does not determine the
                // author's numeric convention. Preserve the printed text.
                result.append(RecipePortion(name: name, unit: ns.substring(with: match.range)))
            } else if let amount = RecipePortion.parse(number + " " + name).amount {
                result.append(RecipePortion(name: name, amount: amount, unit: ns.substring(with: match.range(at: 2))))
            }
        }
        return result
    }
}
#endif
