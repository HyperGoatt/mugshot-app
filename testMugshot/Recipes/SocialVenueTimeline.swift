#if DEBUG
import Foundation

/// A typed place tag is strong evidence for one storefront. A city or
/// district is only context. In a tour, match a title to the nearby speech
/// rather than treating every capitalized word or line as another stop.
enum SocialVenueTimeline {
    /// Resolve geographic roles once per post, separately from extracting
    /// business names. A typed city and a district in the narration are
    /// complementary. Two competing cities are not a location for a tour.
    private struct Geography {
        static let proper = #"(?:(?:St|Mt|Ft)\. )?\p{Lu}[\p{L}\p{M}’'-]{1,30}(?: (?:(?:de|del|la|las|dos|do|of|the) )?\p{Lu}[\p{L}\p{M}’'-]{1,30}){0,3}"#
        private static let location = try? NSRegularExpression(
            pattern: #"\b(?i:in|around|side of|heart of|if you (?:go|come) to|en|em|à|dans|im|nel) (?:(?:the|la|le|el|les) )?("# + proper + ")")
        private static let guide = try? NSRegularExpression(
            pattern: #"(?<![\p{L}@#._])("# + proper + #") (?i:coffee|cafe|espresso) (?i:guide|list|diary|crawl|stops?|spots?|tour|walk|run|shops|picks?)\b"#)
        private static let travel = try? NSRegularExpression(
            pattern: #"\b(?i:our|my|your|the|a) (?:\p{Ll}{2,14} )?("# + proper + #") (?i:trip|visit|itinerary|weekend|(?:walking )?route)\b"#)
        private static let seriesTitle = try? NSRegularExpression(
            pattern: #"^(?:(?:my|our|your|the|a|an|\d{1,2}) )?("# + proper + #") (?i:coffee|cafes?|espresso)\b"#)
        private static let destination = try? NSRegularExpression(
            pattern: #"\b(?i:visit(?:ing)?|travel(?:ling|ing)? to|go(?:ing)? to|com(?:e|ing) to) ("# + proper + ")")
        // Ranked guides have modifiers where a city could also appear.
        // Discard the entire run, including a modifier-only heading.
        private static let modifiers: Set<String> = [
            "a", "an", "the", "my", "our", "your", "few", "several", "many", "some", "one", "two", "three", "four", "five",
            "top", "good", "great", "best", "favorite", "favourite", "popular", "newest", "local", "recommended",
            "weekly", "monthly", "daily", "annual", "current", "recent"
        ]
        static let unrelated = try? NSRegularExpression(
            pattern: #"\b(?:work(?:ed|s|ing)? (?:at|in|for)|lived?|born|grew up|moved|used to|paid (?:for|by)|airport|residence|home address|(?:our|my|the) hotel|travel plans?|will be in|sponsor\w*|online|discount|contact|call me|meet me|shipping|pickup|school|my (?:place|house|family|friend))\b"#,
            options: [.caseInsensitive])
        private static let topics = try? NSRegularExpression(
            pattern: #"\b(?:cafes?|coffee|espresso|tea|bar|shops?|guide|list|stops?|spots?|tour|walk|visiting|finds|window|counter|bakery|place|breakfast|lunch|brunch|trip|morning|afternoon|weekend|hours?|(?:mon|tues|wednes|thurs|fri|satur|sun)day|cafeter[ií]a|desayuno)\b"#,
            options: [.caseInsensitive])

        var labels = [String: String]()
        var guides = [String: String]()
        var single: String? { labels.count == 1 ? labels.values.first : nil }
        var guideTown: String? { guides.count == 1 ? guides.values.first : nil }

        /// A regional heading can be followed by an explicit destination.
        /// An otherwise unlabeled capitalized prefix is too ambiguous
        /// except in an actual numbered series of coffee venues.
        func tourTown(_ caption: String, ordered: Bool) -> String? {
            guard labels.count <= 1 else { return nil }
            let heading = String(caption.prefix { !$0.isNewline }.prefix(300)).asciiCafe.recipeTrim
            if let raw = heading.recipeGroups(#"^(?:(?:my|our|the) )?(?:coffee|cafe|espresso) (?:guide|crawl|tour|walk|stops|shops|spots|list)\h*[:—–|]\h*(.{2,60})$"#).first,
               let labelled = SocialCafeTag.printedTown(raw), !promotional(heading) {
                return single == nil || labelled.townKey == single?.townKey ? labelled : nil
            }
            let regex = guideTown != nil || single == nil && heading.recipeContains(#"\b(?:cafes|coffee (?:shops|spots))\b"#) &&
                heading.range(of: #"(?i)\b(?:go|going|visit|visiting|come|coming|travell?ing)\b"#, options: .regularExpression) != nil
                ? Self.destination : ordered && single == nil ? Self.seriesTitle : nil
            guard let regex, !promotional(heading), !heading.contains("@"),
                  let match = regex.firstMatch(in: heading, range: NSRange(heading.startIndex..., in: heading)),
                  let span = Range(match.range(at: 1), in: heading) else { return single }
            let text = heading[span].split(separator: " ").drop(while: { Self.modifiers.contains($0.lowercased()) })
            return SocialCafeTag.printedTown(text.joined(separator: " ")) ?? single
        }

        /// A video can introduce its destination in narration or on an
        /// opening slide. A town on an individual stop is not the title
        /// of a guide. Do not take the first of several competing towns.
        static func introduction(_ evidence: SocialPostEvidence) -> String? {
            var found: String?
            for entry in evidence.blocks.prefix(SocialEvidence.blockLimit) where entry.position <= 12 {
                let heading = String(entry.text.prefix { !$0.isNewline }).asciiCafe.recipeTrim
                guard heading.count <= 220,
                      heading.recipeContains(#"\b(?:cafes|coffee (?:shops|spots|walk|stops|crawl|tour|guide))\b"#),
                      !promotional(heading), !heading.contains("@"), !heading.contains(where: pinMarks.contains),
                      let town = Geography(caption: heading, evidence: []).tourTown(heading, ordered: true)
                else { continue }
                if let found, found.townKey != town.townKey { return nil }
                found = town
            }
            return found
        }

        init(caption: String, evidence: [SocialEvidence], known: String? = nil, merchant: String? = nil,
             namedStores: Bool = false) {
            func inspect(_ raw: String) {
                let line = businessText(raw.asciiCafe)
                guard line.utf8.count <= 900, !line.isEmpty else { return }
                let range = NSRange(line.startIndex..., in: line)
                guard Self.unrelated?.firstMatch(in: line, range: range) == nil,
                      namedStores || [known, merchant].compactMap({ $0 }).contains(where: {
                          !$0.isEmpty && (" " + line.placeWords + " ").contains(" " + $0.placeWords + " ")
                      }) ||
                        Self.topics?.firstMatch(in: line, range: range) != nil ||
                        SocialCafeTag.hasCoffeeContext(line) else { return }
                for (priority, regex) in [Self.guide, Self.travel, Self.location].enumerated() {
                    guard let regex else { continue }
                    for found in regex.matches(in: line, range: range).prefix(4) {
                        guard let span = Range(found.range(at: 1), in: line) else { continue }
                        // Two destinations linked by a conjunction do not
                        // share one locality. Never silently take the first.
                        if priority == 2, line[span.upperBound...].prefix(64).range(
                            of: #"^ (?:and|or|to) \p{Lu}\p{L}"#, options: .regularExpression) != nil { continue }
                        let text = String(line[span]).trimmingCharacters(in: .punctuationCharacters)
                        let clean = priority == 0 ? text.split(separator: " ")
                            .drop(while: { Self.modifiers.contains($0.lowercased()) }).joined(separator: " ") : text
                        guard let town = SocialCafeTag.printedTown(clean),
                              !town.recipeContains(#"\b(?:every|one|two|three|what|great|cute|best|visit|stop|next|where|promo|coming|stay|secret|hidden|home|this|your|our|my|newest|local|free|now|tomorrow)\b"#)
                        else { continue }
                        let key = town.townKey
                        labels[key] = town
                        if priority < 2 { guides[key] = town }
                    }
                }
            }
            for line in caption.split(whereSeparator: \.isNewline).prefix(80) {
                inspect(String(line))
            }
            var sources = 0
            for part in evidence.prefix(SocialEvidence.blockLimit) where part.kind == .speech {
                if sources >= 24 || Task.isCancelled { break }
                sources += 1
                inspect(part.text)
            }
        }

        func district(in town: String, excluding name: String) -> String? {
            guard !town.isEmpty, labels.count <= 2 else { return nil }
            let remaining = labels.filter { $0.key != town.townKey && $0.key != name.townKey }
            guard remaining.count == 1, let entry = remaining.first,
                  guides[entry.key] == nil else { return nil }
            return entry.value
        }
    }

    /// Use only with independently identified businesses. A generic
    /// caption introducing a place cannot on its own suggest a shop.
    static func sharedTown(_ caption: String, evidence: [SocialEvidence] = []) -> String? {
        let headings = evidence.lazy.filter {
            $0.kind != .speech && $0.text.utf8.count <= 240 && SocialCafeTag.hasCoffeeContext($0.text)
        }.prefix(24).map(\.text)
        return Geography(caption: ([caption] + headings).joined(separator: "\n"), evidence: evidence, namedStores: true).single
    }

    /// A place elsewhere in a paragraph may be unrelated to the visit.
    /// Use only the coffee clauses or a dedicated location introduction.
    static func visitTown(_ text: String) -> String? {
        // A destination heading must not travel with someone when
        // the next sentence describes a departure or another town.
        let move = #"\b(?i:(?:we|i) (?:left|departed|rode (?:on )?to|took (?:the|a) train to) |(?:next|another) (?:stop|town|city)(?:\h*[,–—:]\h*| (?:was|is) ))"#
        guard !SocialCafeTag.movesToAnotherTown(text),
              text.range(of: move + Geography.proper + TownPhrase.end, options: .regularExpression) == nil
        else { return nil }
        let rows = text.replacingOccurrences(of: #"(?i)(?<!\b(?:st|mt|ft|co))[.!?;]\h+"#, with: "\n",
                                             options: .regularExpression)
        let relevant = rows.split(whereSeparator: \.isNewline).prefix(80).filter { row in
            let clause = String(row).recipeTrim
            return SocialCafeTag.hasCoffeeContext(clause) ||
                clause.recipeContains(#"^(?:(?:we are|we['’]re|i am|i['’]m|new|a (?:little |hidden )?gem) )?(?:in|around) "#)
        }
        return Geography(caption: relevant.joined(separator: "\n"), evidence: [], namedStores: true).single
    }

    static func headline(_ text: String) -> (name: String, town: String)? {
        guard text.utf8.count <= 440, text.contains(where: { "→➜➝—–:".contains($0) }),
              !promotional(text), !text.recipeContains(#"[@＠_]|://|[.]\p{L}{2,}\b"#) else { return nil }
        let sides = text.split(maxSplits: 1, whereSeparator: { "→➜➝—–:".contains($0) })
        guard sides.count == 2 else { return nil }
        let heading = String(sides[0]).recipeTrim
        guard SocialCafeTag.hasCoffeeContext(heading),
              let town = Geography(caption: heading, evidence: []).tourTown(heading, ordered: true),
              let name = SocialCafeTag.businessLabel(String(sides[1].prefix { !".!?".contains($0) })),
              SocialCafeTag.displayName(name), SocialCafeTag.isShopName(name) else { return nil }
        return (name, town)
    }

    /// A drink recreation can mention the visit without repeating the
    /// store's name. Require one isolated storefront sign, a first-person
    /// visit, a separate tagged town and an exact local directory match.
    static func signDuringVisit(in town: String, caption: String, evidence: [SocialEvidence]) -> SocialCafe? {
        let visit = #"\b(?:we|i) (?:had|tried|ordered|got|drank|bought|tasted) ((?:\p{L}{1,24} ){0,4})(?:in|around)\s+"#
        guard !evidence.isEmpty, let serving = caption.recipeGroups(visit).first,
              serving.recipeTrim.isEmpty || SocialCafeTag.hasCoffeeContext(serving),
              !promotional(caption), let area = sharedTown(caption), area.townKey != town.townKey,
              !evidence.contains(where: { promotional($0.text) }) else { return nil }
        var title: String?
        for frame in evidence where frame.kind == .frame && frame.text.utf8.count <= 90 {
            let name = frame.text.asciiCafe.recipeTrim
            guard !name.contains(where: \.isNewline), SocialCafeTag.displayName(name),
                  name.recipeContains(#"\b(?:cafe|coffee shop|coffeehouse|roastery|espresso bar)\b"#),
                  SocialCafeTag.isShopName(name), SocialCafeTag.businessLabel(name) != nil else { continue }
            if let title, title.placeWords != name.placeWords { return nil }
            title = name
        }
        guard let title else { return nil }
        var store = SocialCafe(name: title, city: town, area: area)
        store.requiresLocationConfirmation = true
        store.tag = .init(street: "", district: "", alternateName: nil, cityOnly: true)
        return store
    }

    /// A title can establish a shared town without being a pin itself.
    /// Never infer a route from a generic visit or a second unrelated town.
    private static let route = try? NSRegularExpression(
        pattern: #"\b(?:guide|crawl|tour|stops|spots|list|walk|shops|trip|itinerary)\b"#, options: [.caseInsensitive])

    static func guideHeading(_ line: String) -> String? {
        guard line.utf8.count <= 240, line.contains(" "),
              route?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil,
              !line.contains(where: { "📍|·•∙—–:".contains($0) }),
              SocialCafeTag.hasCoffeeContext(line), !promotional(line) else { return nil }
        let geography = Geography(caption: line, evidence: [])
        return geography.single != nil ? geography.guideTown : nil
    }

    private static let columns = CharacterSet(charactersIn: "|｜·•∙–—→➜,")
    private static let pinMarks: Set<Character> = ["📍", "📌"]
    private static let ornaments = pinMarks.union(["☕️", "☕", "🏠", "🏡", "🏪", "•", "∙", "·"])

    private static func unmarked(_ line: String) -> String {
        var value = line[...]
        while let start = value.first, ornaments.contains(start) || start.isWhitespace { value.removeFirst() }
        while let end = value.last, ornaments.contains(end) || end.isWhitespace { value.removeLast() }
        return String(value)
    }

    static func publicAddressContext(_ text: String) -> Bool {
        guard let unrelated = Geography.unrelated, text.utf8.count <= 8192 else { return false }
        return unrelated.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil &&
            text.split(whereSeparator: \.isNewline).allSatisfy { !$0.contains(where: \.isNumber) || SocialCafeTag.safeDirectoryText(String($0)) } &&
            !text.recipeContains(#"[🏠🏡]|\b(?:private|personal|giveaway|delivery|not (?:a )?cafe|(?:work|home) address|address of|apartment|apt|(?:my|our) (?:(?:[\p{L}’']+ ){0,2}(?:lives?|address|home|house|kitchen)|(?:(?:new|old|own|actual) )?place))\b"#)
    }

    /// Anchor each card to one business heading and a numbered street
    /// in the same observation. A blank line or a new heading ends it.
    private static func addressRows(_ text: String, tagged: SocialCafe?, city: String?, written: Bool) -> [SocialCafe]? {
        guard text.contains(where: \.isNumber), !promotional(text) else { return [] }
        guard text.utf8.count <= 8192 else { return nil }
        guard publicAddressContext(text) else { return [] }
        let lines = text.split(omittingEmptySubsequences: false) { $0.isNewline || $0 == ";" }.prefix(81)
        guard lines.count <= 80, lines.allSatisfy({ $0.utf8.count <= 320 }) else { return nil }
        if lines.count == 1, let card = SocialCafeTag.inlineAddress([text.asciiCafe.recipeTrim]),
           city == nil || city?.townKey == card.city.townKey { return [card] }
        let rows = lines.map { raw -> [String] in
            var row = unmarked(String(raw).asciiCafe.recipeTrim)
            if let colon = row.firstIndex(of: ":"),
               ["cafe", "coffee shop", "address", "city", "district", "location"].contains(row[..<colon].lowercased()) {
                row = unmarked(String(row[row.index(after: colon)...]).recipeTrim)
            }
            let parts = row.components(separatedBy: columns).map(\.recipeTrim)
            return parts.count <= 5 && !parts.contains("") ? parts : []
        }
        var found = [SocialCafe]()
        for (index, row) in rows.enumerated() where !row.isEmpty {
            guard !Task.isCancelled else { return nil }
            let heading = String(lines[index]).recipeTrim
            let pinned = heading.first.map(pinMarks.contains) == true ||
                heading.recipeContains(#"^(?:cafe|coffee shop|location)\h*:"#)
            guard row[0].count <= 72, SocialCafeTag.displayName(row[0]),
                  index == 0 || (pinned && row.count >= 3) || rows[index - 1].isEmpty || !found.isEmpty ||
                    (SocialCafeTag.hasCoffeeContext(rows[index - 1].joined(separator: " ")) &&
                     !SocialCafeTag.isShopName(rows[index - 1][0])),
                  tagged?.name.placeWords == row[0].placeWords || SocialCafeTag.isShopName(row[0]),
                  let name = SocialCafeTag.businessLabel(row[0], corroborated: true),
                  !name.recipeContains(#"\b(?:address|my|home|personal|private|our|family)\b"#) else { continue }
            // A city on a storefront tag belongs only to that business.
            let town = city ?? tagged.flatMap {
                !$0.city.isEmpty && $0.name.placeWords == name.placeWords ? $0.city : nil
            }
            var fields = Array(row.dropFirst())
            var next = index + 1
            var districtOnly = false
            // The town may be on the heading beside the name, or on
            // one or two separate lines after the street.
            if !fields.contains(where: { $0.contains(where: \.isNumber) }) {
                guard next < rows.count, !rows[next].isEmpty else { continue }
                if fields.isEmpty, rows[next].count == 2, next + 1 < rows.count, rows[next + 1].count == 1,
                   rows[next].allSatisfy({ SocialCafeTag.printedTown($0) != nil }) {
                    fields = rows[next]
                    next += 1
                }
                fields = rows[next] + fields
                next += 1
            }
            // Unmarked menu quantities cannot become a numbered street.
            guard let street = SocialCafeTag.takeStreet(from: &fields, explicit: !pinned) else { continue }
            var ambiguous = false
            if fields.isEmpty, next < rows.count, !rows[next].isEmpty {
                fields = rows[next]
                districtOnly = String(lines[next]).recipeTrim.lowercased().hasPrefix("district:")
                if fields.count == 1, next + 1 < rows.count, rows[next + 1].count == 1,
                   SocialCafeTag.printedTown(rows[next + 1][0]) != nil {
                    // Unlabelled trailing lines could be menu items. Only a
                    // supplied town can establish the role of the last one.
                    ambiguous = town == nil && !lines[next + 1].lowercased().hasPrefix("city:")
                    if ambiguous && !written { continue }
                    fields += rows[next + 1]
                }
            }
            if districtOnly, fields.count == 1 {
                guard let town else { continue }
                fields.append(town)
            }
            guard fields.count <= 2, fields.allSatisfy({ SocialCafeTag.printedTown($0) != nil }),
                  let city = fields.popLast() ?? town, !city.isEmpty,
                  town == nil || town?.townKey == city.townKey, city.townKey != name.townKey,
                  fields.first?.townKey != city.townKey else { continue }
            var shop = ambiguous ? SocialCafe(name: name) : SocialCafe(name: name, city: city, area: fields.first ?? "")
            if ambiguous { shop.directoryChecked = true }
            shop.requiresLocationConfirmation = true
            shop.tag = .init(street: street, district: "", alternateName: nil, cityOnly: true)
            if shop.query.utf8.count <= 250 { found.append(shop) }
        }
        return found
    }

    private struct Branch: Hashable {
        let name: String, town: String, area: String, street: String
        let region: String?
        init(_ cafe: SocialCafe) {
            name = cafe.name.placeWords
            town = cafe.city.townKey
            region = cafe.tag?.regionCode
            area = cafe.area.townKey
            street = SocialCafeTag.streetKey(cafe.tag?.street ?? "")
        }
        func compatible(with other: Self) -> Bool {
            name == other.name && (town.isEmpty || other.town.isEmpty || town == other.town) &&
                (region == nil || other.region == nil || region == other.region) &&
                (area.isEmpty || other.area.isEmpty || area == other.area) &&
                (street.isEmpty || other.street.isEmpty || street == other.street)
        }
    }

    // A partial scan cannot prove that a second branch was absent.
    private static func completeCards(_ post: SocialPublicPost, _ evidence: [SocialEvidence],
                                      authored: inout Set<UUID>) -> [SocialCafe]? {
        var seen = Set<Branch>(), cards = [SocialCafe]()
        var remaining = RecipeReader.limit
        for (index, text) in ([post.caption] + evidence.map(\.text)).enumerated() {
            remaining -= text.utf8.count
            guard remaining >= 0, !Task.isCancelled else { return nil }
            if index > 0, evidence[index - 1].kind == .speech { continue }
            guard let rows = addressRows(text, tagged: post.taggedCafe, city: post.taggedCity,
                                         written: index == 0) else { return nil }
            for card in rows where post.permitsCafe(card.name) && seen.insert(Branch(card)).inserted {
                guard cards.count < 24 else { return nil }
                if index == 0 { authored.insert(card.id) }
                cards.append(card)
            }
        }
        return cards
    }

    // Neither side can be ambiguous. One card for two earlier branches
    // is just as risky as choosing between two addresses for one stop.
    private static func attachingUnique(_ cards: [SocialCafe], to prior: [SocialCafe],
                                        requireListing: Bool = false, authored: Set<UUID> = []) -> [SocialCafe] {
        guard !cards.isEmpty, !prior.isEmpty, prior.count <= 24 else { return prior }
        var seen = Set<Branch>()
        let unique = cards.filter { seen.insert(Branch($0)).inserted }
        guard unique.count <= 24 else { return prior }
        let sources = unique.map(Branch.init), targets = prior.map(Branch.init)
        return prior.indices.map { index in
            let row = prior[index]
            guard !requireListing || !row.choices.isEmpty else { return row }
            let matches = sources.indices.filter { sources[$0].compatible(with: targets[index]) }
            guard matches.count == 1, let match = matches.first,
                  targets.filter({ sources[match].compatible(with: $0) }).count == 1 else { return row }
            return attaching(unique[match], to: row, written: authored.contains(unique[match].id))
        }
    }

    /// Narrow a provisional match to its own card. Preserve the original
    /// row if the known geography or the directory evidence would change.
    private static func attaching(_ card: SocialCafe, to prior: SocialCafe, written: Bool) -> SocialCafe {
        // A numbered platform storefront already identifies its branch.
        // Only a matching author-supplied address can fill its empty area.
        guard !card.city.isEmpty, !prior.confirmedManually, prior.selectedID == nil, prior.differentDistrict == nil,
              prior.tag?.cityOnly == true || prior.tag?.street.isEmpty != false ||
                (written && prior.area.isEmpty && !card.area.isEmpty && prior.tag?.district.isEmpty == true &&
                 prior.city.townKey == card.city.townKey),
              let street = card.tag?.street, !street.isEmpty, prior.name.placeWords == card.name.placeWords,
              prior.city.isEmpty || prior.city.townKey == card.city.townKey,
              prior.area.isEmpty || card.area.isEmpty || prior.area.townKey == card.area.townKey,
              prior.tag?.street.isEmpty != false ||
                SocialCafeTag.streetKey(prior.tag?.street ?? "") == SocialCafeTag.streetKey(street) else { return prior }
        var item = prior
        if item.city.isEmpty { item.city = card.city }
        if item.area.isEmpty { item.area = card.area }
        if prior.tag?.street.isEmpty != false {
            item.tag = .init(street: street, district: prior.tag?.district ?? "", alternateName: nil, cityOnly: true)
        }
        item.tag?.regionCode = prior.tag?.regionCode ?? card.tag?.regionCode
        guard item.query.utf8.count <= 250 else { return prior }
        item.requiresLocationConfirmation = true
        if !prior.choices.isEmpty {
            item.resolve(prior.choices.filter { $0.coffeeCategory && $0.name.placeWords == item.name.placeWords &&
                ($0.locality == nil || $0.locality?.townKey == item.city.townKey) })
            guard !item.choices.isEmpty else { return prior }
        }
        return item
    }

    /// Read the repeating layout of a printed route, including a heading
    /// on its own line, or a sign followed by one or two address labels.
    /// Each new index, source change or intervening line is a hard boundary.
    private struct Panel {
        let name: String
        let second: Int
        let index: Int?
        let street: String
        let locations: [String]
        let written: Bool
    }

    private static let ordinal = try? NSRegularExpression(
        pattern: #"^(?:(?:stop|spot|no|#)\.?\h*)?([0-9]{1,2})(?:[.)]|[\h]*[·•/|:–—-]|\uFE0F?\u20E3)\h*|^(?:stop|spot|no|#)\.?\h*([0-9]{1,2})\b\h*|^(0[1-9])\h+"#,
        options: [.caseInsensitive])

    private static func panels(_ parts: [SocialEvidence], city: String, written: Bool = false,
                               name: String? = nil, blocked: Set<Int> = []) -> [Panel] {
        guard let ordinal else { return [] }
        struct Row {
            let text: String
            let second: Int
            let index: Int?
        }
        var rows = [Row]()
        let expected = name?.placeWords
        for part in parts where part.kind != .speech {
            // A limited tour may still have valid early stops. A branch
            // refinement needs all observations for that specific shop.
            guard rows.count < 400, !Task.isCancelled else {
                if expected != nil { return [] }
                break
            }
            guard (0...Int(SocialPublicPost.maxSeconds)).contains(part.position), !blocked.contains(part.position),
                  !promotional(part.text), !part.text.contains(where: \.isNumber) || publicAddressContext(part.text) else {
                rows.append(.init(text: "", second: 0, index: nil))
                continue
            }
            let limit = written ? 80 : 12
            let lines = part.text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            if expected != nil, lines.count > limit || rows.count + lines.count > 400 { return [] }
            for item in lines.prefix(limit) {
                var text = item.utf8.count <= 200 ? String(item).asciiCafe.recipeTrim : ""
                var number: Int?
                if let match = ordinal.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                   let marker = Range(match.range, in: text),
                   let digits = (1..<match.numberOfRanges).compactMap({ Range(match.range(at: $0), in: text) }).first,
                   let value = Int(text[digits]), (1...24).contains(value) {
                    number = value
                    text = String(text[marker.upperBound...]).recipeTrim
                }
                if let previous = rows.last, previous.index != nil, previous.text.isEmpty, number == nil,
                   previous.second == part.position {
                    number = rows.removeLast().index
                }
                rows.append(.init(text: text, second: part.position, index: number))
            }
        }
        var found = [Panel]()
        for (position, row) in rows.enumerated() where !row.text.isEmpty {
            guard found.count < 32, !Task.isCancelled else {
                if expected != nil { return [] }
                break
            }
            if written && row.index == nil { continue }
            let cells = row.text.components(separatedBy: CharacterSet(charactersIn: "|·•∙–—")).map(\.recipeTrim)
            guard cells.count <= 2, let label = cells.first, label.count <= 72,
                  expected == nil || expected == label.placeWords, SocialCafeTag.displayName(label),
                  (expected != nil || row.index != nil || SocialCafeTag.isShopName(label)),
                  let title = SocialCafeTag.businessLabel(label, corroborated: true),
                  !title.recipeContains(#"\b(?:my|personal|family|friend|private|sponsor|home|brand|menu|gift|review)\b"#) else { continue }
            func next(_ offset: Int) -> String? {
                guard rows.indices.contains(position + offset) else { return nil }
                let other = rows[position + offset]
                guard other.index == nil, (0...9).contains(other.second - rows[position + offset - 1].second),
                      (0...14).contains(other.second - row.second),
                      !other.text.isEmpty, other.text.utf8.count <= 144, !SocialCafeTag.isShopName(other.text) else { return nil }
                return other.text.first.map(pinMarks.contains) == true ? unmarked(other.text) : other.text
            }
            let inline = cells.count == 2
            let line = inline ? cells[1] : next(1)
            var details = line?.components(separatedBy: ",").map(\.recipeTrim) ?? []
            let more = next(inline ? 1 : 2)?.components(separatedBy: ",").map(\.recipeTrim) ?? []
            var street = ""
            if let line, line.contains(where: \.isNumber), details.count <= 4 {
                if row.index == nil, position > 0, rows[position - 1].second == row.second,
                   rows[position - 1].index == nil, !SocialCafeTag.hasCoffeeContext(rows[position - 1].text),
                   !rows[position - 1].text.contains(where: \.isNumber), !rows[position - 1].text.contains(",") { continue }
                var address = details
                if details.count == 1 {
                    if !more.isEmpty && more.allSatisfy({ SocialCafeTag.printedTown($0) != nil }) { address += more }
                    else if !city.isEmpty { address.append(city) }
                }
                if let addressLine = SocialCafeTag.takeStreet(from: &address, explicit: true) {
                    street = addressLine
                    details = address
                }
            }
            if details.count > 2 || !details.allSatisfy({ SocialCafeTag.printedTown($0) != nil }) { details = [] }
            found.append(.init(name: title, second: row.second, index: row.index, street: street,
                               locations: details, written: written))
        }
        return found
    }

    /// A detached number is never sent in a new implicit search. Attach
    /// it only to the very listing whose street, area and name agree.
    private static func addVerifiedStreet(_ shop: inout SocialCafe, evidence: [SocialEvidence]) {
        guard !shop.city.isEmpty, shop.tag?.street.isEmpty != false, !shop.choices.isEmpty,
              evidence.contains(where: { $0.kind != .speech && $0.text.contains(where: \.isNumber) }) else { return }
        let cards = panels(evidence, city: shop.city, name: shop.name).filter { !$0.street.isEmpty }
        guard let card = cards.first,
              Set(cards.map { SocialCafeTag.streetKey($0.street) }).count == 1 else { return }
        let same = shop.choices.filter { place in
            guard place.coffeeCategory, place.name.placeWords == shop.name.placeWords, place.hasLocality(shop.city),
                  shop.area.isEmpty || place.hasLocality(shop.area),
                  card.locations.allSatisfy({ place.hasLocality($0) }) else { return false }
            let first = String(place.address.prefix { $0 != "," })
            return SocialCafeTag.streetKey(first) == SocialCafeTag.streetKey(card.street)
        }
        guard !same.isEmpty else { return }
        var refined = shop
        let tag = shop.tag
        refined.tag = .init(street: card.street, district: tag?.district ?? "", alternateName: nil,
                            cityOnly: true, regionCode: tag?.regionCode)
        refined.requiresLocationConfirmation = true
        refined.resolve(same)
        if !refined.choices.isEmpty && refined.query.utf8.count <= 250 { shop = refined }
    }

    /// A schedule at the foot of a sign is neither part of the place
    /// name nor another stop. Accept a whole line of hours only.
    private static let scheduleRow: NSRegularExpression? = {
        let day = #"(?:mon(?:day)?|tue(?:sday)?|wed(?:nesday)?|thu(?:rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)s?"#
        let join = #"\h*(?:[-–—]|to|through)\h*"#
        let days = "(?:" + day + "(?:" + join + day + #")?|daily|weekdays?|weekends?)"#
        let clock = #"(?:[01]?\d|2[0-3])(?::[0-5]\d(?:\h*[ap]m)?|\h*[ap]m)"#
        let hours = clock + "(?:" + join + clock + ")?"
        let label = #"(?:hours|open|opens|closed)\h*[:–—-]?\h*(?:on |at )?"#
        let line = "(?:" + label + ")?(?:" + days + #"\h+)?"# + hours + "|" + label + days
        return try? NSRegularExpression(pattern: "^(?:" + line + #")\.?$"#, options: [.caseInsensitive])
    }()

    /// A short location card has exactly two roles. Normalize their
    /// separators and labels before reusing the same checks as a photo.
    /// Never turn a blank line, order, road or third title into a town.
    private static func titleCard(_ rows: [String]) -> SocialCafe? {
        var fields = rows
        if (3...5).contains(fields.count), let scheduleRow {
            while fields.count > 2, let row = fields.last,
                  scheduleRow.firstMatch(in: row, range: NSRange(row.startIndex..., in: row)) != nil {
                fields.removeLast()
            }
        }
        if fields.count == 3, fields[0].recipeContains(#"^(?:cafe|coffee|coffee shop) (?:review|visit|stop)$"#) {
            fields.removeFirst()
        }
        if rows.count == 1, let line = rows.first {
            let line = line.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            if let open = line.range(of: " ("), line.hasSuffix(")") {
                fields = [String(line[..<open.lowerBound]), String(line[open.upperBound...].dropLast())]
            } else {
                fields = line.components(separatedBy: CharacterSet(charactersIn: "|｜·•∙–—"))
            }
        }
        guard fields.count == 2, fields.filter({ $0.contains(where: pinMarks.contains) }).count <= 1,
              !fields.contains(where: { $0.contains(where: \.isNumber) }) else { return nil }
        fields = fields.map { unmarked($0).recipeTrim }
        for i in fields.indices where fields[i].contains(":") {
            let parts = fields[i].split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            fields[i] = String(parts[1]).recipeTrim
            let roles = SocialCafeTag.isShopName(fields[i]) ? ["cafe", "coffee shop"] : ["city", "location"]
            guard roles.contains(parts[0].lowercased()) else { return nil }
        }
        if SocialCafeTag.isShopName(fields[1]) { fields.swapAt(0, 1) }
        if !SocialCafeTag.displayName(fields[0]), rows.count == 1 || rows.last?.first.map(pinMarks.contains) == true {
            let titles = SocialCafeTag.storefronts(in: fields[0])
            if titles.count == 1, titles[0].introduced { fields[0] = titles[0].name }
        }
        guard SocialCafeTag.isShopName(fields[0]), SocialCafeTag.businessLabel(fields[0], corroborated: true) != nil else { return nil }
        if fields[1].lowercased().hasPrefix("in ") { fields[1] = String(fields[1].dropFirst(3)) }
        fields[1] = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
        return SocialCafeTag.addressCard(fields, city: nil, coffeeContext: false)
    }

    /// Treat a caption, printed label and a quoted store sign alike.
    /// A pin next to a shop label can name the neighborhood rather than
    /// the business. Only pair adjacent fields from the same observation.
    private static func standaloneCard(_ post: SocialPublicPost, _ media: [SocialEvidence]) -> SocialCafe? {
        let texts = [post.caption] + media.map(\.text)
        guard texts.reduce(0, { $0 + $1.utf8.count }) <= RecipeReader.limit else { return nil }
        var card: SocialCafe?
        func record(_ full: SocialCafe) -> Bool {
            if let card {
                guard card.query.placeWords == full.query.placeWords else { return false }
                if let region = card.tag?.regionCode {
                    return full.tag?.regionCode == nil || full.tag?.regionCode == region
                }
            }
            card = full
            return true
        }
        for (offset, block) in texts.enumerated() where !block.isEmpty {
            let printed = (offset == 0 || media[offset - 1].kind != .speech) && post.taggedCity == nil
            guard block.contains(",") || block.contains(where: pinMarks.contains) ||
                    (printed && block.utf8.count <= 180 && block.contains(where: { "\n(|｜·•∙–—".contains($0) })) else { continue }
            guard !Task.isCancelled, !promotional(block), publicAddressContext(block), SocialCafeTag.hasCoffeeContext(block),
                  !block.recipeContains(#"\b(?:private|family home|residence|address book|not at|instead of|used to be|moved from)\b"#)
            else { continue }
            let rows = block.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .prefix(80).map { String($0).recipeTrim }
            // A two-line sign can be the only evidence in a silent
            // clip. Keep the explicit name and locality for review when
            // the directory is offline. Do not join separate images.
            if printed, block.utf8.count <= 180, let full = titleCard(rows), post.permitsCafe(full.name) {
                guard record(full) else { return nil }
                continue
            }
            for (index, row) in rows.enumerated() where row.utf8.count <= 512 {
                var fields: [String] = []
                if row.first.map(pinMarks.contains) == true, !row.contains(","),
                   SocialCafeTag.isShopName(unmarked(row)), rows.indices.contains(index + 1),
                   rows[index + 1].contains(",") || rows.count == 2 {
                    fields = [unmarked(row), unmarked(rows[index + 1])]
                } else if row.first.map(pinMarks.contains) == true && index > 0 &&
                            !SocialCafeTag.hasCoffeeContext(row) {
                    var location = unmarked(row).components(separatedBy: ",").map(\.recipeTrim)
                    if row.contains(where: \.isNumber), SocialCafeTag.takeStreet(from: &location, explicit: true) == nil { continue }
                    let previous = unmarked(rows[index - 1])
                    let label = previous.replacingOccurrences(
                        of: #"(?i)^.{1,48}\b(?:at|visiting|visited|inside)\h+"#, with: "", options: .regularExpression)
                    fields = [label, unmarked(row)]
                } else if row.first.map(ornaments.contains) == true, row.contains(",") {
                    fields = unmarked(row).split(separator: ",", maxSplits: 1).map { String($0).recipeTrim }
                }
                if fields.isEmpty, let labelledBusiness,
                   let pair = labelledBusiness.firstMatch(in: row, range: NSRange(row.startIndex..., in: row)),
                   let name = Range(pair.range(at: 1), in: row), let place = Range(pair.range(at: 2), in: row),
                   SocialCafeTag.describesVisit(row, name: String(row[name]), span: name) {
                    fields = [String(row[name]), String(row[place])]
                }
                guard fields.count == 2, SocialCafeTag.isShopName(fields[0]),
                      let full = SocialCafeTag.addressCard(fields, city: post.taggedCity, coffeeContext: true),
                      post.permitsCafe(full.name) else { continue }
                guard record(full) else { return nil }
            }
        }
        return card
    }

    private static let labelledBusiness = try? NSRegularExpression(
        pattern: #"(?:\b(?i:at|visiting|visited|outside|inside)\h+|["“«])(\p{Lu}[\p{L}\p{M} ’'&-]{2,70})\h*,\h*("# +
            Geography.proper + #")(?=$|[.”"»!?])"#)

    /// Fill gaps in a fresh public reading, never an editor's choices.
    /// A source address cannot override a different tagged street or
    /// city. Keep a district only if its evidence is unambiguous.
    static func refine(_ result: inout SocialFindings, post: SocialPublicPost, evidence: [SocialEvidence],
                       allowStreetRefinement: Bool = true) {
        guard !Task.isCancelled, post.caption.utf8.count <= 8192,
              evidence.count <= SocialEvidence.blockLimit,
              !SocialCafeTag.hasPrivateAddress(post.caption, evidence: evidence),
              !SocialReader.describesFiction(post.caption, evidence) else { return }
        let tagged = post.taggedCafe
        // The line reader may already have kept each right-hand cell
        // as a town. A heading explicitly locating the whole route can
        // assign the two roles only if every authored row agrees in order.
        if tagged == nil, post.taggedCity == nil, result.cafes.count > 1,
           let first = post.caption.split(whereSeparator: \.isNewline).first,
           String(first).recipeContains(#"\bcoffee (?:tour|walk|stops|guide) in "#),
           let city = Geography(caption: String(first), evidence: []).single {
            let written = SocialPostEvidence(caption: post.caption, media: [], cues: [])
            let rows = guideEntries(post, written, city: city, blocked: [])
            if rows.count == result.cafes.count, zip(result.cafes, rows).allSatisfy({ shop, row in
                shop.tag == nil && shop.selectedID == nil && shop.awaitsLookup && shop.area.isEmpty &&
                    shop.name.placeWords == row.name.placeWords && !row.district.isEmpty &&
                    shop.city.townKey == row.district.townKey && row.clue.query.utf8.count <= 250
            }) {
                for index in rows.indices {
                    result.cafes[index].city = city
                    result.cafes[index].area = rows[index].district
                    result.cafes[index].requiresLocationConfirmation = true
                    result.cafes[index].tag = .init(street: "", district: "", alternateName: nil, cityOnly: true)
                }
            }
        }
        var authored = Set<UUID>()
        let complete = allowStreetRefinement ? completeCards(post, evidence, authored: &authored) : nil
        let addresses = complete ?? []
        // A single-card interpretation must not preempt a complete route.
        if addresses.count <= 1, result.cafes.count <= 1, let card = standaloneCard(post, evidence),
           card.tag?.street.isEmpty != false ||
            addresses.filter({ $0.name.placeWords == card.name.placeWords }).map(Branch.init) == [Branch(card)] {
            if let prior = result.cafes.first {
                guard prior.selectedID == nil, !prior.confirmedManually else { return }
                if card.tag?.regionCode != nil, Branch(prior).compatible(with: Branch(card)) {
                    result.cafes[0].includeRegion(from: card)
                }
                let areaOnly = !card.area.isEmpty && prior.name.townKey == card.area.townKey
                let same = prior.name.placeWords == card.name.placeWords
                if same, prior.city.townKey == card.city.townKey, !card.area.isEmpty,
                   prior.area.isEmpty, prior.tag?.district.isEmpty == true,
                   prior.tag?.street.isEmpty == true || card.tag?.street.isEmpty != false,
                   prior.awaitsLookup, prior.query.utf8.count + card.area.utf8.count + 2 <= 250 {
                    // Keep the same tagged street. Both numbers and the
                    // independently printed area must match the listing.
                    result.cafes[0].area = card.area
                    result.cafes[0].requiresLocationConfirmation = true
                } else if tagged == nil, (areaOnly || same), prior.tag == nil, prior.area.isEmpty, prior.tip.isEmpty,
                          prior.awaitsLookup || (same && prior.city.isEmpty && !prior.hasAddressToReview),
                   prior.city.isEmpty || prior.city.townKey == card.city.townKey {
                    result.cafes = [card]
                }
            } else if tagged == nil { result.cafes = [card] }
        }
        // A line-oriented reader may have treated an isolated pin as a
        // shop. A complete card on this same slide can prove the text
        // was the neighborhood instead. Preserve any independent stop.
        if !result.cafes.isEmpty, evidence.contains(where: { $0.kind != .speech && $0.text.contains(where: pinMarks.contains) }),
           let city = post.taggedCity ?? Geography(caption: post.caption, evidence: []).single {
            var titles = Set<String>(), areas = Set<String>()
            for entry in evidence where entry.kind != .speech && entry.text.contains(where: pinMarks.contains) {
                guard !Task.isCancelled else { return }
                if let card = markedStop(entry.text, city: city, second: entry.position, localGuide: true),
                   let area = card.nearbyLabel {
                    areas.insert(area.townKey)
                    titles.insert(card.name.townKey)
                } else {
                    for line in entry.text.split(whereSeparator: \.isNewline).prefix(12) where line.first.map(pinMarks.contains) == true {
                        titles.insert(unmarked(String(line)).townKey)
                    }
                }
            }
            for row in post.caption.split(whereSeparator: \.isNewline).prefix(80) where row.first.map(pinMarks.contains) == true {
                titles.insert(unmarked(String(row)).townKey)
            }
            areas.subtract(titles)
            result.cafes.removeAll {
                $0.tag == nil && $0.requiresLocationConfirmation == true && $0.area.isEmpty &&
                    !$0.confirmedManually && $0.choices.isEmpty && $0.selectedID == nil &&
                    $0.city.townKey == city.townKey && areas.contains($0.name.townKey)
            }
        }
        // Multiple branches of the same brand need a separate, explicit
        // location for each. Never pick the first by name alone.
        guard addresses.isEmpty || !SocialReader.rejections(post.caption, evidence).cafes else { return }
        if !addresses.isEmpty, Set(addresses.map { $0.name.placeWords }).count == addresses.count,
           Set(result.cafes.map { $0.name.placeWords }).count == result.cafes.count {
            let cards = Dictionary(uniqueKeysWithValues: addresses.map { ($0.name.placeWords, $0) })
            // A pin under a numbered storefront can denote the area,
            // rather than another cafe. Replace only provisional labels.
            if !result.cafes.isEmpty, result.cafes.count == addresses.count,
               tagged == nil || addresses.count == 1 && cards[tagged?.name.placeWords ?? ""] != nil,
               result.cafes.allSatisfy({ shop in
                   shop.requiresLocationConfirmation == true && shop.tag == nil && shop.selectedID == nil && !shop.confirmedManually &&
                       shop.awaitsLookup && shop.tip.isEmpty && cards[shop.name.placeWords] == nil &&
                       addresses.contains { card in
                           card.city.townKey == shop.city.townKey && ((shop.area.isEmpty && card.area.townKey == shop.name.townKey) ||
                              (shop.area.townKey == card.area.townKey && SocialCafeTag.streetKey(card.tag?.street ?? "") ==
                               SocialCafeTag.streetKey(shop.name)))
                       }
               }) { result.cafes = [tagged].compactMap { $0 } }
            if tagged == nil, result.cafes.allSatisfy({ shop in
                shop.tag == nil && shop.selectedID == nil && shop.choices.isEmpty && !shop.confirmedManually &&
                    shop.tip.isEmpty && shop.area.isEmpty && shop.differentDistrict == nil && shop.awaitsLookup &&
                    cards[shop.name.placeWords].map { shop.city.isEmpty || shop.city.townKey == $0.city.townKey } == true
            }), !result.recipes.contains(where: { cards[$0.drink.name.placeWords] != nil }) {
                result.cafes = addresses
                return
            }
        }
        result.cafes = attachingUnique(addresses, to: result.cafes, authored: authored)
        guard result.cafes.count == 1, var shop = result.cafes.first, shop.selectedID == nil,
              !shop.confirmedManually, shop.differentDistrict == nil else { return }
        if complete != nil, addresses.isEmpty, tagged == nil, shop.tag == nil, !shop.city.isEmpty, shop.awaitsLookup,
           let spoken = SocialCafeTag.adjoiningStreet(shop.name, evidence: evidence),
           shop.query.utf8.count + spoken.utf8.count + 2 <= 250 {
            shop.tag = .init(street: spoken, district: "", alternateName: nil, cityOnly: true)
            shop.requiresLocationConfirmation = true
        }
        if complete != nil, addresses.isEmpty { addVerifiedStreet(&shop, evidence: evidence) }
        result.cafes = [shop]
        guard shop.area.isEmpty else { return }
        if !shop.city.isEmpty, addresses.isEmpty, let tag = shop.tag,
                  !promotional(post.caption), tag.district.isEmpty {
            let merchant = " " + shop.name.placeWords + " "
            let attributed = evidence.lazy.filter {
                $0.kind != .speech && $0.text.utf8.count <= 480 && !promotional($0.text) &&
                    (" " + businessText($0.text).placeWords + " ").contains(merchant)
            }.prefix(8).map(\.text)
            let written = ([post.caption] + Array(attributed)).joined(separator: "\n")
            let geography = Geography(caption: written, evidence: evidence, known: shop.city,
                                      merchant: tag.street.isEmpty ? shop.name : nil)
            if !shop.choices.isEmpty, tag.cityOnly == true {
                // A visit can describe a neighborhood as its own town.
                // The directory can disambiguate two *supplied* labels,
                // never invent a second place that is absent from the post.
                let text = [post.caption] + evidence.prefix(48).map(\.text)
                let source = " " + text.filter { !promotional($0) }.map { businessText($0).placeWords }.joined(separator: " • ") + " "
                let nearby = panels(evidence, city: shop.city, name: shop.name)
                var labels = Set(nearby.flatMap(\.locations).map(\.townKey)).subtracting([shop.city.townKey])
                // A single opening pin can qualify a named, already
                // verified visit. It cannot trigger a search or a selection.
                if labels.isEmpty, allowStreetRefinement, post.taggedCity == nil, post.album == nil,
                   evidence.count == 1, let pin = evidence.first, pin.kind == .frame, (0...6).contains(pin.position),
                   pin.text.first.map(pinMarks.contains) == true, let area = SocialCafeTag.printedTown(unmarked(pin.text)),
                   SocialCafeTag.storefronts(in: post.caption).filter(\.introduced).map({ $0.name.placeWords }) == [shop.name.placeWords] {
                    labels.insert(area.townKey)
                }
                var supported = [String: (town: String, area: String)]()
                for place in shop.choices where place.coffeeCategory && place.name.placeWords == shop.name.placeWords {
                    guard let town = place.locality.flatMap(SocialCafeTag.printedTown),
                          let area = place.district.flatMap(SocialCafeTag.printedTown), town.townKey != area.townKey else { continue }
                    let knownTown = shop.city.townKey == town.townKey &&
                        (labels == [area.townKey] || source.contains(" in " + area.placeWords + " "))
                    let knownArea = post.taggedCity == nil && shop.city.townKey == area.townKey &&
                        source.contains(" " + town.placeWords + " ")
                    if knownTown || knownArea { supported[town.townKey + "|" + area.townKey] = (town, area) }
                }
                guard supported.count <= 1 else { return }
                if let pair = supported.values.first {
                    shop.city = pair.town
                    shop.area = pair.area
                }
            }
            if shop.area.isEmpty {
                guard let district = geography.district(in: shop.city, excluding: shop.name) else { return }
                shop.area = district
            }
        } else { return }
        guard shop.query.utf8.count <= 250 else { return }
        shop.requiresLocationConfirmation = true
        if !shop.choices.isEmpty {
            let confirmed = shop.choices.filter {
                $0.hasLocality(shop.city) && (shop.area.isEmpty ||
                    ($0.hasLocality(shop.area) && ($0.district == nil || $0.district?.townKey == shop.area.townKey)))
            }
            guard !confirmed.isEmpty else { return }
            shop.resolve(confirmed)
            guard !shop.choices.isEmpty else { return }
        }
        result.cafes = [shop]
    }

    struct Candidate {
        let name: String
        let city: String
        let second: Int
        let supportedByAuthor: Bool
        let supportedBySign: Bool
        let introduced: Bool
        var exactListingOnly = false
        /// A typed city isn't a district hint. Never move a store into a
        /// different known city just because a subdivision shares the name.
        var requiresCity = false
        var mixedUse = false
        var district = ""
        var street = ""
        var canSearchCategory = false
        /// Neighboring words may be a district, a name or a menu item.
        /// Compare them to the returned listing locally, never in a query.
        var nearbyLabel: String?
        /// A pin or explicit spoken location conflicts with a different
        /// known neighborhood. An unlabeled adjacent word alone cannot.
        var explicitLocality = false
        var reviewIfMissing = false
        /// Transient spelling checks. Never included in a search request
        /// or a saved ticket. Only the directory's matching field survives.
        var spokenWords: [String] = []
        var printedStreet: String?
        var regionCode: String?
        var clue: SocialCafe {
            var value = SocialCafe(name: name, city: city, area: district)
            // A name with no locality stays on device until the reader
            // supplies an explicit search, including after a queue retry.
            if city.isEmpty { value.directoryChecked = true }
            if !street.isEmpty || regionCode != nil {
                value.tag = .init(street: street, district: "", alternateName: nil, cityOnly: true, regionCode: regionCode)
            }
            value.requiresLocationConfirmation = true
            return value
        }

        /// A Maps response is corroboration, never permission to save a
        /// branch. Ignore popularity, result order and the device location.
        func checked(_ response: [SocialMapPlace]?) -> SocialCafe? {
            var cafe = clue
            let listings = response ?? []
            if mixedUse {
                let inTown = listings.filter {
                    $0.valid && $0.name.placeWords == name.placeWords && $0.hasLocality(city)
                }
                let same = inTown.filter { district.isEmpty || $0.district == nil || $0.district?.townKey == district.townKey }
                cafe.resolve(same)
                if response != nil && cafe.choices.isEmpty { cafe.directoryChecked = true }
                if same.isEmpty, inTown.count == 1, let other = inTown.first,
                   supportedByAuthor, introduced, !exactListingOnly {
                    cafe.differentDistrict = other
                }
                // The venue may be filed as a restaurant, hotel or lounge.
                // Never turn these results into verified storefronts.
                return exactListingOnly && cafe.choices.isEmpty ? nil : cafe
            }
            let key = Self.businessKey(name)
            let matches = listings.filter { place in
                if requiresCity {
                    if let locality = place.locality, locality.townKey != city.townKey { return false }
                    if place.locality == nil, place.district?.townKey == city.townKey { return false }
                }
                if explicitLocality, let nearbyLabel, let recorded = place.district,
                   nearbyLabel.townKey != recorded.townKey { return false }
                return place.valid && place.coffeeCategory && place.hasLocality(city) &&
                    (place.name.placeWords == name.placeWords || (key.count >= 4 && Self.businessKey(place.name) == key))
            }
            let exact = matches.filter { $0.name.placeWords == name.placeWords }
            let confirmed = exact.isEmpty && !exactListingOnly ? matches : exact
            if let first = confirmed.first, confirmed.allSatisfy({ $0.name.placeWords == first.name.placeWords }) {
                cafe.name = first.name
                cafe.tag = .init(street: street, district: "", alternateName: nil, cityOnly: true, regionCode: regionCode)
                if district.isEmpty, !exact.isEmpty, nearbyLabel != nil || !spokenWords.isEmpty {
                    let valid = exact.compactMap { option -> String? in
                        guard option.locality?.townKey == city.townKey,
                              let area = option.district.flatMap(SocialCafeTag.printedTown),
                              area.townKey != city.townKey, area.townKey == nearbyLabel?.townKey ||
                                spokenWords.contains(where: { $0.contains(" " + area.placeWords + " ") }) else { return nil }
                        return area
                    }
                    if Set(valid.map(\.townKey)).count == 1 { cafe.area = valid.first ?? "" }
                }
                if street.isEmpty, let printedStreet, exact.contains(where: {
                    SocialCafeTag.streetKey(String($0.address.prefix { $0 != "," })) == SocialCafeTag.streetKey(printedStreet)
                }) {
                    cafe.tag = .init(street: printedStreet, district: "", alternateName: nil, cityOnly: true, regionCode: regionCode)
                }
                cafe.resolve(confirmed)
                return cafe.choices.isEmpty ? nil : cafe
            }
            // A directory may print the brand and operating name together.
            // Only consider an explicit alias boundary, never a prefix, and
            // show this to the user as an unconfirmed choice.
            if confirmed.isEmpty, supportedBySign, !exactListingOnly, key.count >= 3 {
                let aliases = listings.filter { listing in
                    guard listing.valid, listing.coffeeCategory, listing.hasLocality(city) else { return false }
                    let title = listing.name.placeWords
                    guard let separator = title.range(of: #" (?:aka|also known as|doing business as|dba) "#,
                                                      options: .regularExpression) else { return false }
                    return [String(title[..<separator.lowerBound]), String(title[separator.upperBound...])].contains {
                        Self.businessKey($0) == key
                    }
                }
                if let first = aliases.first, aliases.allSatisfy({ $0.name.placeWords == first.name.placeWords }) {
                    cafe.name = first.name
                    cafe.resolve(aliases)
                    return cafe
                }
            }
            // A missing directory listing is common. A repeated name from
            // the author remains useful for *manual* search. Unreliable
            // transcript fragments and spelling guesses do not.
            if reviewIfMissing && supportedBySign &&
                !listings.contains(where: { Self.businessKey($0.name) == key }) {
                if response != nil { cafe.directoryChecked = true }
                return cafe
            }
            guard !exactListingOnly else { return nil }
            if supportedByAuthor && (supportedBySign || introduced) ||
                (supportedBySign && introduced && SocialCafeTag.isShopName(name) && !city.isEmpty) {
                // A successful search rejected these results for a reason.
                // Keep a network failure retryable without weakening a real check.
                if response != nil { cafe.directoryChecked = true }
                return cafe
            }
            return nil
        }

        private static func businessKey(_ name: String) -> String {
            name.placeWords.replacingOccurrences(
                of: #"^(?:the |cafe )| (?:cafe|coffee(?: shop| roasters| co)?|roasters)$"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: " ", with: "")
        }
    }

    /// A creator may pin some stops and narrate the others. Recover only
    /// locations already parsed from a labeled line, never stray sign text.
    static func mergingPins(_ parsed: [SocialCafe], from evidence: [SocialEvidence], written: [SocialCafe],
                            supported: [SocialCafe], candidates: [Candidate]) -> [SocialCafe] {
        let names = Set(written.map { $0.name.placeWords })
        let cards = parsed.filter { $0.tag?.cityOnly == true && $0.tag?.street.isEmpty == false &&
            !$0.confirmedManually && $0.selectedID == nil }
        let rows = supported.filter { !names.contains($0.name.placeWords) || $0.confirmedManually || $0.selectedID != nil }
        let stops = cards.isEmpty || SocialCafeTag.hasPrivateAddress("", evidence: evidence) ? rows :
            attachingUnique(cards, to: rows, requireListing: true)
        let possible = parsed.filter { $0.tag == nil && $0.requiresLocationConfirmation == true && !$0.city.isEmpty }
        guard !possible.isEmpty else { return written + stops }

        var labels = [(text: String, second: Int)]()
        for block in evidence where !promotional(block.text) {
            for row in businessText(block.text).split(whereSeparator: \.isNewline) {
                guard let marker = row.range(of: #"(?i)📍\s*|\b(?:location|cafe|coffee shop|coffee spot)\s*:\s*"#,
                                             options: .regularExpression) else { continue }
                labels.append((String(row[marker.upperBound...]).placeWords + " ", block.position))
            }
        }
        guard !labels.isEmpty else { return written + stops }
        var times = [UUID: Int]()
        var seen = Set((written + stops).map { $0.query.placeWords })
        let pins = possible.filter { place in
            // A pin may say “Shop (district)” while a verified stop
            // has the same district and the post's broader town. Keep
            // the combined listing rather than inventing a second stop.
            if place.area.isEmpty, stops.contains(where: {
                $0.name.placeWords == place.name.placeWords && !$0.area.isEmpty &&
                    $0.area.townKey == place.city.townKey && !$0.choices.isEmpty
            }) { return false }
            let key = place.query.placeWords
            let afterIn = [place.name, "in", place.area, place.city].joined(separator: " ").placeWords
            guard let label = labels.first(where: { $0.text.hasPrefix(key + " ") || $0.text.hasPrefix(afterIn + " ") }),
                  seen.insert(key).inserted else { return false }
            times[place.id] = label.second
            return true
        }
        guard !pins.isEmpty else { return written + stops }

        // A city-only match cannot tell us which branch was shown. Keep the
        // more specific query, with no choice copied from the broad search.
        func retain(_ place: SocialCafe) -> Bool {
            guard !place.confirmedManually, place.selectedID == nil,
                  place.area.isEmpty, place.tag?.street.isEmpty != false else { return true }
            return !pins.contains {
                !$0.area.isEmpty && $0.name.placeWords == place.name.placeWords && $0.city.townKey == place.city.townKey
            }
        }
        for stop in stops {
            times[stop.id] = candidates.first { $0.name.placeWords == stop.name.placeWords }?.second
        }
        let media = (stops.filter(retain) + pins).sorted { (times[$0.id] ?? .max) < (times[$1.id] ?? .max) }
        return written.filter(retain) + media
    }

    private enum Channel { case caption, frame, voice, track }
    private struct Passage {
        var channel: Channel
        var second: Int
        var words: String
    }

    /// Extract bounded, verbatim name spans. Keep case as evidence of a
    /// proper name, while matching its spelling across channels without case.
    private static let proper = try? NSRegularExpression(
        pattern: #"(?<![\p{L}\p{N}])\p{Lu}[\p{L}\p{M}’'\d-]{1,34}(?: (?:[\p{Lu}][\p{L}\p{M}’'\d-]{1,34}|&|and|de|del|of|the|coffee|cafe|roasters)){0,5}(?![\p{L}\p{M}\p{N}’'-])"#
    )

    /// Remove contact references *before* extracting capitalized spans or
    /// stripping punctuation. A boundary prevents a lead on one side of a
    /// handle from introducing unrelated words on the other side.
    private static let references: NSRegularExpression? = {
        let link = #"(?:[a-z][\w+.-]{0,15}://|www\.|mailto:|tel:)\S+"#
        let account = #"(?:[\p{L}\p{M}\d_.%+'-]{1,96})?[@＠]\h*[\p{L}\p{M}\d_.%+'/-]+"#
        let hashtag = #"[#＃](?=[\p{L}_])[\p{L}\p{M}\d_]+"#
        let domain = #"\b(?:[\p{L}\d_-]{1,63}\.)+[\p{L}]{2,63}\b(?:[/:?#]\S*)?"#
        let identifier = #"\b[\p{L}\p{M}\d.-]*_[\w.-]+"#
        // A multiword creator credit can leave a plausible shop name
        // after its first token is removed. Discard the rest of that
        // clause. Keep a separate sentence or line as independent text.
        let source = [link, account, hashtag, domain, identifier].joined(separator: "|")
        let tail = #"(?:(?<![.!?;])[^.!?;\r\n]*)?"#
        return try? NSRegularExpression(pattern: "(?:" + source + ")" + tail, options: [.caseInsensitive])
    }()

    private static func businessText(_ text: String) -> String {
        guard text.rangeOfCharacter(from: CharacterSet(charactersIn: "@＠#＃._:")) != nil else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return references?.stringByReplacingMatches(in: text, range: range, withTemplate: "\n") ?? ""
    }

    /// Only use a near spelling to request a directory check. Both the
    /// final venue spelling and locality must be exact on the returned listing.
    private static func spokenVariant(_ key: String, at second: Int, voice: [Passage]) -> Bool {
        let compact = key.replacingOccurrences(of: " ", with: "")
        let words = key.split(separator: " ").count
        guard (8...36).contains(compact.count), words <= 4 else { return false }
        let tolerance = min(2, compact.count / 8)
        var matches = Set<String>()
        for clip in voice where abs(second - clip.second) <= 6 {
            let pieces = clip.words.split(separator: " ")
            for index in pieces.indices where ["at", "called", "visited", "to", "by", "from", "named", "is"].contains(pieces[index]) {
                let after = pieces.dropFirst(index + 1)
                for length in max(1, words - 1)...(words + 1) where length <= after.count {
                    let name = after.prefix(length).joined()
                    guard abs(compact.count - name.count) <= tolerance else { continue }
                    if distance(compact, name, within: tolerance) { matches.insert(name) }
                }
            }
        }
        return matches.count == 1
    }

    private static func distance(_ lhs: String, _ rhs: String, within tolerance: Int) -> Bool {
        let right = Array(rhs)
        var last = Array(0...right.count)
        for (index, char) in lhs.enumerated() {
            var current = [index + 1]
            for j in right.indices {
                current.append(min(last[j] + (right[j] == char ? 0 : 1), last[j + 1] + 1, current[j] + 1))
            }
            guard current.min() ?? 0 <= tolerance else { return false }
            last = current
        }
        return last[right.count] <= tolerance
    }

    static func promotional(_ text: String) -> Bool {
        text.recipeContains(#"\b(?:sponsor\w*|promo(?:tion)?|paid partnership|use my code|presented by|brought to you|advertisement|gifted by|discount code|thanks to|affiliate)\b"#)
    }

    /// A brand on a retail product is not a storefront sign.
    static func merchandise(_ text: String) -> Bool {
        text.recipeContains(#"\b(?:coffee (?:mugs?|makers?|grinders?|machines?|beans|bags?)|tasting notes|net (?:wt|weight)|roast date|packaging|subscription|merch|price list)\b"#)
    }

    static func describesCoffeeCounter(_ text: String) -> Bool {
        SocialCafeTag.hasCoffeeContext(text) &&
            text.recipeContains(#"\b(?:lounge|bar|restaurant|inn|hotel|bakery|bistro|guesthouse)\b"#)
    }

    /// A neighborhood is not always the postal city. Preserve it alongside
    /// a town independently named in the written post and nearby narration.
    /// A competing town or an unsupported guess supplies no new context.
    private static func repeatedTown(_ post: SocialPublicPost, _ evidence: SocialPostEvidence,
                                     near second: Int, excluding district: String) -> String? {
        let pattern = #"\b(?:[Ii]n|[Aa]round|[Nn]ear) ((?:\p{Lu}[\p{L}\p{M}-]{1,32})(?: \p{Lu}[\p{L}\p{M}-]{1,32}){0,3})"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let written = " " + businessText(post.caption).replacingOccurrences(
            of: #"['’][sS]\b"#, with: "", options: .regularExpression
        ).placeWords + " "
        var found = [String: String]()
        for clue in evidence.audio + evidence.subtitles where abs(clue.position - second) <= 14 {
            let line = businessText(clue.text)
            for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                guard let range = Range(match.range(at: 1), in: line),
                      let town = SocialCafeTag.printedTown(String(line[range])), town.townKey != district.townKey,
                      written.contains(" " + town.placeWords + " ") else { continue }
                found[town.townKey] = town
            }
        }
        return found.count == 1 ? found.values.first : nil
    }

    /// In a narrated list the creator may put just a name on the screen.
    /// Extract short titles separately from general prose. Neither title
    /// case, punctuation nor the word "coffee" alone proves a business.
    private static func tourLabel(_ line: String) -> String? {
        let label = line.trimmingCharacters(in: .punctuationCharacters).replacingOccurrences(
            of: #"\s+(?:[Ii] (?:think|love|like)|is|has|was|serves)\b.*$"#, with: "", options: .regularExpression)
        let parts = label.split(separator: " ")
        guard (1...5).contains(parts.count), (5...60).contains(label.count),
              label.recipeContains(#"^\p{L}[\p{L}\p{M} ’'&-]+$"#),
              !label.recipeContains(#"\b(?:and|but|are|to|of|go|going|she|he|if|so|i|now|lots?|again|first|very|always|every|next|then|beautiful|such|how|really|coffee bar|across|street|great|behind|from)\b"#)
        else { return nil }
        let segments = label.components(separatedBy: " at ")
        // Avoid interpreting mixed-case sentence fragments or an isolated
        // lowercase word as a title. A lowercase multiword card still needs
        // both a nearby introduction and an exact directory result.
        guard SocialCafeTag.isShopName(label) || segments.count == 2 ||
                SocialCafeTag.displayName(label) || (label == label.lowercased() && parts.count > 1)
        else { return nil }
        guard segments.count <= 2, segments.allSatisfy({
            $0.count >= 3 && SocialCafeTag.businessLabel($0.capitalized, corroborated: true) != nil
        }) else { return nil }
        return label
    }

    /// A business operating inside another can have a two-part trade
    /// name. An exact standalone sign repeated in a full spoken sentence
    /// is stronger evidence than a generic title or approximate spelling.
    private static func compoundSign(_ label: String, screen: [Passage], speech: [Passage]) -> Bool {
        let parts = label.components(separatedBy: " at ")
        guard parts.count == 2, parts.allSatisfy(SocialCafeTag.displayName),
              parts.allSatisfy({ SocialCafeTag.businessLabel($0, corroborated: true) != nil }),
              !label.recipeContains(#"\b(?:coffee|tea|breakfast|brunch|lunch|dinner|food|friends?|family|m[ou]m|dad|aunt\w*|grand\w*|house|home|sleep|night|morning|drinks?|work|my|our|us|you|me|meet|sitting|staying|view|day|every|weekend|first|last|next)\b"#)
        else { return false }
        let token = " " + label.placeWords + " "
        return screen.contains { frame in
            frame.words == token && speech.contains { said in
                abs(frame.second - said.second) <= 3 && said.words != token && said.words.contains(token)
            }
        }
    }

    /// An ordinal can be part of a name as well as a stop marker.
    /// Keep the complete title only with a distinctive multiword tail,
    /// then require an independent utterance and an exact directory hit.
    private static func ordinalBrand(_ title: String) -> String? {
        let words = title.split(separator: " ")
        guard (3...5).contains(words.count), SocialCafeTag.displayName(title),
              let first = words.first?.lowercased(),
              ["first", "second", "third", "fourth", "fifth"].contains(first) else { return nil }
        let tail = words.dropFirst().joined(separator: " ")
        guard SocialCafeTag.businessLabel(tail, corroborated: true) != nil,
              !tail.recipeContains(#"\b(?:stop|spot|choice|place|visit|day|morning|time|round)\b"#) else { return nil }
        return title
    }

    /// A hotel or restaurant name is only a coffee stop when it is
    /// explicitly linked to coffee and named in a second observation.
    private static func counterName(_ line: String) -> String? {
        guard let range = line.range(of: #"(?<![\p{L}\d])(?:\p{Lu}[\p{L}’'-]+ ){1,4}(?:Hotel|Restaurant|Inn|Lounge)\b"#,
                                     options: .regularExpression) else { return nil }
        let name = String(line[range]).trimmingCharacters(in: .punctuationCharacters).recipeTrim
        let base = name.split(separator: " ").dropLast().joined(separator: " ")
        guard SocialCafeTag.businessLabel(base, corroborated: true) != nil else { return nil }
        return name
    }

    private static let stopNumbers: Set<String> = {
        var values = Set((1...24).map(String.init))
        for language in ["en", "es"] {
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: language)
            formatter.numberStyle = .spellOut
            for number in 1...24 {
                if let text = formatter.string(from: NSNumber(value: number)) { values.insert(text.placeWords) }
            }
        }
        return values
    }()

    private static func stopHeading(_ line: String) -> Bool {
        guard line.count <= 36 else { return false }
        let heading = line.placeWords
        if heading.recipeContains(#"^(?:first|next|last|final) stop$"#) { return true }
        let number = heading.replacingOccurrences(of: #"^(?:stop|spot|parada|no) "#, with: "", options: .regularExpression)
        return stopNumbers.contains(number)
    }

    /// An ordered series can carry its own grouping even when the author
    /// didn't write a heading. Distinct positions and a named store are
    /// required, so recipe instructions do not turn into a route.
    private static func hasOrderedStops(_ caption: String, _ evidence: SocialPostEvidence) -> Bool {
        guard let ordinal else { return false }
        var numbers = Set<Int>()
        var coffee = false
        for raw in [caption] + evidence.frames.prefix(48).map(\.text) where raw.contains(where: \.isNumber) {
            let rows = raw.split(whereSeparator: \.isNewline).prefix(48)
            for (i, item) in rows.enumerated() {
                guard item.utf8.count <= 192 else { continue }
                let line = String(item).recipeTrim
                guard let match = ordinal.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                      let span = Range(match.range, in: line),
                      let value = Int(line[span].filter(\.isNumber)), (1...24).contains(value) else { continue }
                var title = String(line[span.upperBound...]).recipeTrim
                if title.isEmpty, rows.indices.contains(i + 1) { title = String(rows[i + 1]).recipeTrim }
                title = title.components(separatedBy: CharacterSet(charactersIn: "|·•∙–—")).first?.recipeTrim ?? ""
                guard SocialCafeTag.displayName(title), !title.hasRecipeAction,
                      SocialCafeTag.businessLabel(title, corroborated: true) != nil else { continue }
                coffee = coffee || SocialCafeTag.isShopName(title)
                numbers.insert(value)
                if coffee && numbers.count >= 2 { return true }
            }
        }
        return false
    }

    private static func printedStops(_ post: SocialPublicPost, evidence: SocialPostEvidence, city: String,
                                     tour: Bool, blocked: Set<Int>) -> [Candidate] {
        let visual = panels(evidence.frames, city: city, blocked: blocked)
        let written = tour && post.caption.contains(where: \.isNumber)
            ? panels([.init(kind: .frame, position: 0, text: post.caption)], city: city, written: true) : []
        let cards = written + visual
        let indexed = cards.filter { $0.index != nil }
        let ordered = tour && Set(indexed.compactMap(\.index)).count >= 2 &&
            indexed.contains { SocialCafeTag.isShopName($0.name) }
        // Two independent versions of an ordered route can agree on
        // storefronts without ever identifying the municipality. Keep
        // only exact index/name pairs, without starting any searches.
        if ordered, city.isEmpty, !written.isEmpty, !visual.isEmpty,
           post.caption.asciiCafe.recipeContains(#"\b(?:cafes|coffee (?:shops|spots|tour|stops|crawl|walk)|cafe (?:stops|tour|crawl|walk))\b"#),
           indexed.allSatisfy({ $0.locations.isEmpty && $0.street.isEmpty }) {
            let byNumber = Dictionary(grouping: indexed, by: \.index)
            var unique = Set<String>()
            let local = written.compactMap { line -> Candidate? in
                guard let matches = byNumber[line.index], matches.contains(where: { !$0.written }),
                      matches.allSatisfy({ $0.name.placeWords == line.name.placeWords }),
                      SocialCafeTag.isShopName(line.name), SocialCafeTag.businessLabel(line.name) != nil,
                      !line.name.hasRecipeAction, unique.insert(line.name.placeWords).inserted else { return nil }
                return Candidate(name: line.name, city: "", second: line.second, supportedByAuthor: true,
                                 supportedBySign: true, introduced: true)
            }
            if local.count >= 2 { return local }
        }
        var results = [Candidate]()
        var seen = Set<String>()
        for card in cards {
            let numbered = ordered && card.index != nil
            guard numbered || (!card.street.isEmpty && SocialCafeTag.isShopName(card.name)),
                  !card.name.hasRecipeAction else { continue }
            let explicit = card.locations.count == 2 ? card.locations.last : nil
            if let explicit, !city.isEmpty, explicit.townKey != city.townKey { continue }
            let town = explicit ?? (city.isEmpty ? card.locations.last ?? "" : city)
            guard !town.isEmpty, town.townKey != card.name.townKey else { continue }
            let label = card.locations.first.flatMap { $0.townKey == town.townKey ? nil : $0 }
            let key = card.name.placeWords + "|" + town.townKey + "|" + (label?.townKey ?? "")
            guard seen.insert(key).inserted else { continue }
            // Frame-adjacent prose cannot enter the search. Only a fully
            // formed printed address or a label beside a written index may.
            let area = card.written || explicit != nil ? label ?? "" : ""
            results.append(.init(name: card.name, city: town, second: card.second,
                                 supportedByAuthor: card.written, supportedBySign: !card.written,
                                 introduced: true, exactListingOnly: true, district: area,
                                 street: card.written ? card.street : "", nearbyLabel: label,
                                 printedStreet: card.street.isEmpty ? nil : card.street))
        }
        return results
    }

    /// For a guide with two columns (shop and locality), establish the
    /// order from independently recognizable shop names. Use the same
    /// order for adjacent unmarked names only if there is no conflict.
    /// Every column-derived stop must pass an exact directory check.
    private static func guideEntries(_ post: SocialPublicPost, _ evidence: SocialPostEvidence,
                                     city: String, blocked: Set<Int>) -> [Candidate] {
        var rows = [(left: String, right: String, second: Int, authored: Bool, named: Int?)]()
        var order = Set<Int>()
        func add(_ text: String, at second: Int, authored: Bool) {
            guard rows.count < 32, !promotional(text), !Task.isCancelled else { return }
            for item in text.split(whereSeparator: \.isNewline).prefix(80) {
                guard rows.count < 32, item.utf8.count <= 192,
                      item.contains(where: { "|•·—–-".contains($0) }) else { continue }
                let row = String(item).asciiCafe.recipeTrim
                let cells = row.components(separatedBy: CharacterSet(charactersIn: "|•·—–"))
                var pair = cells.map(\.recipeTrim)
                if pair.count == 1 { pair = row.components(separatedBy: " - ").map(\.recipeTrim) }
                guard pair.count == 2, !pair.contains(""), !row.recipeContains(#"[@＠#＃_:]|://|\d"#) else { continue }
                if pair[0].first == "📍" { pair[0] = String(pair[0].dropFirst()).recipeTrim }
                let indices = pair.indices.filter { SocialCafeTag.isShopName(pair[$0]) && SocialCafeTag.displayName(pair[$0]) }
                guard indices.count <= 1 else { continue }
                if let named = indices.first { order.insert(named) }
                rows.append((pair[0], pair[1], second, authored, indices.first))
            }
        }
        add(post.caption, at: 0, authored: true)
        for frame in evidence.frames where !blocked.contains(frame.position) {
            add(frame.text, at: frame.position, authored: false)
        }
        guard !order.isEmpty else { return [] }
        var seen = Set<String>()
        return rows.compactMap { row in
            guard let nameIndex = row.named ?? (order.count == 1 && !city.isEmpty ? order.first : nil),
                  let shop = SocialCafeTag.businessLabel(nameIndex == 0 ? row.left : row.right, corroborated: true),
                  SocialCafeTag.displayName(shop), !shop.hasRecipeAction,
                  let locality = SocialCafeTag.printedTown(nameIndex == 0 ? row.right : row.left),
                  locality.townKey != shop.townKey, shop.townKey != city.townKey else { return nil }
            let district = city.isEmpty || locality.townKey == city.townKey ? "" : locality
            let town = city.isEmpty ? locality : city
            guard seen.insert([shop, district, town].map(\.placeWords).joined(separator: "|")).inserted else { return nil }
            return Candidate(name: shop, city: town, second: row.second, supportedByAuthor: row.authored,
                             supportedBySign: !row.authored, introduced: true, exactListingOnly: true, district: district)
        }
    }

    /// Keep only the immediately following title in a short visual run.
    /// A transition to another shop or any intervening card ends the run.
    private static func adjacentLabels(_ frames: [SocialEvidence], blocked: Set<Int>) -> [String: String] {
        var pending: (key: String, second: Int)?
        var result = [String: String]()
        var ambiguous = Set<String>()
        for frame in frames {
            if Task.isCancelled { break }
            let prior = pending
            pending = nil
            guard (0...Int(SocialPublicPost.maxSeconds)).contains(frame.position),
                  frame.text.utf8.count <= 120, !blocked.contains(frame.position) else { continue }
            let lines = frame.text.asciiCafe.components(separatedBy: .newlines).map(\.recipeTrim)
            guard lines.count <= 2 else { continue }
            let name: String
            if SocialCafeTag.isShopName(lines[0]), SocialCafeTag.displayName(lines[0]) {
                name = lines[0].placeWords
                if lines.count == 1 { pending = (name, frame.position); continue }
            } else if lines.count == 1, let prior, (1...9).contains(frame.position - prior.second) {
                name = prior.key
            } else { continue }
            guard let area = SocialCafeTag.printedTown(unmarked(lines.last ?? "")), !ambiguous.contains(name) else { continue }
            if let old = result[name], old.townKey != area.townKey {
                ambiguous.insert(name)
                result[name] = nil
            } else { result[name] = area }
        }
        return result
    }

    /// Pair a dedicated location slate with just one storefront. A
    /// capitalized word, destination or personal town cannot supply it.
    /// A slide number is not a clock, so never pair separate photos.
    private static func isolatedVisit(_ post: SocialPublicPost, _ evidence: SocialPostEvidence) -> Candidate? {
        guard post.album == nil, !evidence.truncated, !evidence.blocks.isEmpty,
              evidence.blocks.count <= 48, !promotional(post.caption) else { return nil }
        var stop: (name: String, time: Int, authored: Bool)?
        var location: (town: String, time: Int)?
        let entries = [SocialEvidence(kind: .frame, position: 0, text: post.caption)] + evidence.blocks
        for (i, part) in entries.enumerated() {
            guard !Task.isCancelled, !promotional(part.text), !SocialCafeTag.rejectsVisit(part.text),
                  !merchandise(part.text) else { return nil }
            let line = part.text.asciiCafe.recipeTrim
            guard line.utf8.count <= 480, !line.contains(where: \.isNewline),
                  publicAddressContext(line), !line.recipeContains(#"[@＠#＃_]|://|\b(?:family|sister|brother|me|my house|friends?|personal|school)\b"#)
            else { continue }
            if line.recipeContains(#" (?:coffee|cafe|espresso) (?:stop|spot|shop)$"#),
               let town = Geography(caption: line, evidence: []).guideTown {
                if let location, location.town.townKey != town.townKey { return nil }
                location = (town, part.position)
                continue
            }
            let titles = SocialCafeTag.storefronts(in: line)
            if let title = titles.first {
                guard titles.count == 1, title.introduced || line == title.name,
                      stop == nil || stop?.name.placeWords == title.name.placeWords else { return nil }
                if stop == nil { stop = (title.name, part.position, i == 0) }
                continue
            }
            guard line.utf8.count <= 160 else { continue }
            let local: String?
            if let heading = line.recipeGroups(#"^(?:(?:our|my|the) |(?:we|i) (?:found|visited|tried) (?:a|the) )?(?:coffee|cafe|espresso)(?: (?:break|date|stop|spot|shop))? in (.+?)[.!]?$"#).first {
                local = heading
            } else if part.kind == .speech {
                local = line.recipeGroups(#"^(?:we are|we['’]re|i am|i['’]m) (?:here |now )?in (.+?)[.!]?$"#).first
            } else {
                let fields = line.components(separatedBy: ",").map(\.recipeTrim)
                let region = fields.count == 2 && fields[1].count == 2 && fields[1].allSatisfy(\.isUppercase)
                let label = fields[0].recipeGroups(#"^(?:📍|📌|city\s*:|location\s*:)\h*(.+)$"#).first
                local = region ? label ?? fields[0] : fields.count == 1 ? label : nil
            }
            guard let local, let town = SocialCafeTag.printedTown(local) else { continue }
            if let location, location.town.townKey != town.townKey { return nil }
            location = (town, part.position)
        }
        guard let stop, let location, stop.name.townKey != location.town.townKey,
              abs(stop.time - location.time) <= 6,
              stop.authored || SocialCafeTag.hasCoffeeContext(post.caption) || post.caption.isEmpty else { return nil }
        return Candidate(name: stop.name, city: location.town, second: stop.time, supportedByAuthor: stop.authored,
                         supportedBySign: false, introduced: true, exactListingOnly: true)
    }

    /// A title and the following district and town can disprove a
    /// proposed location. They still need a spoken visit to establish it.
    private static func titleAndLocality(_ title: SocialEvidence, _ line: SocialEvidence)
        -> (shop: String, area: String, town: String)? {
        guard (0...Int(SocialPublicPost.maxSeconds)).contains(title.position),
              (0...Int(SocialPublicPost.maxSeconds)).contains(line.position),
              (1...7).contains(line.position - title.position), line.text.contains(","), line.text.utf8.count <= 144,
              let shop = SocialCafeTag.businessLabel(title.text), SocialCafeTag.displayName(shop),
              !shop.recipeContains(#"\b(?:our|my|family|personal|sponsor|team|home)\b"#) else { return nil }
        let labels = line.text.components(separatedBy: ",").map(\.recipeTrim)
        guard labels.count == 2, let town = SocialCafeTag.printedTown(labels[1]),
              let area = SocialCafeTag.printedTown(labels[0]), area.townKey != town.townKey,
              shop.townKey != area.townKey, shop.townKey != town.townKey else { return nil }
        return (shop, area, town)
    }

    /// Only veto a competing inferred town. Never propose a location
    /// from an adjacent card alone, and never apply this across a tour.
    private static func signTowns(_ evidence: [SocialEvidence]) -> [String: Set<String>] {
        var result = [String: Set<String>]()
        let frames = evidence.filter { $0.kind == .frame }
        for (title, line) in zip(frames, frames.dropFirst()) {
            guard !Task.isCancelled else { break }
            if let pair = titleAndLocality(title, line) {
                result[pair.shop.placeWords, default: []].insert(pair.town.townKey)
            }
        }
        return result
    }

    /// A single final utterance may contain several sentences. Align
    /// only the exact phrase already approved for this sign, without
    /// splitting its words into independent searches or recipe evidence.
    private static func timedVisit(_ part: SocialEvidence, name: String, at second: Int,
                                    blocked: Set<Int>) -> Bool {
        guard let marks = part.speechTimes, part.channel != .timed,
              part.text.utf8.count <= 900, marks.count <= 128,
              !promotional(part.text), !merchandise(part.text), !SocialCafeTag.rejectsVisit(part.text),
              businessText(part.text) == part.text, SocialCafeTag.safeDirectoryText(part.text),
              let span = part.text.range(of: name, options: [.caseInsensitive, .diacriticInsensitive]),
              SocialCafeTag.describesVisit(part.text, name: name, span: span) else { return false }
        let words = part.text.split(whereSeparator: \.isWhitespace)
        let title = name.placeWords.split(separator: " ")
        guard marks.count == words.count, !title.isEmpty, words.count > title.count,
              let i = words.firstIndex(where: { $0.startIndex == span.lowerBound }),
              i > 0, i + title.count <= words.count else { return false }
        let last = i + title.count - 1
        let lead = i - 1
        let stop: (Substring) -> Bool = { word in word.last.map { ".!?。！？".contains($0) } ?? false }
        guard ["at", "visited", "chez", "visitamos", "en", "em"].contains(words[lead].lowercased()),
              !words[lead..<last].contains(where: stop),
              words[i...last].map({ String($0).placeWords }) == title.map(String.init),
              marks[lead].confidence >= 0.5,
              marks[lead].start >= 0, marks[last].end <= SocialPublicPost.maxSeconds,
              (0...5).contains(marks[last].end - marks[lead].start) else { return false }
        // A category word can be less clear than the name. Keep the
        // exact spelling requirement for every word, including that
        // category. Require two confident identifying words and a
        // confident name overall before tolerating one weak edge label.
        let weak = (i...last).filter { marks[$0].confidence < 0.5 }
        if let edge = weak.first {
            guard weak.count == 1, edge == i || edge == last, marks[edge].confidence > 0,
                  SocialCafeTag.hasCoffeeContext(String(words[edge])),
                  title.filter({ !SocialCafeTag.hasCoffeeContext(String($0)) }).count >= 2,
                  marks[i...last].reduce(0, { $0 + $1.confidence }) >= 0.5 * Double(title.count) else { return false }
        }
        let interval = Int(marks[lead].start)...Int(marks[last].end)
        guard interval.allSatisfy({ abs(second - $0) <= 6 && !blocked.contains($0) }) else { return false }
        if abs(second - part.position) <= 6 { return true }
        // A late re-alignment requires evidence of a new sentence before
        // the visit. Never infer a boundary from elapsed time alone.
        guard let previous = words[..<lead].lastIndex(where: stop),
              words[previous].count > 3, marks[previous].confidence >= 0.5,
              marks[lead].start - marks[previous + 1].start <= 5 else { return false }
        return true
    }

    /// When a title cuts to a two-part locality, require the same name
    /// in a nearby spoken visit before searching it. A title alone, two
    /// unrelated slides or a non-local branch cannot authorize a lead.
    private static func introducedCards(_ post: SocialPublicPost, _ evidence: SocialPostEvidence,
                                        city: String?, blocked: Set<Int>) -> [Candidate] {
        let useSpeechTimes = !evidence.truncated && evidence.subtitles.isEmpty && post.subtitles == nil &&
            post.album == nil && !post.missingDescription && post.nonCafeTag == nil &&
            post.taggedCafe == nil && post.venueToCheck == nil && !evidence.notices.cafes
        guard evidence.frames.count >= 2, evidence.frames.contains(where: { $0.text.contains(",") }) else { return [] }
        var words = [Int: [String]]()
        var measured = [SocialEvidence]()
        for part in evidence.audio + evidence.subtitles where !blocked.contains(part.position) {
            guard part.text.utf8.count <= 900, SocialCafeTag.hasCoffeeContext(part.text),
                  !part.text.recipeContains(#"[@＠#＃]|://|\b(?:friend|sister|brother|family|school|private|home)\b"#) else { continue }
            if useSpeechTimes, let end = part.speechTimes?.last?.end, end > Double(part.position + 6) {
                measured.append(part)
            } else {
                words[part.position, default: []].append(" " + businessText(part.text).placeWords + " ")
            }
        }
        guard !words.isEmpty || !measured.isEmpty else { return [] }
        // Do not use a corrected timestamp to bypass a contrary statement
        // elsewhere, including the caption or a separate image description.
        let scope = measured.isEmpty ? [] : [post.caption] + evidence.blocks.map(\.text)
        func agrees(_ name: String, town: String) -> Bool {
            guard scope.count <= 32 else { return false }
            for text in scope {
                guard !Task.isCancelled, deniedNames(in: text).isEmpty else { return false }
                let stores = SocialCafeTag.explicitStores(in: text)
                guard stores.allSatisfy({ $0.name.placeWords == name.placeWords }) else { return false }
                let context = townContext(in: text, store: stores.first?.span)
                if context == .blocked || (context.name != nil && context.name?.townKey != town.townKey) { return false }
            }
            return true
        }
        var result = [Candidate]()
        var seen = Set<String>()
        for (title, line) in zip(evidence.frames, evidence.frames.dropFirst()) {
            if result.count >= 24 || Task.isCancelled { break }
            guard !blocked.contains(line.position), !blocked.contains(title.position),
                  let (shop, area, town) = titleAndLocality(title, line),
                  city == nil || city?.townKey == town.townKey else { continue }
            let phrases = ["at", "visited", "chez", "visitamos", "en", "em"].map { " " + $0 + " " + shop.placeWords + " " }
            let aligned = ((title.position - 6)...(title.position + 6)).contains { second in
                words[second]?.contains(where: { line in phrases.contains(where: { line.contains($0) }) }) == true
            }
            let timed = !aligned && !measured.isEmpty && SocialCafeTag.isShopName(shop) &&
                measured.contains { timedVisit($0, name: shop, at: title.position, blocked: blocked) } &&
                agrees(shop, town: town)
            guard aligned || timed, seen.insert([shop, town, area].map(\.placeWords).joined(separator: "|")).inserted else { continue }
            result.append(.init(name: shop, city: town, second: title.position, supportedByAuthor: false,
                                supportedBySign: true, introduced: true, exactListingOnly: true,
                                requiresCity: timed, district: area,
                                nearbyLabel: timed ? area : nil, explicitLocality: timed))
        }
        return result
    }

    /// In a photo guide a pin can mark a neighborhood below the title,
    /// or appear between the title and neighborhood on the same card.
    /// Never use a neighboring photo to fill either cell. Initially ask
    /// for the business and known city only. A local directory match
    /// must independently confirm the suggested smaller area.
    private static func markedStop(_ text: String, city: String, second: Int, localGuide: Bool) -> Candidate? {
        guard !city.isEmpty, text.utf8.count <= 480, !promotional(text),
              !text.recipeContains(#"[@＠#＃_]|://|[.]\p{L}{2,}\b"#),
              text.contains(where: ornaments.contains) || localGuide && text.contains(where: \.isNewline) else { return nil }
        var lines = text.split(whereSeparator: \.isNewline).prefix(4).map { String($0).asciiCafe.recipeTrim }
        guard var line = lines.first, line.utf8.count <= 184 else { return nil }
        if stopHeading(line), lines.count > 1 {
            lines.removeFirst()
            line = lines[0]
        }
        if let marker = ordinal?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
           let span = Range(marker.range, in: line) { line = String(line[span.upperBound...]).recipeTrim }
        let pinned = line.first.map(pinMarks.contains) == true
        let content = unmarked(line)
        let name: String
        let whereText: String
        if let position = content.firstIndex(where: pinMarks.contains) {
            name = unmarked(String(content[..<position]))
            whereText = unmarked(String(content[position...]))
        } else if pinned, let start = content.range(of: " ("), content.hasSuffix(")") {
            name = String(content[..<start.lowerBound])
            whereText = String(content[start.upperBound...].dropLast())
        } else {
            guard lines.count > 1,
                  lines[1].first.map(pinMarks.contains) == true || line.contains(where: ornaments.contains) ||
                    (localGuide && lines.count == 2 && SocialCafeTag.isShopName(content))
            else { return nil }
            name = content
            whereText = unmarked(lines[1])
        }
        guard let label = SocialCafeTag.businessLabel(name, corroborated: true),
              SocialCafeTag.displayName(label), !label.hasRecipeAction,
              !label.recipeContains(#"\b(?:my|our|sister|friend|team|house|family|staff|personal)\b"#) else { return nil }
        let parts = whereText.components(separatedBy: columns).map(\.recipeTrim)
        guard (1...2).contains(parts.count), let location = parts.first.flatMap(SocialCafeTag.printedTown),
              (parts.count == 1 || parts.last?.townKey == city.townKey),
              location.townKey != label.townKey, label.townKey != city.townKey else { return nil }
        return Candidate(name: label, city: city, second: second, supportedByAuthor: false,
                         supportedBySign: true, introduced: true, exactListingOnly: true,
                         nearbyLabel: location.townKey == city.townKey ? nil : location,
                         explicitLocality: text.contains(where: pinMarks.contains))
    }

    /// In an unnumbered caption, require two distinct, independently
    /// named stores. Repetition of a single logo does not establish a tour.
    private static func writtenStops(_ caption: String) -> [String] {
        guard caption.utf8.count <= 8192, caption.contains("\n") || caption.contains(" and ") || caption.contains(" & "),
              SocialCafeTag.hasCoffeeContext(caption), !promotional(caption) else { return [] }
        let names = caption.split(whereSeparator: \.isNewline).prefix(48).flatMap { raw -> [String] in
            let line = String(raw).asciiCafe.recipeTrim
            guard line == businessText(line) else { return [] }
            return SocialCafeTag.storefronts(in: line, guide: true).filter(\.introduced).map(\.name)
        }
        return Set(names.map(\.placeWords)).count > 1 ? names : []
    }

    /// Preserve order within each spoken sentence. Unlike the usual
    /// single-shop reader this can bind more than one location, but only
    /// when each name and its following locality form one contiguous pair.
    private static let spokenRow: NSRegularExpression? = {
        let visit = #"\b(?i:visited|went to|stopped (?:at|by)|picked|try|called|named|(?:then|next|finally|first stop|next stop|last stop|stop|shop|cafe|spot)(?:(?: (?:is|was))?(?: called)?\s*[:,–—-]?))\h+"#
        let word = #"\p{Lu}[\p{L}\p{M}’'-]{1,30}"#
        let title = word + #"(?: (?:(?:&|and|of|de|del|the) )?"# + word + #"){0,4}"#
        let join = #"(?:\h*,\h*(?:(?:over )?in\h+)?|\h+(?:over )?in\h+)"#
        return try? NSRegularExpression(
            pattern: "(?:" + visit + #"|(?:^|[.!?;]\h*))("# + title + ")" + join +
            "(" + Geography.proper + #")(?:,\h*("# + Geography.proper + #"))?(?=$|[.!?,;]|\h+\p{Ll})"#)
    }()

    private static func spokenStops(_ text: String, city: String, second: Int) -> [Candidate] {
        guard let spokenRow, text.utf8.count <= 900, !promotional(text),
              text.contains(",") || text.contains(" in ") else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return spokenRow.matches(in: text, range: range).prefix(12).compactMap { match in
            guard let title = Range(match.range(at: 1), in: text),
                  let whereText = Range(match.range(at: 2), in: text),
                  let name = SocialCafeTag.businessLabel(String(text[title])),
                  SocialCafeTag.displayName(name), !name.hasRecipeAction,
                  SocialCafeTag.describesVisit(text, name: name, span: title),
                  let location = SocialCafeTag.printedTown(String(text[whereText])),
                  name.townKey != location.townKey, name.townKey != city.townKey else { return nil }
            if city.isEmpty {
                guard SocialCafeTag.isShopName(name), match.range(at: 3).location == NSNotFound,
                      text[title.upperBound..<whereText.lowerBound].lowercased().contains(" in ") else { return nil }
                return Candidate(name: name, city: location, second: second, supportedByAuthor: false,
                                 supportedBySign: false, introduced: true, exactListingOnly: true)
            }
            if !SocialCafeTag.isShopName(name) {
                let before = String(text[..<title.lowerBound].suffix(36))
                guard before.recipeContains(#"\b(?:stop|shop|cafe|spot)(?: (?:is|was))?(?: (?:called|named))?\s*[:–—-]?\s*$"#),
                      !name.recipeContains(#"\b(?:home|family|friends?)\b"#)
                else { return nil }
            }
            if let tail = Range(match.range(at: 3), in: text), String(text[tail]).townKey != city.townKey { return nil }
            return Candidate(name: name, city: city, second: second, supportedByAuthor: false, supportedBySign: false,
                             introduced: true, exactListingOnly: true,
                             nearbyLabel: location.townKey == city.townKey ? nil : location, explicitLocality: true)
        }
    }

    /// Pair a visit with the town on that very card or in that utterance.
    /// A route can cross city lines. An earlier stop is never a location
    /// source for a later one, and these leads require exact Maps matches.
    private static func localizedStops(_ evidence: SocialPostEvidence, city: String,
                                       tour: Bool, regionalGuide: Bool, blocked: Set<Int>) -> [Candidate] {
        var result = [Candidate]()
        var seen = Set<String>()
        let titleTowns = Set(evidence.frames.prefix(12).compactMap { item -> String? in
            let title = item.text.asciiCafe.recipeTrim
            guard title.count <= 100, !promotional(title),
                  let town = title.recipeGroups(#"^(.{2,60}) (?:coffee|cafe) (?:crawl|tour|walk|guide|stops|shops)$"#).first
            else { return nil }
            return SocialCafeTag.printedTown(town)?.townKey
        })
        for part in evidence.blocks where !blocked.contains(part.position) {
            guard result.count < 24, !Task.isCancelled else { break }
            let text = part.text.asciiCafe
            guard !promotional(text) else { continue }
            let name: String
            let town: String
            var district = ""
            var street = ""
            if part.kind == .frame {
                let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                    .prefix(4).map { String($0).recipeTrim }
                let numbered = lines.count == 3 && stopHeading(lines[0])
                if tour, !city.isEmpty, lines.count == 1,
                   let label = lines[0].recipeGroups(#"^(?:stop\s+)?[0-9]{1,2}\s*(?:[.)·•/∙—–:-]|\uFE0F?\u20E3)\s+(.{2,72})$"#).first,
                   let shop = SocialCafeTag.businessLabel(label), SocialCafeTag.displayName(shop),
                   SocialCafeTag.isShopName(shop) {
                    name = shop
                    town = city
                } else {
                    let heading = lines.last.map { titleTowns.contains($0.townKey) } == true
                    guard numbered || (tour && (2...3).contains(lines.count)),
                          let card = SocialCafeTag.addressCard(numbered ? Array(lines.dropFirst()) : lines,
                                                             city: city.isEmpty || regionalGuide ? nil : city,
                                                             coffeeContext: heading) else { continue }
                    name = card.name
                    town = card.city
                    district = card.area
                    street = card.tag?.street ?? ""
                }
            } else {
                let spoken = businessText(text)
                if tour, !regionalGuide {
                    let visits = spokenStops(spoken, city: city, second: part.position)
                    if !visits.isEmpty {
                        for visit in visits where result.count < 24 {
                            let key = [visit.name, visit.city, visit.nearbyLabel ?? ""].map(\.placeWords).joined(separator: "|")
                            if seen.insert(key).inserted { result.append(visit) }
                        }
                        continue
                    }
                }
                guard tour, spoken.recipeContains(#"\b(?:stop|visited|went to|stopped by|at|called|named)\b"#),
                      let visit = SocialCafeTag.locationClue(nil, caption: spoken, evidence: [], introductionOnly: true),
                      SocialCafeTag.isShopName(visit.name), SocialCafeTag.displayName(visit.name) else { continue }
                name = visit.name
                town = visit.city
                district = visit.area
            }
            guard regionalGuide || city.isEmpty || city.townKey == town.townKey, name.townKey != town.townKey,
                  seen.insert([name, town, district, street].map(\.placeWords).joined(separator: "|")).inserted else { continue }
            result.append(.init(name: name, city: town, second: part.position, supportedByAuthor: false,
                                supportedBySign: part.kind == .frame, introduced: true, exactListingOnly: true,
                                district: district, street: street))
        }
        if regionalGuide, Set(result.map { $0.city.townKey }).count < 2 || Set(result.map { $0.name.placeWords }).count < 2 {
            return result.filter { $0.city.townKey == city.townKey }
        }
        return result
    }

    /// A tag for a different shop from the written pin can be a second
    /// stop. Require the actual name and town together in a visit statement.
    static func mentions(_ cafe: SocialCafe, in evidence: [SocialEvidence]) -> Bool {
        guard cafe.tag?.cityOnly != true, !cafe.city.isEmpty else { return false }
        let phrase = " " + cafe.name.placeWords + " in " + cafe.city.placeWords + " "
        for part in evidence where !promotional(part.text) {
            for line in businessText(part.text).split(whereSeparator: \.isNewline) {
                let words = " " + String(line).placeWords + " "
                guard let match = words.range(of: phrase) else { continue }
                let before = String(words[..<match.lowerBound].suffix(52))
                if before.recipeContains(#"\b(?:visit(?:ed)?|went to|stopped by|(?:coffee|breakfast|lunch|brunch|espresso|latte) at)$"#) ||
                    before.recipeContains(#"\b(?:cafe|coffee shop|stop|place|spot|pick)\b.{0,28} (?:is|was|named|called)$"#) {
                    return true
                }
            }
        }
        return false
    }

    /// Burned-in subtitles can cut a sentence between an action and
    /// its object. A short subject and verb cannot identify which shop,
    /// if any, was skipped. Never relax an imperative or a named warning.
    private static func unfinishedAction(_ text: String) -> Bool {
        guard text.utf8.count <= 96, !text.contains(where: \.isNewline) else { return false }
        return text.recipeTrim.recipeContains(
            #"^(?:(?:and|but|so|then) )?(?:i|we|they)(?:['’](?:m|re|ve|d))? (?:(?:also|just|only|already|had|have|was|were|are|decided to|ended up) )?skip(?:ped|ping)?[.!…]*$"#)
    }

    /// A retrospective aside can span speech, subtitles and several
    /// title cards. Its object is local exclusion evidence only. An empty
    /// object means the cue ended early and needs more evidence.
    private static func omittedSubject(_ text: String) -> String? {
        guard text.utf8.count <= 360, !promotional(text), !merchandise(text),
              publicAddressContext(text), !text.recipeContains(#"[@#:/]|\b(?:sponsored|advert|avoid|don['’]t|do not|never|not)\b"#)
        else { return nil }
        let words = text.placeWords
        let report = #"\b(?:reali[sz](?:e|ed|ing)|notic(?:e|ed|ing)|remember(?:ed)?)(?: that)? (?:i|we|id|wed|ive|weve) "#
        let action = #"(?:(?:had|have|accidentally|totally|completely|somehow|just|also|actually) ){0,3}skipped\b"#
        guard let match = words.range(of: report + action, options: .regularExpression),
              let cut = text.range(of: #"\bskipped\b"#, options: [.caseInsensitive, .regularExpression]),
              !SocialCafeTag.rejectsVisit(String(text[..<cut.lowerBound])),
              !SocialCafeTag.rejectsVisit(String(words[..<match.lowerBound])),
              !String(text[cut.upperBound...]).recipeContains(#"[.!?]\s+\p{L}"#) else { return nil }
        let subject = String(words[match.upperBound...]).recipeTrim
        if subject.isEmpty { return "" }
        guard (3...64).contains(subject.count), subject.split(separator: " ").count <= 7,
              !SocialCafeTag.hasCoffeeContext(subject), !SocialCafeTag.rejectsVisit(subject),
              !subject.recipeContains(#"\b(?:a|an|it|this|that|one|some|these|those|all|them|here|there|our|their|next|last|first|other|place|spot|shop|location|store|branch|stop|bar|aka|also|as|called|named|but|and|or|at|in|to|for|visit|go|not|never|skip|skipped|order|now|i|we|you|was|were|she|he|they|is|are|because)\b"#),
              !subject.contains(where: \.isNumber) else { return nil }
        return subject
    }

    /// A partial name, compact spelling or transcription variant is
    /// enough to withhold the sign. No approximate match can add a row.
    static func distinct(_ name: String, from object: String) -> Bool {
        let kinds: Set<Substring> = ["the", "of", "cafe", "coffee", "shop", "roasters", "espresso", "bar"]
        let title = name.placeWords.split(separator: " ").filter { !kinds.contains($0) }.map(String.init)
        let subject = object.split(separator: " ").filter { !kinds.contains($0) }.map(String.init)
        guard !title.isEmpty, !subject.isEmpty else { return false }
        for a in title + [title.joined()] {
            for b in subject + [subject.joined()] {
                if a == b || (min(a.count, b.count) >= 3 && (a.contains(b) || b.contains(a))) { return false }
                if min(a.count, b.count) >= 5, abs(a.count - b.count) <= 1, distance(a, b, within: 1) { return false }
            }
        }
        return true
    }

    /// A creator's comment may share the same overlay as the complete
    /// cafe name. Require the literal display title on one clean line.
    private static func printedShop(_ item: Candidate, in frames: [SocialEvidence]) -> Bool {
        guard SocialCafeTag.isShopName(item.name), SocialCafeTag.displayName(item.name),
              SocialCafeTag.businessLabel(item.name) != nil else { return false }
        return frames.contains { frame in
            guard frame.position == item.second, frame.text.utf8.count <= 900,
                  publicAddressContext(frame.text), !promotional(frame.text), !merchandise(frame.text),
                  !SocialCafeTag.rejectsVisit(frame.text),
                  !frame.text.recipeContains(#"\b(?:not|never|avoid|commercial|advert|ad|staff|work|personal|private|friends?|family)\b"#)
            else { return false }
            return frame.text.asciiCafe.split(whereSeparator: \.isNewline).contains { raw in
                let line = String(raw).recipeTrim
                guard line.utf8.count <= 220, line == businessText(line),
                      (" " + line.placeWords + " ").contains(" " + item.name.placeWords + " "),
                      let span = line.range(of: item.name, options: [.caseInsensitive, .diacriticInsensitive]),
                      SocialCafeTag.displayName(String(line[span])) else { return false }
                return SocialCafeTag.describesVisit(line, name: item.name, span: span)
            }
        }
    }

    static func candidates(_ post: SocialPublicPost, _ evidence: SocialPostEvidence) -> [Candidate] {
        guard let proper, !SocialCafeTag.hasPrivateAddress(post.caption, evidence: evidence.blocks),
              !SocialReader.describesFiction(post.caption, evidence.blocks) else { return [] }
        let conflicts = disputedPlaces(in: [post.caption] + evidence.blocks.map(\.text))
        var passages = [Passage]()
        var names = [String: String]()
        var captionNames = Set<String>()
        let tour = isTour(post.caption, evidence)
        var titles = Set<String>()
        var counters = Set<String>()
        var keys = [String]()
        var coffee = false
        var blocked = Set<Int>(), uncertain = Set<Int>()
        var omissions = [Passage](), fragments = Set<Int>()
        func add(_ text: String, _ second: Int, _ channel: Channel) {
            guard !text.isEmpty, !Task.isCancelled else { return }
            if channel != .caption, promotional(text) || SocialCafeTag.rejectsVisit(text) {
                let scene = (second - 6)...(second + 6)
                if tour, post.album == nil, channel == .frame, unfinishedAction(text) {
                    fragments.insert(second)
                    // Veto the frame and immediate cuts. More distant
                    // signs need independent, exact directory evidence.
                    blocked.formUnion((second - 1)...(second + 1))
                    uncertain.formUnion(scene)
                } else if tour, post.album == nil, channel == .voice || channel == .track,
                          let object = omittedSubject(text) {
                    omissions.append(Passage(channel: channel, second: second, words: object))
                } else { blocked.formUnion(scene) }
                return
            }
            // A hashtag can establish the topic locally. Only ordinary
            // language outside the hashtag can supply a directory query.
            if !coffee && text.contains("#") {
                coffee = text.split(whereSeparator: \.isWhitespace).contains {
                    $0.hasPrefix("#") && SocialCafeTag.hasCoffeeContext(String($0))
                }
            }
            for raw in businessText(text).split(whereSeparator: \.isNewline).prefix(40) {
                let line = String(raw.prefix(900)).asciiCafe.recipeTrim
                guard !line.isEmpty, !line.recipeContains(#"(?:https?://|www\.|(?:sponsored|presented|brought to you) by\b|paid partnership|promo code)"#) else { continue }
                let words = " " + line.placeWords + " "
                guard words.count >= 5 else { continue }
                coffee = coffee || SocialCafeTag.hasCoffeeContext(line)
                passages.append(Passage(channel: channel, second: second, words: words))
                guard names.count < 256 else { continue }
                func remember(_ label: String, isolated: Bool = false) {
                    let trimmed = label.replacingOccurrences(
                        of: #"^(?:And|Then|At|Next|Try|Visit|For|From|To|In|Is|So|But|Finally|Or|Also|With) | (?:and|&|of|de|the)$"#,
                        with: "", options: .regularExpression)
                    let key = trimmed.placeWords
                    guard key.count >= 3, names[key] == nil, key != post.taggedCity?.placeWords,
                          !trimmed.recipeContains(#"^(?:the|and|it|i|of|for|from|with|so|to|one|two)$|^(?:it['’]s|i['’]m|one|a|an)\b"#),
                          !trimmed.recipeContains(#"\b(?:sponsored|chapter|part|this|that|there|they|our|their|me|my|your|we|just|like|here|pick|favorite|favourite|honestly|thanks?|yes|no|okay|what|where|who|how|why|when|really|please|have|going|the best|great|amazing|drink|food|vibes?)\b"#),
                          SocialCafeTag.isShopName(trimmed) || !trimmed.recipeContains(#"\b(?:city|downtown|neighbou?rhood|village|square|street|avenue|road|district)\b"#),
                          let name = isolated ? trimmed : SocialCafeTag.businessLabel(trimmed, corroborated: true) else { return }
                    names[key] = name
                    if channel == .caption { captionNames.insert(key) }
                    keys.append(key)
                }
                if tour, let counter = counterName(line) {
                    counters.insert(counter.placeWords)
                    remember(counter, isolated: true)
                }
                if channel == .frame, line.count <= 64 {
                    let title = line.trimmingCharacters(in: .punctuationCharacters)
                    if tour, let printed = tourLabel(title) ?? ordinalBrand(title) {
                        titles.insert(printed.placeWords)
                        remember(printed, isolated: true)
                    }
                    if SocialCafeTag.isShopName(title), title.first?.isNumber != true { remember(title) }
                }
                for span in proper.matches(in: line, range: NSRange(line.startIndex..., in: line)).prefix(20) {
                    if let range = Range(span.range, in: line) { remember(String(line[range])) }
                }
            }
        }
        add(post.caption, 0, .caption)
        for entry in evidence.frames { add(entry.text, entry.position, .frame) }
        for entry in evidence.audio { add(entry.text, entry.position, .voice) }
        for entry in evidence.subtitles { add(entry.text, entry.position, .track) }
        guard coffee else { return [] }
        var omitted = [Int: Set<String>]()
        for cue in omissions {
            let scene = (cue.second - 6)...(cue.second + 6)
            let group = omissions.count <= 24 ? omissions.filter { abs($0.second - cue.second) <= 4 } : []
            var targets = Set(group.map(\.words).filter { !$0.isEmpty })
            let paired = group.contains { $0.channel != cue.channel }
            let printed = cue.channel == .track && !group.isEmpty &&
                fragments.contains { abs($0 - cue.second) <= 4 }
            // A same-track continuation can supply or contradict the
            // spoken object. Never cross a sentence to complete it.
            if printed, cue.words.isEmpty,
               let i = evidence.subtitles.firstIndex(where: { $0.position == cue.second }),
               i + 1 < evidence.subtitles.count {
                let start = evidence.subtitles[i], next = evidence.subtitles[i + 1]
                let label = next.text.recipeTrim.trimmingCharacters(in: CharacterSet(charactersIn: ".,!…"))
                let area = label.replacingOccurrences(of: #"(?i)^the | (?:neighbou?rhood|district|area)$"#,
                                                      with: "", options: .regularExpression)
                if (1...4).contains(next.position - start.position), !start.text.recipeTrim.recipeContains(#"[.!?。！？]$"#),
                   SocialCafeTag.printedTown(area) != nil,
                   let object = omittedSubject(start.text + " " + area), !object.isEmpty {
                    targets.insert(object)
                }
            }
            guard paired || printed, targets.count == 1, let object = targets.first else {
                blocked.formUnion(scene)
                continue
            }
            blocked.formUnion((cue.second - 1)...(cue.second + 1))
            uncertain.formUnion(scene)
            for time in scene { omitted[time, default: []].insert(object) }
        }
        let typed = post.taggedCity ?? post.taggedCafe?.city ?? ""
        let context = typed.isEmpty ? Geography(caption: post.caption, evidence: [], namedStores: tour) : nil
        if typed.isEmpty, !tour, promotional(post.caption) || merchandise(post.caption) || SocialCafeTag.rejectsVisit(post.caption) {
            return []
        }
        let numberedHeading = tour && context?.single == nil && hasOrderedStops(post.caption, evidence)
        let headingTown = tour ? context?.tourTown(post.caption, ordered: numberedHeading) : context?.single
        let introduction = tour && context?.labels.isEmpty == true && headingTown == nil
            ? Geography.introduction(evidence) : nil
        let city = headingTown ?? introduction ?? typed
        // A town inferred from the caption may establish an exact shop
        // lookup. It cannot broaden the search to unrelated title words.
        let inferred = typed.isEmpty && !city.isEmpty
        let labels = city.isEmpty ? [:] : adjacentLabels(evidence.frames, blocked: blocked)
        let visual = passages.filter { $0.channel == .frame }
        let voice = passages.filter { ($0.channel == .voice || $0.channel == .track) && !blocked.contains($0.second) }
        let authored = passages.filter { $0.channel == .caption }
        var result = [Candidate]()
        if !tour, city.isEmpty, context?.labels.isEmpty == true, let visit = isolatedVisit(post, evidence) {
            result.append(visit)
        }
        if tour, !city.isEmpty, introduction != nil || SocialCafeTag.hasCoffeeContext(post.caption) {
            var seen = Set<String>()
            for frame in evidence.frames where !blocked.contains(frame.position) {
                guard result.count < 24, !Task.isCancelled else { break }
                if let stop = markedStop(frame.text, city: city, second: frame.position, localGuide: context?.guideTown == nil),
                   seen.insert(stop.name.placeWords + "|" + (stop.nearbyLabel?.townKey ?? "")).inserted {
                    result.append(stop)
                }
            }
        }
        let marked = Set(result.map { $0.name.placeWords })
        result += printedStops(post, evidence: evidence, city: city, tour: tour, blocked: blocked)
            .filter { !marked.contains($0.name.placeWords) || !$0.street.isEmpty }
        let numbered = Set(result.map { $0.name.placeWords })
        let inline = tour ? guideEntries(post, evidence, city: city, blocked: blocked) :
            introducedCards(post, evidence, city: typed.isEmpty ? nil : typed, blocked: blocked)
        result += inline.filter { !numbered.contains($0.name.placeWords) }
        // A regional guide can cross town lines. When multiple complete
        // cards independently print their towns, keep those locations
        // ahead of a broad title. A typed city stays authoritative.
        let regionalGuide = tour && !city.isEmpty && context?.guideTown != nil
        result += localizedStops(evidence, city: city, tour: tour, regionalGuide: regionalGuide, blocked: blocked)
            .filter { !numbered.contains($0.name.placeWords) }
        let localized = Set(result.map { $0.name.placeWords })
        let promoted = promotional(post.caption)
        let namedElsewhere = inferred && !tour && post.caption.range(
            of: #"\b(?i:at|named|called|visit(?:ed|ing)?|went to) \p{Lu}\p{L}"#, options: .regularExpression) != nil
        let describedCounter = describesCoffeeCounter(post.caption)
        for key in keys {
            guard !Task.isCancelled else { return [] }
            guard !localized.contains(key), let name = names[key] else { continue }
            let token = " " + key + " "
            let written = captionNames.contains(key) && !promoted
            let onScreen = visual.filter { !blocked.contains($0.second) && $0.words.contains(token) }
            let said = voice.filter { $0.words.contains(token) }
            let aligned = onScreen.contains { frame in
                said.contains { abs(frame.second - $0.second) <= 6 }
            }
            let shop = SocialCafeTag.isShopName(name)
            let standalone = onScreen.contains { $0.words == token }
            // A lowercase logo can sit under moving subtitles. Require
            // both a persistent isolated line and a separate proper name
            // in the same scene. Repetition alone is not corroboration.
            let persistentSign: Bool = {
                guard tour, !city.isEmpty, !promoted, !titles.contains(key), standalone,
                      !key.contains(" "), key.count >= 5, SocialCafeTag.displayName(name),
                      tourLabel(name) != nil, onScreen.count >= 3 else { return false }
                let seconds = Set(onScreen.lazy.filter { $0.words == token }.map(\.second))
                guard seconds.count >= 2 else { return false }
                return onScreen.contains { line in
                    line.words != token && seconds.filter { abs(line.second - $0) <= 6 }.count >= 2
                }
            }()
            let title = (titles.contains(key) || persistentSign) && !city.isEmpty && !onScreen.isEmpty
            // A creator's burned-in captions frequently repeat every word
            // of the narration. Agreement alone is not a reason to send
            // ordinary sentences, adjectives or headings to a place search.
            let standaloneTitle = title && name.first?.isUppercase == true && standalone &&
                (said.contains { $0.words == token } || onScreen.contains { frame in
                    frame.words == token && onScreen.contains {
                        $0.words != token && abs(frame.second - $0.second) <= 7
                    }
                })
            let joinedSpelling = title && !key.contains(" ") && key.count >= 6 &&
                onScreen.contains { frame in
                    guard frame.words.hasPrefix(token + "is ") else { return false }
                    return voice.contains { part in
                        guard abs(frame.second - part.second) <= 6 else { return false }
                        let start = part.words.split(separator: " ").prefix(2)
                        return start.joined() == key || start.first == Substring(key)
                    }
                }
            let counter = counters.contains(key) && !city.isEmpty && (aligned || said.count > 1 || tour) &&
                said.contains { $0.words.contains(token + "has a coffee ") || $0.words.contains(token + "serves coffee ") ||
                    $0.words.contains(token + "has a cafe ") }
            func identifies(_ part: Passage) -> Bool {
                guard let range = part.words.range(of: token) else { return false }
                let lead = String(part.words[..<range.lowerBound].suffix(34))
                let following = String(part.words[range.upperBound...].prefix(30))
                return lead.recipeContains(#"\b(?:at|called|named|visit(?:ed)?|go to|went to|stopped by|try|pick|favorite|favourite|going|is|stop)$"#) ||
                    following.recipeContains(#"^(?:serves|makes|opens|roasts)\b"#) ||
                    ((key.contains(" ") || shop) && following.recipeContains(#"^(?:is|has|was)\b"#))
            }
            let authoredIntro = written && authored.contains(where: identifies)
            let supportedByAuthor = (authoredIntro || (written && shop)) && (!onScreen.isEmpty || !said.isEmpty)
            let introduced = authoredIntro || (said + onScreen).contains(where: identifies)
            let compound = tour && title && aligned && standalone && !promoted &&
                compoundSign(name, screen: onScreen, speech: said)
            let supportedBySign = aligned && (shop || introduced || compound)
            let spokenTwice = said.contains { audio in
                audio.channel == .voice && said.contains { $0.channel == .track && abs(audio.second - $0.second) <= 6 }
            }
            let anchored = shop || introduced
            let lookupOnly = !city.isEmpty && anchored && (spokenTwice ||
                onScreen.contains(where: identifies) || (shop && standalone))
            let approximate = !aligned && !city.isEmpty && standalone && !promoted &&
                onScreen.contains { frame in
                    frame.words == token && spokenVariant(key, at: frame.second, voice: voice)
                }
            let repeatedTitle = title && aligned && standalone && SocialCafeTag.displayName(name) && key.contains(" ") &&
                said.contains { $0.words != token }
            let printed = title && (shop || standaloneTitle || joinedSpelling || repeatedTitle ||
                (aligned && (introduced || key.contains(" at ") ||
                    said.contains { $0.words.contains(" picked" + token) })))
            let narrated = tour && !city.isEmpty && SocialCafeTag.displayName(name) && said.contains { passage in
                guard let start = passage.words.range(of: token)?.lowerBound else { return false }
                let lead = String(passage.words[..<start].suffix(42))
                return lead.recipeContains(#"\b(?:(?:favou?rite|stop|pick|choice|recommendation) (?:is|was)|called|named|visited|went to)$"#) ||
                    (shop && lead.recipeContains(#"\b(?:at|first up|next up|number (?:one|two|three|four|five|[1-9]) (?:is|was)|headed (?:straight )?(?:for|to)|(?:went|walked|drove|headed) (?:\w+ ){0,3}to|stop (?:is|was) the \w+)$"#))
            }
            if namedElsewhere && !written && !supportedBySign { continue }
            if inferred && !shop && !compound && !repeatedTitle && !(introduced && (aligned || supportedByAuthor)) { continue }
            let restricted = persistentSign || approximate || SocialCafeTag.businessLabel(name) == nil || (repeatedTitle && !introduced && !shop) ||
                (narrated && !supportedBySign && !supportedByAuthor && !spokenTwice)
            if restricted && !approximate && !printed && !counter && !narrated && !(aligned && introduced && !city.isEmpty) { continue }
            guard supportedBySign || (supportedByAuthor && anchored) || lookupOnly || approximate || printed || counter || narrated,
                  !city.isEmpty || (shop && (supportedByAuthor || supportedBySign)) else { continue }
            // A short name that is only a word inside a longer candidate
            // is not independent corroboration of a second business.
            let earliest = onScreen.first?.second ?? said.map(\.second).min() ?? 0
            let mixed = counter || supportedByAuthor && authoredIntro && !said.isEmpty && describedCounter
            let town = mixed ? repeatedTown(post, evidence, near: earliest, excluding: city) : nil
            let words: [String] = tour && aligned && standalone ? said.lazy.filter { abs($0.second - earliest) <= 6 }.prefix(4).map {
                $0.words.replacingOccurrences(of: token, with: " • ")
            } : []
            result.append(.init(name: name, city: town ?? city, second: earliest, supportedByAuthor: supportedByAuthor,
                                supportedBySign: supportedBySign, introduced: introduced, exactListingOnly: restricted || inferred,
                                mixedUse: mixed, district: town == nil ? "" : city,
                                canSearchCategory: tour && !mixed && !shop && !restricted && !inferred && !city.isEmpty,
                                nearbyLabel: labels[key], reviewIfMissing: compound, spokenWords: words))
        }
        // Complete a short spoken or written list with explicit store
        // names missed by the cross-channel pass. Never let a broad guide
        // override an individual stop's own town or an existing candidate.
        if tour, !city.isEmpty, !promoted, post.taggedCafe == nil {
            var known = Set(result.map { $0.name.placeWords })
            func addStop(_ name: String, second: Int, written: Bool) {
                guard known.insert(name.placeWords).inserted, name.townKey != city.townKey, result.count < 24 else { return }
                result.append(.init(name: name, city: city, second: second, supportedByAuthor: written,
                                    supportedBySign: false, introduced: true, exactListingOnly: true))
            }
            for name in writtenStops(post.caption) { addStop(name, second: 0, written: true) }
            for part in evidence.blocks where part.kind == .speech && !blocked.contains(part.position) {
                guard !Task.isCancelled, result.count < 24 else { break }
                let row = businessText(part.text.asciiCafe)
                guard !row.recipeContains(#"\b(?:in|near|around)\s+"#) else { continue }
                for title in SocialCafeTag.storefronts(in: row, guide: true) where title.introduced {
                    addStop(title.name, second: part.position, written: false)
                }
            }
        }
        // Require a separately printed sign or corroborating tracks. A stray
        // spoken name, the omitted place itself or a mixed-use listing
        // cannot become a query on the strength of this exception.
        result.removeAll { item in
            guard let exclusions = omitted[item.second] else { return false }
            let label = " " + item.name.placeWords + " "
            guard !item.mixedUse, !item.city.isEmpty, !exclusions.contains(where: { !distinct(item.name, from: $0) })
            else { return true }
            let said = voice.filter { abs($0.second - item.second) <= 4 && $0.words.contains(label) }
            if item.introduced, said.contains(where: { $0.channel == .voice }), said.contains(where: { $0.channel == .track }) {
                return false
            }
            return !visual.contains { sign in
                guard sign.second == item.second, !blocked.contains(sign.second), sign.words.contains(label) else { return false }
                return sign.words == label || item.introduced || !said.isEmpty || printedShop(item, in: evidence.frames)
            }
        }
        let printed = !tour && post.album == nil && typed.isEmpty ? signTowns(evidence.frames) : [:]
        var relevant = result.filter { item in
            guard !conflicts.contains(item.name.placeWords) else { return false }
            if !item.city.isEmpty, !item.supportedByAuthor,
               printed[item.name.placeWords]?.contains(where: { $0 != item.city.townKey }) == true { return false }
            let name = " " + item.name.placeWords + " "
            return !result.contains { other in
                other.name.placeWords != item.name.placeWords && abs(other.second - item.second) <= 6 &&
                    (" " + other.name.placeWords + " ").contains(name)
            }
        }
        for index in relevant.indices where uncertain.contains(relevant[index].second) {
            relevant[index].exactListingOnly = true
            relevant[index].canSearchCategory = false
            relevant[index].reviewIfMissing = false
        }
        // The spoken evidence above removes this sign's own title. If a
        // second storefront remains in that utterance, its neighborhood
        // cannot safely qualify either one. Keep separate cues intact.
        if tour, relevant.count > 1, relevant.contains(where: { !$0.spokenWords.isEmpty }) {
            let stops = relevant.count <= 24 ? relevant.map { " " + $0.name.placeWords + " " } : []
            for index in relevant.indices {
                relevant[index].spokenWords.removeAll { words in
                    stops.isEmpty || stops.contains(where: { words.contains($0) })
                }
            }
        }
        // An authored and independently named business is the best clue in
        // a single-venue review. Suppress incidental menu and street signs.
        let written = relevant.filter { $0.supportedByAuthor && $0.introduced }
        if written.count == 1, !tour {
            return written
        }
        return relevant.sorted { $0.second < $1.second }
    }

    static func mentionsTour(_ caption: String) -> Bool {
        caption.asciiCafe.recipeContains(#"\b(?:cafes|coffee shops|coffee spots|(?:coffee|cafe) (?:crawl|tour|walk|list|guide|hopping)|roundup|stops|our picks|each neighbou?rhood)\b"#)
    }

    static func isTour(_ caption: String, _ evidence: SocialPostEvidence) -> Bool {
        if mentionsTour(caption) { return true }
        if hasOrderedStops(caption, evidence) || !writtenStops(caption).isEmpty { return true }
        // Some guides describe visits one at a time. Require more than
        // one named store before broadening a single-stop reading.
        let plural = caption.recipeContains(#"\b(?:(?:two|three|four|five|[2-9])(?: of)? (?:\w+ ){0,3}(?:places|picks|favou?rites?|spots|stops|shops|finds|visits|treats)|by (?:neighbou?rhood|district|area))\b"#)
        var multiple = plural
        var titled = Set<String>()
        // Blocks are already bounded by the post's text and count limits.
        // Frames precede subtitles and speech, so a prefix can silence
        // both of those channels. Skip ineligible rows before parsing.
        for entry in evidence.blocks where entry.text.utf8.count <= 520 {
            guard !Task.isCancelled else { return false }
            guard multiple || entry.kind == .speech else { continue }
            let line = entry.text.asciiCafe
            guard !promotional(line) else { continue }
            if !multiple && entry.kind == .speech {
                multiple = line.recipeContains(#"\b(?:second|third|fourth|next|another|following) (?:coffee )?stop\b"#)
            }
            if SocialCafeTag.hasCoffeeContext(line) {
                if entry.kind == .speech && !line.recipeContains(#"\b(?:at|to|stop|visited|next|first)\b"#) { continue }
                for cell in line.components(separatedBy: CharacterSet(charactersIn: "\n·•|–—")) {
                    let candidate = cell.recipeTrim
                    if SocialCafeTag.displayName(candidate) && SocialCafeTag.isShopName(candidate) {
                        titled.insert(candidate.placeWords)
                    } else if entry.kind == .speech, let proper {
                        for match in proper.matches(in: candidate, range: NSRange(candidate.startIndex..., in: candidate)).prefix(12) {
                            guard let range = Range(match.range, in: candidate) else { continue }
                            let label = String(candidate[range])
                            if SocialCafeTag.isShopName(label) { titled.insert(label.placeWords) }
                        }
                    }
                    if multiple && titled.count > 1 { return true }
                }
            }
        }
        let intro = (evidence.frames + evidence.subtitles + evidence.audio).filter { $0.position <= 12 }
        if intro.contains(where: {
            $0.text.asciiCafe.recipeContains(#"\b(?:(?:[2-9]|[1-2][0-9]|two|three|four|five|top|favorite|favourite|best) (?:coffee shops|cafes|spots|stops)|coffee (?:crawl|tour|walk|shops|spots|stops)|roundup|each neighbou?rhood)\b"#)
        }) { return true }

        // A journey can name two stops without calling itself a tour.
        // Require two distinct, locally introduced businesses rather than
        // merely counting how many frames or transcripts repeat a word.
        var names = Set<String>()
        var remaining = 12
        for part in evidence.blocks {
            guard remaining > 0, !Task.isCancelled else { break }
            let text = part.text.asciiCafe
            guard text.recipeContains(#"\b(?:cafe|coffee|espresso|roasters)\b"#), !promotional(text) else { continue }
            let stop: SocialCafe?
            if part.kind == .speech {
                guard text.recipeContains(#"\b(?:at|stop|visited|went to|stopped by|next|then|finally)\b"#),
                      text.recipeContains(#"\b(?:in|got to|reached)\s+"#) else { continue }
                remaining -= 1
                let script = businessText(text)
                let stores = spokenStops(script, city: "", second: part.position)
                names.formUnion(stores.map { $0.name.placeWords })
                if names.count > 1 { return true }
                if !stores.isEmpty { continue }
                stop = SocialCafeTag.locationClue(nil, caption: script, evidence: [], introductionOnly: true)
            } else {
                guard text.contains("\n") else { continue }
                remaining -= 1
                let lines = text.split(whereSeparator: \.isNewline).prefix(4).map { String($0).recipeTrim }
                stop = SocialCafeTag.addressCard(lines, city: nil, coffeeContext: false)
            }
            guard let shop = stop, SocialCafeTag.displayName(shop.name), SocialCafeTag.isShopName(shop.name) else { continue }
            names.insert(shop.name.placeWords)
            if names.count >= 2 { return true }
        }
        return false
    }
}

extension SocialVenueTimeline {
    private enum TownPhrase {
        // Keep the exact occurrence, even when a name appeared twice or
        // normalization changes the string's graphemes or UTF-16 offsets.
        static let stop = "\u{E000}"
        static let town = "(" + Geography.proper + ")"
        static let start = #"(?m)(?:^|[.!?;]\h+|[|•·→]\h*)[📌📍☕\uFE0F\h]*"#
        static let end = #"(?=\h*(?:$|[.!?;:|–—·•→)＠@#＃\p{So}]|,\h*(?:[A-Z]{2}\b|(?!(?i:or|and|in|not|but)\b)\p{Ll}|$)|"# +
            #"(?i:for|where|when|then|today|yesterday|this (?:morning|weekend)|which|and (?:we|i|ordered|tried|had|got|it)|to (?:try|visit|check))\b))"#
        // Keep the town boundary. A complete adjacent code can also
        // precede a comma and country, but never take a later field.
        static let regionField = try? NSRegularExpression(pattern: #",\h*[A-Z]{2}\b"#)
        static let townAndRegion = try? NSRegularExpression(
            pattern: #"^(?:,\h*| (?i:in) )"# + town + end + #"(?:\h*,\h*([A-Z]{2})(?=\h*,|"# + end + "))?")
        static let inTown = #"(?i:in|en|em|dans|à|im|nel) (?:(?i:the (?:city|town|heart|(?:historic )?cent(?:er|re)) of|downtown) )?"#
        static let field = #"(?i:city|town|ciudad|cidade|ville)\h*[:–—-]\h*"#
        static let label = try? NSRegularExpression(pattern: start + field + "(" + Geography.proper +
            #"|\p{Ll}{2,25}(?: \p{Ll}{2,25}){0,2})"# + end)
        static let competing = try? NSRegularExpression(pattern: #"\b(?:"# + field + "|" + inTown + ")" + Geography.proper +
            #"(?:\h*[/&]\h*|,? (?i:and|or|to) (?i:in )?)"# + Geography.proper)
        static let heading: [NSRegularExpression?] = {
            let guide = #"(?i:(?:cafe|coffee|espresso) (?:tour|crawl|guide|walk|hopping|stops?|shops|spots|picks|list|run|diary)|guide to (?:cafes|coffee))"#
            let role = "(?:" + guide + #"|(?i:cafes|coffeehouses|cafeterías|(?:spots|places|stops) for coffee))"#
            let rank = #"(?:(?i:our|my|the|your|top|favorite|favourite|best|local|must-visit|two|three|four|five|\d{1,2}) ){0,4}"#
            let visit = #"(?i:we(?:['’]re| are| were)|i(?:['’]m| am| was)|today we(?:['’]re| are)) "#
            let travel = #"(?i:(?:(?:our|my|a|one|last|this) )?(?:weekend(?: trip)?|day(?: of coffee)?|morning|trip) (?:in|visiting|exploring|around|to)) "#
            let divide = #"\h*(?:[:–—-]|\R)\h*"#
            return [
                label,
                try? NSRegularExpression(pattern: start + "(?!" + rank + role + end + ")" + rank + town +
                    #"(?:['’]s (?i:best|top|favorite) | |"# + divide + ")" + role + end),
                try? NSRegularExpression(pattern: start + rank + role +
                    #"(?:(?: (?i:to (?:visit|try)|worth visiting))? "# + inTown + "| (?i:to) |" + divide + ")" + town + end),
                try? NSRegularExpression(pattern: start + "(?:" + visit + inTown + "|" + travel + ")" + town + end),
                try? NSRegularExpression(pattern: #"^\h*(?:[📍📌]\h*)?"# + town + #",\h*[A-Z]{2}\h*$"#)
            ]
        }()

        static let attached: [NSRegularExpression?] = {
            let street = #" (?i:on|at) (?:\d{1,5} )?(?:\p{L}{2,28} ){1,4}(?i:street|st|avenue|ave|road|rd|lane|ln|boulevard|blvd)\.?"#
            let landmark = #" (?i:(?:just )?(?:near|outside|next to|opposite)) (?:the \p{Ll}{3,20}|"# + Geography.proper + ")"
            let after = #"(?i:\h*[:–—|]\h*(?:coffee|cafe) |,? (?:(?:which |that )?(?:is |was ))?(?:(?:located|situated|right(?: here)?|here|over|out|while) )?|"# +
                #"[.!?] (?:it['’]s|it is|the (?:cafe|shop) is|you can find it) (?:located )?)"#
            let district = #"(?i:(?:the )?(?:\p{L}{2,25} ){1,4}(?:district|neighbou?rhood|borough|quarter)(?: (?:of|in) |, ))"#
            let side = #" (?i:on the (?:north|south|east|west)(?:ern)? side of) "#
            let connection = "(?:" + after + inTown + "(?:" + district + ")?|" + side + ")"
            let before = #"(?i:[:,–—-]?\h+(?:(?:we|i) (?:found|visited|stopped (?:at|by)|went to|tried) |(?:our|my) (?:first|next|last) stop (?:is|was) )?)"#
            // A bare name after a comma might be a credit. Require a
            // numbered list, a typed shop heading, a pin or a region code.
            let listing = #"(?:[📌📍]\h*(?:\d{1,2}[.)]\h*)?|[#＃]?\d{1,2}[.)]\h*(?:[📍📌]\h*)?|(?i:cafe|coffee shop)\h*:\h*)"#
            let cut = #"\h*(?:[,|—–·(]|\R| - )\h*"#
            // A conditional recommendation pairs a destination with a
            // separate venue only when a coffee visit follows directly.
            let trip = #"(?i:if|when|whenever|next time) (?i:you(?:['’]re| are)? (?:visit(?:ing)?|in|travel(?:ling|ing)? to|go to|come to)) "#
            let invite = #"(?i:(?:,|:|–|—)\h*(?:(?:go|make sure to) )?(?:grab|get|try|order|have) (?:(?:the|a|an|their) )?(?:(?:iced|hot|cold) )?(?:brew|coffee|espresso|cappuccino|latte|cortado|matcha) (?:from|at) )"#
            let destination = #"(?i:(?:our|my) (?:next|last|first) stop (?:is|was) in) "#
            let move = #"(?i:(?:i|we) (?:drove|trave(?:l|ll)ed|flew|took the train) to|(?:we|i) arrived in) "#
            let visit = #"(?i:(?:we|i) (?:then )?(?:visited|stopped (?:at|by)|tried|went to|had coffee at)) "#
            let pause = #"\h*(?:[.!:–—]\s+|\R\h*)[📌📍☕\uFE0F\h]*"#
            return [
                try? NSRegularExpression(pattern: start + destination + town + pause + "(?:" + visit + ")?" + stop),
                try? NSRegularExpression(pattern: start + move + town + pause + visit + stop),
                try? NSRegularExpression(pattern: start + trip + town + invite + stop),
                try? NSRegularExpression(pattern: "(?m)" + stop + "(?:" + street + "|" + landmark + ")?" +
                    connection + town + "(?:" + street + ")?" + end),
                try? NSRegularExpression(pattern: start + inTown + town + before + stop),
                try? NSRegularExpression(pattern: start + listing + stop + cut + town + end),
                try? NSRegularExpression(pattern: start + stop + cut + town + #",\h*[A-Z]{2}\b"#),
                try? NSRegularExpression(pattern: "(?m)" + stop + #"\h*\R?\h*[📍📌]\h*"# + town + end)
            ]
        }()

        /// Keep the street only long enough to establish the role of the next field.
        static func addressTown(after source: Substring) -> String? {
            let line = String(source.prefix(320)).replacingOccurrences(
                of: #"(?i)^\h*(?:[,|—–:·]|\R)?\h*(?:address\h*:\h*|at )?"#, with: "", options: .regularExpression)
            var fields = line.components(separatedBy: columns.union(.newlines)).prefix(4).map(\.recipeTrim)
            guard fields.count >= 2, SocialCafeTag.takeStreet(from: &fields, explicit: true) != nil else { return nil }
            if fields.first?.recipeContains(#"\b(?:district|neighbou?rhood|borough|quarter)$"#) == true { fields.removeFirst() }
            guard let first = fields.first?.trimmingCharacters(in: CharacterSet(charactersIn: ".")),
                  first.range(of: "^" + Geography.proper + "$", options: .regularExpression) != nil
            else { return nil }
            return first
        }

        static let months: Set<String> = {
            var calendar = Calendar(identifier: .gregorian)
            calendar.locale = Locale(identifier: "en_US_POSIX")
            return Set((calendar.monthSymbols + calendar.shortMonthSymbols).map { $0.lowercased() })
        }()
    }

    /// Narrow an already identified visit, never infer a new shop. Read
    /// the code only from the town attached to this one storefront.
    static func regionalVisit(_ caption: String, name: String, town: String) -> SocialCafe? {
        guard town.count > 2, caption.utf8.count <= 900, caption.contains(","),
              let pair = TownPhrase.townAndRegion, let field = TownPhrase.regionField,
              field.numberOfMatches(in: caption, range: NSRange(caption.startIndex..., in: caption)) == 1 else { return nil }
        let text = caption.asciiCafe
        guard let title = text.range(of: name), !SocialCafeTag.movesToAnotherTown(text) else { return nil }
        let before = text[..<title.lowerBound].split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last
        let tail = String(text[title.upperBound...].prefix { !$0.isNewline })
        guard let match = pair.firstMatch(in: tail, range: NSRange(tail.startIndex..., in: tail)),
              let city = Range(match.range(at: 1), in: tail), let code = Range(match.range(at: 2), in: tail),
              before?.contains(where: { "@#＠＃".contains($0) }) != true,
              !String(tail[code.upperBound...]).recipeContains(#"^(?:[@＠]|\.[\p{L}\d]|\h*,)"#),
              SocialCafeTag.storefronts(in: text).map(\.name) == [name]
        else { return nil }
        let location = String(tail[city.lowerBound..<code.upperBound])
        return SocialCafeTag.addressCard([name, location], city: town, coffeeContext: false)
    }

    /// A pin or a caption can disagree with a later storefront card
    /// even in the same town. Use only complete, independently named
    /// cards. Never infer a second address from a directory response.
    static func disputedBranch(_ post: SocialPublicPost, observations: SocialPostEvidence,
                                found: SocialFindings, supporting: [SocialEvidence]) -> SocialCafe? {
        guard found.cafes.count == 1, let shop = found.cafes.first, !shop.confirmedManually,
              !shop.city.isEmpty, !Task.isCancelled else { return nil }
        let name = shop.name.placeWords
        let sources = [post.caption] + (observations.blocks + supporting.prefix(SocialEvidence.blockLimit)).map(\.text)
        guard sources.contains(where: { $0.contains(where: \.isNumber) }),
              !isTour(post.caption, observations) else { return nil }
        func address(_ item: SocialCafe?) -> (house: Int, road: Set<Substring>)? {
            guard let item, item.name.placeWords == name, !item.city.isEmpty,
                  let street = item.tag?.street, !street.isEmpty else { return nil }
            var fields = [street]
            guard let road = SocialCafeTag.takeStreet(from: &fields, explicit: true) else { return nil }
            let words = SocialCafeTag.streetKey(road).split(separator: " ")
            guard let first = words.first, let house = Int(first.prefix(while: \.isNumber)) else { return nil }
            return (house, Set(words.dropFirst().dropLast().filter { $0.count > 2 }))
        }
        var earlier = address(post.taggedCafe) ?? address(shop)
        var conflict = false
        for raw in sources {
            // A list, an unrelated photo credit or a historical card
            // cannot establish which branch the post is about.
            guard !Task.isCancelled, raw.utf8.count <= 900, !mentionsTour(raw), publicAddressContext(raw),
                  !raw.recipeContains(#"\b(?:branches|locations|(?:first|next|second|third|another|other) (?:stop|branch|location)|(?:old|former|previous) address)\b"#)
            else { return nil }
            guard raw.contains(where: \.isNumber), let first = raw.split(whereSeparator: \.isNewline).first,
                  String(first).placeWords.contains(name),
                  let cards = addressRows(raw, tagged: nil, city: nil, written: true), cards.count == 1,
                  let next = address(cards.first) else { continue }
            if let prior = earlier {
                if prior.house != next.house || (!prior.road.isEmpty && !next.road.isEmpty &&
                    prior.road.isDisjoint(with: next.road)) { conflict = true }
            } else { earlier = next }
        }
        return conflict ? shop : nil
    }

    /// Two incompatible region fields for the same visit withdraw the
    /// directory suggestion, including one shown in a fast preview. A
    /// bare code, a different business or a longer town is not a correction.
    static func disputedRegion(_ post: SocialPublicPost, observations: SocialPostEvidence,
                               found: SocialFindings, supporting: [SocialEvidence]) -> SocialCafe? {
        guard found.cafes.count == 1, let shop = found.cafes.first, !shop.confirmedManually,
              !shop.name.isEmpty, shop.city.count > 2, let field = TownPhrase.regionField,
              !Task.isCancelled else { return nil }
        let sources = [post.caption] + (observations.blocks + supporting.prefix(SocialEvidence.blockLimit)).map(\.text)
        let lines = sources.filter { $0.utf8.count <= 900 && $0.contains(",") }
        guard lines.reduce(0, { $0 + field.numberOfMatches(in: $1, range: NSRange($1.startIndex..., in: $1)) }) > 1,
              !isTour(post.caption, observations) else { return nil }
        let name = NSRegularExpression.escapedPattern(for: shop.name.asciiCafe)
        let town = NSRegularExpression.escapedPattern(for: shop.city)
        let store = #"(?<![\p{L}\p{N}@＠#＃])"# + name + #"(?:\h+in\h+|\h*,\h*|\h*\R\h*)"#
        let correction = #"(?:^|[.!?;]\h+)(?:correction\h*:\h*(?:(?:i|we) meant )?|(?:i|we) meant )"#
        let pattern = "(?m)(?i:(?:" + store + "|" + correction + ")" + town +
            #")\h*,\h*([A-Z]{2})(?![@＠]|\.[\p{L}\d])"# + TownPhrase.end
        guard let pair = try? NSRegularExpression(pattern: pattern) else { return nil }
        var codes = Set<String>()
        for line in lines {
            guard !Task.isCancelled else { return nil }
            let text = line.asciiCafe
            let stores = SocialCafeTag.explicitStores(in: text)
            for match in pair.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let whole = Range(match.range, in: text),
                      !stores.contains(where: { $0.span.lowerBound < whole.lowerBound && $0.span.contains(whole.lowerBound) }),
                      let span = Range(match.range(at: 1), in: text) else { continue }
                codes.insert(String(text[span]))
                if codes.count > 1 { return shop }
            }
        }
        return nil
    }

    enum TownContext: Equatable {
        case missing, blocked, named(String)

        var name: String? {
            if case let .named(value) = self { return value }
            return nil
        }
    }

    static func statedTown(in text: String, store: Range<String.Index>? = nil) -> String? {
        townContext(in: text, store: store).name
    }

    /// Missing information can be supplied by an independent guide.
    /// Conflicting, private and ambiguous information cannot.
    static func townContext(in text: String, store: Range<String.Index>? = nil) -> TownContext {
        guard !Task.isCancelled, publicAddressContext(text), !SocialCafeTag.hasPrivateAddress(text, evidence: []),
              !text.contains(TownPhrase.stop),
              !promotional(text), !merchandise(text), !SocialCafeTag.rejectsVisit(text),
              !text.recipeContains(#"\b(?:actually in|in person|for work|city (?:private|withheld|unavailable))\b"#) else { return .blocked }
        var source = text
        var rules = TownPhrase.heading
        if let store {
            guard !store.isEmpty, store.lowerBound >= text.startIndex, store.upperBound <= text.endIndex,
                  store.lowerBound.samePosition(in: text) != nil, store.upperBound.samePosition(in: text) != nil,
                  text[store].utf8.count <= 160, !text[store].contains(where: { "@＠#＃_".contains($0) }),
                  !text[..<store.lowerBound].suffix(1).contains(where: { "@＠#＃_".contains($0) }) else { return .blocked }
            source.replaceSubrange(store, with: TownPhrase.stop)
            rules += TownPhrase.attached
        }
        source = source.asciiCafe.replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
        let all = NSRange(source.startIndex..., in: source)
        // Removing a domain from a compound name can turn the remainder
        // into a plausible but unrelated town. Reject the overlap instead.
        guard let references, let competing = TownPhrase.competing,
              competing.firstMatch(in: source, range: all) == nil else { return .blocked }
        let blocked = references.matches(in: source, range: all)
        let stop = source.range(of: TownPhrase.stop)
        if let stop, blocked.contains(where: { NSIntersectionRange(NSRange(stop, in: source), $0.range).length != 0 }) { return .blocked }
        var candidates = [String]()
        for rule in rules {
            guard let rule, !Task.isCancelled else { return .blocked }
            for match in rule.matches(in: source, range: all) {
                if blocked.contains(where: { NSIntersectionRange(match.range, $0.range).length != 0 }) { continue }
                guard candidates.count < 20, let span = Range(match.range(at: 1), in: source) else { return .blocked }
                if rule === TownPhrase.label, let full = Range(match.range, in: source),
                   let row = source[..<full.lowerBound].split(whereSeparator: { $0.isNewline || "•·|".contains($0) }).last,
                   !row.contains(TownPhrase.stop), SocialCafeTag.hasCoffeeContext(String(row)),
                   !SocialCafeTag.explicitStores(in: String(row)).isEmpty { return .blocked }
                let name = String(source[span])
                candidates.append(name.first?.isLowercase == true ? name.capitalized : name)
            }
        }
        if let stop, source[stop.upperBound...].prefix(90).contains(where: \.isNumber),
           let town = TownPhrase.addressTown(after: source[stop.upperBound...]) { candidates.append(town) }
        var unique: String?
        for raw in candidates {
            guard let town = SocialCafeTag.printedTown(raw), !TownPhrase.months.contains(town.lowercased()),
                  !town.recipeContains(#"\b(?:district|neighbou?rhood|borough|ward|quarter|county|province|region|area|downtown|suburb|location|withheld|city cent(?:er|re))\b|['’]s "#),
                  !town.recipeContains(#"^(?:(?:early|late) )?(?:spring|summer|fall|autumn|winter)$|^(?:no|not|full|total|great|best|every|one|secret|local|newest|other|hidden)\b"#),
                  unique == nil || town.townKey == unique?.townKey else { return .blocked }
            unique = unique ?? town
        }
        if let unique { return .named(unique) }
        if source.recipeContains(TownPhrase.start + TownPhrase.field) { return .blocked }
        if let stop, String(source[stop.upperBound...].prefix(80)).recipeContains(
            #"^\h*(?:[,–—-]\h*)?(?:in|near|located in|en|em|dans|à|im|nel|at|(?:not )?actually in)\h+\S"#) {
            return .blocked
        }
        return .missing
    }

    /// A destination can head several rows. Keep two explicitly labeled
    /// sections separate and split an "and" only between two independently
    /// named stores with their own towns, never inside a business name.
    private static func visitSections(_ text: String) -> [String] {
        let label = #"(?im)^\h*(?:city|town|ciudad|cidade|ville)\h*[:–—-]"#
        if let field = try? NSRegularExpression(pattern: label), text.recipeContains(label) {
            let markers = field.matches(in: text, range: NSRange(text.startIndex..., in: text))
            if (2...24).contains(markers.count), markers.first?.range.location == 0 {
                let starts = markers.compactMap { Range($0.range, in: text)?.lowerBound } + [text.endIndex]
                let pages = zip(starts, starts.dropFirst()).map { String(text[$0..<$1]).recipeTrim }
                if pages.allSatisfy({ !SocialCafeTag.explicitStores(in: $0).isEmpty }) { return pages }
            }
        }
        if text.utf8.count < 700, text.recipeContains(#"\bin\h+.+\h+and\h+.+\h+in\h+"#) {
            let sides = text.components(separatedBy: " and ")
            if sides.count == 2, sides.allSatisfy({ part in
                let names = SocialCafeTag.explicitStores(in: part)
                guard names.count == 1, let store = names.first else { return false }
                return statedTown(in: part, store: store.span) != nil
            }) { return sides }
        }
        return [text]
    }

    /// An undecidable location attached to a named shop must also veto
    /// inheriting the guide's city through a separate copy of its sign.
    /// Keep unrelated places on the same list eligible for review.
    private static func disputedPlaces(in blocks: [String]) -> Set<String> {
        var result = Set<String>()
        for text in blocks where !Task.isCancelled && text.utf8.count <= 8192 {
            guard text.recipeContains(#"\b(?:in|en|em|dans|im|nel)\h+.+\b(?:or|and|to)\b|[/&@#＠＃]"#),
                  SocialCafeTag.hasCoffeeContext(text) else { continue }
            for section in visitSections(text) {
                for (name, span) in SocialCafeTag.explicitStores(in: section) {
                    let after = String(section[span.upperBound...].prefix(140))
                    if after.recipeContains(#"^\h*(?:,?\h*(?:located|here|right here|situated)\h+)?(?:in|en|em|dans|im|nel)\h+[@#＠＃]"#) {
                        result.insert(name.placeWords)
                    } else if let rule = TownPhrase.competing, let match = rule.firstMatch(in: after, range: NSRange(after.startIndex..., in: after)),
                              let range = Range(match.range, in: after),
                              String(after[..<range.lowerBound]).recipeContains(#"^\h*,?\h*(?:(?:located|here|right here|situated)\h+)?$"#) {
                        result.insert(name.placeWords)
                    }
                }
            }
        }
        return result
    }

    /// A correction in speech can disqualify a perfectly legible sign.
    /// Use the original sentence for exclusion only. The neighboring
    /// replacement may still be a legitimate stop.
    private static func deniedNames(in text: String) -> [String] {
        let credit = #"(?:music|(?:video|film|photo(?:graph)?|art|character)s?|images?|written|offered|edited|produced|filmed|paid|employed|gifted(?: \p{L}+)?)(?: is| was)? (?:by|from)"#
        let terms = #"\b(?:not|never|avoid|skip(?:ped)?|isn['’]t|wasn['’]t|aren['’]t|weren['’]t|instead of|work(?:s|ed|ing)? for|formerly|"# + credit + #")\h+"#
        guard text.recipeContains(terms) else { return [] }
        return text.split { $0.isNewline || ".?!;".contains($0) }.compactMap { clause -> String? in
            guard let start = clause.range(of: terms, options: [.caseInsensitive, .regularExpression]) else { return nil }
            let remainder = String(clause[start.upperBound...].prefix(120))
            let object = remainder.components(separatedBy: ",").first ?? remainder
            let first = object.components(separatedBy: " but ").first ?? object
            return first.placeWords.isEmpty ? nil : first.placeWords
        }
    }

    /// Recognize the list marker separately from the name. Its number is
    /// meaningful only in an unbroken sequence starting with one.
    private static func guideEntry(_ line: String) -> (Int, String)? {
        guard line.utf8.count <= 192 else { return nil }
        let entry = line.recipeGroups(#"^(?:\((\d{1,2})\)|#(\d{1,2})|(\d{1,2})(?:[.)]|:(?=\h)|\h+[·:—–-])|([①-⑫])|(?:stop|cafe|coffee shop|number)\h+#?(\d{1,2}|\p{L}{3,6})\h*[.:·—–-]|(\p{L}{3,7})\h*:)\h*(\p{L}.+)$"#)
        guard entry.count == 7, let marker = entry.prefix(6).first(where: { !$0.isEmpty }) else { return nil }
        let n: Int?
        if let value = Int(marker) { n = value }
        else if marker.count == 1 { n = marker.first?.wholeNumberValue }
        else {
            let numbers = entry[4].isEmpty
                ? ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]
                : ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
            n = numbers.firstIndex(of: marker.lowercased()).map { $0 + 1 }
        }
        guard let n, (1...12).contains(n) else { return nil }
        return (n, entry[6])
    }

    /// Captions and subtitle files sometimes turn newlines into spaces.
    /// Only restore a break when a whole numbered list can be recovered.
    /// A city, serving, time or street number is not a stop number.
    private static let compressedList = try? NSRegularExpression(
        pattern: #"(?<!\S)(?:\(?[0-9]{1,2}[.):]|#[0-9]{1,2}|[①-⑫])\h+(?=\p{Lu})"#)

    private static func guideRows(_ text: String, heading: (String) -> String?) -> [String] {
        let raw = text.asciiCafe.recipeTrim
        guard raw.utf8.count <= 1024, raw.contains(where: \.isNumber), let compressedList else { return [raw] }
        let hits = compressedList.matches(in: raw, range: NSRange(raw.startIndex..., in: raw))
        guard (2...12).contains(hits.count) else { return [raw] }
        let marks = hits.compactMap { Range($0.range, in: raw)?.lowerBound } + [raw.endIndex]
        guard marks.count == hits.count + 1 else { return [raw] }
        let start = String(raw[..<marks[0]]).recipeTrim
        guard start.isEmpty || start.hasSuffix(":") || heading(start) != nil else { return [raw] }
        var result = start.isEmpty ? [] : [start]
        for (i, pair) in zip(marks, marks.dropFirst()).enumerated() {
            let label = String(raw[pair.0..<pair.1]).recipeTrim
            guard guideEntry(label)?.0 == i + 1 else { return [raw] }
            result.append(label)
        }
        return result
    }

    /// A guide can label the whole list once. Keep each set of stops
    /// on its original track. A list in one form of the post cannot be
    /// continued with unnumbered words from a different form.
    private static func groupedStops(_ passages: [SocialEvidence], city: String?, locations: Set<String>,
                                     conflicts: Set<String>, post: SocialPublicPost) -> [(String, String, Int)] {
        guard post.venueToCheck == nil, post.nonCafeTag == nil, locations.count <= 1,
              passages.count <= 96, passages.allSatisfy({ $0.text.utf8.count <= 2048 }) else { return [] }
        let joined = passages.map(\.text).joined(separator: "\n")
        guard joined.utf8.count <= 8192, !joined.recipeContains(#"[@＠_]|://"#) else { return [] }
        // A missing space between an ordinal and a full, title-cased
        // label is common on cards. Keep the check for domains and
        // contacts everywhere else, including within the name itself.
        let checked = joined.replacingOccurrences(
            of: #"(?m)^([0-9]{1,2})\.(?=\p{Lu}[\p{L}’'-]{1,32}\h+(?:(?:and|&|of|de|the)\h+)?\p{Lu})"#,
            with: "$1. ", options: .regularExpression)
        guard publicAddressContext(checked) else { return [] }

        let subject = #"(?:cafes|coffee (?:shops|houses)|(?:cafe|coffee) (?:stops|spots|walk|guide|crawl|tour))"#
        let prefix = #"^(?:(?:my|our) )?(?:(?:favou?rite|best|top) )?"#
        let intro = prefix + #"(?:[0-9]{1,2} )?"#
        let introCount = prefix + #"([0-9]{1,2}) "#
        func destination(_ label: String) -> String? {
            guard let town = SocialCafeTag.printedTown(label),
                  !town.recipeContains(#"\b(?:and|or|plus|not|vs|also|our|their|that|list|is|was|called|by|with|at)\b"#) else { return nil }
            return town
        }
        func heading(_ line: String) -> String? {
            if line.recipeContains(intro + subject + "$") { return city }
            let value = line.recipeGroups(intro + subject + #"(?: to (?:try|visit))? (?:in|to) (.{2,60})$"#).first ??
                line.recipeGroups(#"^(.{2,60}) "# + subject + "$").first
            return value.flatMap(destination)
        }
        func brand(_ raw: String) -> String? {
            let title = raw.recipeTrim
            guard title.count >= 3, title.utf8.count <= 64,
                  SocialCafeTag.isShopName(title) || !title.recipeContains(#"\b(?:store|shop|boutique|outlet|market|salon|studio|cinema|gallery|museum|office|workplace|residence|credits?)\z"#),
                  title.allSatisfy({ $0.isLetter || " &'’.-".contains($0) }),
                  !title.recipeContains(#"\b(?:hours|est|road|lane|street|district|avenue|address|corner of|neighborhood|university|college|school|employees?|roast|beans?|grounds|blends?|gift|giftcard|order|first|next|last|day|stop|paid|cardholder|home|staff|customer|author|host|guest|photography|courtesy|sponsored|presented|by|with|without|we|you|he|she|they|us|my|our|his|her|your|me|them|user|subscriber|receipt)\b"#),
                  SocialCafeTag.displayName(title), !SocialCafeTag.guideProduct(title),
                  SocialCafeTag.safeDirectoryText(title), !SocialCafeTag.containsStreet(title),
                  let name = SocialCafeTag.businessLabel(title, corroborated: true),
                  !conflicts.contains(name.placeWords), post.permitsCafe(name) else { return nil }
            return name
        }
        var towns = [String: String]()
        var tracks = [[(String, Int)]]()
        var sequences = [String: [(String, Int)]]()
        var next = [String: Int]()
        var travel = false
        var coffeeOnly = false
        var standalone = false
        var expectedCount: Int?
        var guideTown: String?
        let role = #"(?:cafe|coffee (?:shop|spot|bar|house)|coffeehouse|roastery)"#
        let recommendation = #"^(?:(?:my|our|the) )?(?:favou?rite|go-to|best) "# + role +
            #" in (.{2,60}?) (?:is|was)(?: called| named)? (.{2,64})$"#
        let visit = #"^(?:(?:we|i) (?:had|got|grabbed|stopped for) (?:a |an |some )?(?:coffee|espresso|cappuccino|latte) at |(?:our |my )?(?:(?:first|last|next|final) )?stop for (?:coffee|espresso) (?:is|was) )(.{2,64})$"#
        let went = #"^(?:we|i) (?:went to|visited|tried|stopped at) (.{2,64}) for (?:coffee|espresso|a latte)$"#
        let drink = #"(?:an? |some )?(?:iced |hot )?(?:coffees?|espressos?|lattes?|cappuccinos?|cortados?|mochas?|flat whites?)"#
        let at = #"^(?:we|i) (?:had|got|grabbed|ordered) "# + drink + #" at (.{2,64}?) in (.{2,60})$"#
        let to = #"^(?:turn (?:right|left)(?: at the (?:light|square|corner))? and )?(?:(?:go|head)|walk(?: (?:one|two|three|\d) blocks?)?) to (.{2,64}) for "# + drink + "$"
        for (index, passage) in passages.enumerated() where !passage.text.isEmpty {
            if Task.isCancelled { return [] }
            let track = index == 0 ? "caption" : (passage.channel == .timed ? "timed" : passage.kind.rawValue)
            let rows = passage.text.split(whereSeparator: \.isNewline).flatMap { guideRows(String($0), heading: heading) }
            for raw in rows {
                let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
                if line.isEmpty { continue }
                let named = line.recipeGroups(recommendation)
                if named.count == 2, let town = destination(named[0]), let name = brand(named[1]) {
                    towns[town.townKey] = town
                    tracks.append([(name, index)])
                    standalone = true
                    continue
                }
                let order = line.recipeGroups(at)
                if order.count == 2, let town = destination(order[1]), let name = brand(order[0]) {
                    towns[town.townKey] = town
                    tracks.append([(name, index)])
                    standalone = true
                    continue
                }
                if let label = line.recipeGroups(#"^(?:coffee|(?:our |my )?coffee stop) in (.{2,60})$"#).first,
                   let town = destination(label) {
                    towns[town.townKey] = town
                    coffeeOnly = true
                    continue
                }
                if let label = line.recipeGroups(to).first, let name = brand(label) {
                    sequences[track + ".direction", default: []].append((name, index))
                    continue
                }
                if let text = line.recipeGroups(#"^(?:a|our|my) (?:day|weekend|morning|week) in (.{2,60})$"#).first,
                   let town = destination(text) {
                    towns[town.townKey] = town
                    travel = true
                    continue
                }
                let pair = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                if let left = pair.first, let town = heading(String(left).recipeTrim) {
                    towns[town.townKey] = town
                    guideTown = town
                    if let rawCount = String(left).recipeGroups(introCount + subject).first, let count = Int(rawCount) {
                        guard expectedCount == nil || expectedCount == count else { return [] }
                        expectedCount = count
                    }
                    if pair.count == 2, !pair[1].isEmpty {
                        let labels = pair[1].split(separator: ",", omittingEmptySubsequences: false)
                        guard (2...12).contains(labels.count) else { return [] }
                        var list = [(String, Int)]()
                        for (i, piece) in labels.enumerated() {
                            var title = String(piece).recipeTrim
                            if i == labels.count - 1, title.hasPrefix("and ") { title = String(title.dropFirst(4)) }
                            guard let name = brand(title) else { return [] }
                            list.append((name, index))
                        }
                        tracks.append(list)
                    }
                    continue
                }
                if let label = line.recipeGroups(visit).first ?? line.recipeGroups(went).first, let name = brand(label) {
                    sequences[track + ".visit", default: []].append((name, index))
                    continue
                }
                if let (number, rawLabel) = guideEntry(line) {
                    var label = rawLabel
                    if let split = label.range(of: #"\h+[|·–—-]\h+"#, options: .regularExpression),
                       SocialCafeTag.guideOrder(String(label[split.upperBound...])) {
                        label = String(label[..<split.lowerBound])
                    }
                    guard let name = brand(label) else { return [] }
                    guard number == next[track, default: 1] else { return [] }
                    next[track] = number + 1
                    sequences[track, default: []].append((name, index))
                    continue
                }
                if let first = line.first, first == "☕" || first == "☕️",
                   let name = brand(String(line.dropFirst())) {
                    sequences[track + ".cup", default: []].append((name, index))
                    continue
                }
                let narrated = line.recipeGroups(#"^(first|next|then|finally|lastly),?\h+(?:we|i)\h+(?:went to|visited|stopped at)\h+(.{2,64})$"#)
                if narrated.count == 2, let name = brand(narrated[1]) {
                    let key = track + ".route"
                    guard (narrated[0].lowercased() == "first") == (sequences[key] == nil) else { return [] }
                    sequences[key, default: []].append((name, index))
                    continue
                }
                let entry = line.recipeGroups(#"^(?:(?:our|my) )?(first stop|next stop|last stop|final stop|cafe|coffee shop)(?:\h*:\h*|(?<=stop)\h*[,.–—-]\h+|\h+(?:is|was)\h+)(.+)$"#)
                if entry.count == 2, let name = brand(entry[1]) {
                    let kind = entry[0].placeWords
                    let key = track + (kind == "cafe" || kind == "coffee shop" ? ".label" : ".stop")
                    guard key.hasSuffix(".label") || (kind == "first stop") == (sequences[key] == nil) else { return [] }
                    sequences[key, default: []].append((name, index))
                    continue
                }
                // A neighboring district can have an unrelated name.
                // Check only the shop against the guide's declared city.
                let columns = line.recipeGroups(#"^(.{2,64}?)\h+[|·–—]\h+(.{2,60})$"#)
                if columns.count == 2, let name = brand(columns[0]), destination(columns[1]) != nil {
                    sequences[track + ".paired", default: []].append((name, index))
                    continue
                }
                // A guide can repeat its town after every stop. Never ignore
                // a different destination, or assume that it is a district.
                if let guideTown {
                    let pieces = line.recipeGroups(#"^(.{2,64}?)(?:,\h+|\h+(?:in|•|📍)\h+)(.{2,60})$"#)
                    if pieces.count == 2, destination(pieces[1])?.townKey == guideTown.townKey,
                       let name = brand(pieces[0]) {
                        sequences[track + ".located", default: []].append((name, index))
                        continue
                    }
                }
                // Unknown lines can change the subject of a list of names.
                // Don't promote people, credits or products to map queries.
                return []
            }
        }
        guard towns.count == 1, let town = towns.values.first,
              locations.isEmpty || locations == [town.townKey],
              !travel || (tracks.isEmpty && sequences.keys.allSatisfy({ $0.hasSuffix(".visit") })),
              !coffeeOnly || (tracks.isEmpty && sequences.keys.allSatisfy({ $0.hasSuffix(".direction") })),
              !standalone || sequences.isEmpty,
              sequences.allSatisfy({ key, list in ((key.hasSuffix(".direction") ? 1 : 2)...12).contains(list.count) })
        else { return [] }
        tracks += sequences.values.sorted { ($0.first?.1 ?? 0) < ($1.first?.1 ?? 0) }
        guard let order = tracks.first, expectedCount == nil || expectedCount == order.count,
              Set(order.map { $0.0.placeWords }).count == order.count,
              !order.contains(where: { $0.0.townKey == town.townKey }),
              tracks.allSatisfy({ $0.map { $0.0.placeWords } == order.map { $0.0.placeWords } }) else { return [] }
        return order.map { ($0.0, town, $0.1) }
    }

    /// Only compare a locality attached to this very shop. An unrelated
    /// trip, an origin story, or another stop in a tour cannot veto it.
    private static func localVisit(_ input: String) -> (name: String, town: String, introduced: Bool)? {
        let text = businessText(input).recipeTrim
        guard publicAddressContext(input), !promotional(input), !merchandise(input),
              !SocialCafeTag.rejectsVisit(input), !text.contains(where: { "@＠_".contains($0) })
        else { return nil }
        if let address = visitAddress(text) { return (address.name, address.town, true) }
        let shops = SocialCafeTag.storefronts(in: text)
        guard shops.count == 1, let shop = shops.first, SocialCafeTag.isShopName(shop.name),
              let span = text.range(of: shop.name), text[span.upperBound...].range(of: shop.name) == nil
        else { return nil }
        let tail = text[span.upperBound...]
        let lead = text[..<span.lowerBound].split(whereSeparator: { ".!?;".contains($0) })
        let intro = String(lead.last ?? "").recipeTrim.replacingOccurrences(
            of: #"(?i) (?:was|is)$"#, with: "", options: .regularExpression)
        let introduced = visitIntro(intro) || intro.recipeContains(
            #"\b(?:went to|arrived at|stopped (?:at|by)|visited|(?:first|last|second) (?:time at|visit to)|(?:coffee|espresso|latte|tea|cappuccino) at)$"#)
        if tail.contains(where: \.isNewline) || tail.first == "," {
            let line = unmarked(String(tail).trimmingCharacters(in: CharacterSet(charactersIn: ".,!?\n ")))
            let fields = line.components(separatedBy: ",").map(\.recipeTrim)
            if fields.count == 2, fields[1].count == 2, fields[1].allSatisfy(\.isUppercase),
               let town = SocialCafeTag.printedTown(fields[0]) { return (shop.name, town, introduced) }
        }
        if !text.contains(where: \.isNewline), let card = titleCard([text]),
           card.name.placeWords == shop.name.placeWords {
            return (shop.name, card.city, false)
        }
        if let town = statedTown(in: text, store: span) { return (shop.name, town, introduced) }
        // A short heading can introduce the next sentence, but may not
        // follow the visitor across a journey or into another storyline.
        guard lead.count == 2, introduced,
              let town = visitTown(String(lead[0])), lead[0].trimmingCharacters(in: .whitespaces).hasSuffix(town)
        else { return nil }
        return (shop.name, town, true)
    }

    /// A second label may be a neighborhood or a wider region in this
    /// very address. Only use whole fields on an exact venue listing.
    private static func connects(_ place: SocialMapPlace, shop: String, tagged: String, stated: String) -> Bool {
        guard place.valid, place.coffeeCategory, place.name.placeWords == shop,
              let city = place.locality?.townKey, city == stated || city == tagged else { return false }
        let other = city == stated ? tagged : stated
        if place.hasLocality(other) { return true }
        let fields = place.address.split(separator: ",").dropFirst().map { String($0).townKey }
        guard let pivot = fields.firstIndex(of: city) else { return false }
        return fields.dropFirst(pivot + 1).contains(other)
    }

    static func disputedCity(_ post: SocialPublicPost, observations: SocialPostEvidence,
                              found: SocialFindings, supporting: [SocialEvidence]) -> SocialCafe? {
        guard let tagged = post.taggedCity?.townKey, !tagged.isEmpty, found.cafes.count <= 2,
              !found.cafes.contains(where: \.confirmedManually), !isTour(post.caption, observations),
              !Task.isCancelled else { return nil }
        var visit: (name: String, town: String, introduced: Bool)?
        let supplemental = found.cafes.isEmpty ? [] : Array(supporting.prefix(SocialEvidence.blockLimit))
        for raw in [post.caption] + (observations.blocks + supplemental).map(\.text) {
            guard !Task.isCancelled else { return nil }
            guard raw.utf8.count <= 900, SocialCafeTag.hasCoffeeContext(raw),
                  let local = localVisit(raw.asciiCafe) else { continue }
            if let visit, visit.name.placeWords != local.name.placeWords || visit.town.townKey != local.town.townKey {
                return nil
            }
            visit = local
        }
        // Two adjacent video frames can spell a single location card.
        // Do not combine photo pages, or propose a new shop this way.
        if visit == nil, post.album == nil, !observations.truncated, found.cafes.count == 1,
           let existing = found.cafes.first, observations.frames.count == 2,
           let first = observations.frames.first, let last = observations.frames.last,
           (1...2).contains(last.position - first.position),
           first.text.placeWords == existing.name.placeWords, last.text.utf8.count <= 120,
           let card = titleCard([first.text, last.text]), card.name.placeWords == existing.name.placeWords {
            visit = (existing.name, card.city, false)
        }
        guard let visit, visit.town.townKey != tagged, post.permitsCafe(visit.name),
              !TownPhrase.months.contains(visit.town.lowercased()),
              !visit.town.recipeContains(#"\b(?:region|county|state|province|district|neighbou?rhood|area)$"#)
        else { return nil }
        let label = visit.name.placeWords, town = visit.town.townKey
        // A pin below the name may have been split into a second row
        // whose "name" is the town and whose "town" is a region code.
        guard found.cafes.allSatisfy({ row in
            let code = row.city.townKey == tagged ? row.area : row.city
            return row.name.placeWords == label || (row.name.townKey == town && code.count == 2 &&
                code.allSatisfy(\.isUppercase) && !row.hasAddressToReview)
        }) else { return nil }
        if let existing = found.cafes.first(where: { $0.name.placeWords == label }) {
            guard !found.cafes.flatMap(\.choices).contains(where: { connects($0, shop: label, tagged: tagged, stated: town) })
            else { return nil }
            return existing
        }
        // Never create a place from a brand on a list of ingredients.
        // A visit can still introduce a shop beside a separate recipe.
        guard !observations.truncated, !post.missingDescription, !found.cafes.isEmpty || visit.introduced,
              !found.recipes.contains(where: { draft in
                  ([draft.drink] + draft.components).contains { part in
                      ([part.name] + part.items.map(\.name)).contains {
                          (" " + $0.placeWords + " ").contains(" " + label + " ")
                      }
                  }
              }),
              !SocialCafeTag.hasPrivateAddress(post.caption, evidence: observations.blocks),
              !SocialReader.describesFiction(post.caption, observations.blocks) else { return nil }
        return SocialCafe(name: visit.name)
    }

    /// A framing phrase needs to introduce a visit. Merely mentioning
    /// coffee in another title (credits, products, ads) is insufficient.
    private static func visitIntro(_ text: String) -> Bool {
        let label = text.recipeTrim.trimmingCharacters(in: CharacterSet(charactersIn: ".!?:"))
        guard !label.isEmpty, label.count <= 68 else { return false }
        let coffee = #"(?:coffee(?: shop| place)?|cafe|espresso bar)"#
        let stop = "(?:" + coffee + " (?:stop|pick|visit|spot|review|break|run|diary)|" + coffee + "|stop|visit)"
        let heading = #"(?:(?:my|our|today['’]s|a|the|what a) )?(?:(?:weekend|local|new|first|last|next|favou?rite) ){0,2}"#
        let speaker = #"(?:(?:today|yesterday|now) )?(?:(?:we|i) )?(?:finally )?"#
        let visit = #"(?:visited|visiting|arrived at|went to|stopped (?:at|by)|check(?:ed|ing)? out|here at|(?:we are|i am|we were|i was) at)"#
        return label.recipeContains("^" + speaker + visit + "$") ||
            label.recipeContains("^" + heading + stop + #"(?: to| of the (?:day|week|month)| for coffee)?$"#) ||
            label.recipeContains(#"^(?:welcome to|come (?:along|with (?:me|us)) to(?: visit)?)$"#)
    }

    /// Without a listing or region, retain a single complete visit for
    /// review only. Repeated labels can support it. Other context could
    /// change its meaning. A cover or page description alone cannot.
    static func isolatedVisit(to shop: SocialCafe, context: [String], evidence: [SocialEvidence],
                              frames: [SocialEvidence]) -> String? {
        let name = shop.name.placeWords, town = shop.city.placeWords
        let labels: Set<String> = ["", name, town, name + " " + town]
        let statements = Set(context.map(\.placeWords)).subtracting(labels)
        let ending = " " + name + " in " + town
        guard statements.count == 1, let words = statements.first, words.hasSuffix(ending),
              visitIntro(String(words.dropLast(ending.count))),
              !context.contains(where: { $0.contains("?") || $0.contains("？") }) else { return nil }
        let speech = evidence.filter { $0.kind == .speech && $0.channel != nil }
        return (speech + frames).first { item in
            item.text.utf8.count <= 900 && item.text.recipeTrim.first?.isLetter == true &&
                item.text.placeWords == words && publicAddressContext(item.text)
        }?.text
    }

    /// A creator may name the town in a question, introduce the cafe,
    /// then give its address in the next sentence. Keep the three fields
    /// in one short passage. A house number alone is never a street.
    private static func visitAddress(_ text: String) -> (name: String, town: String, street: String, region: String?)? {
        guard text.utf8.count <= 700, text.contains(where: \.isNumber), !text.contains(where: \.isNewline),
              publicAddressContext(text), !SocialCafeTag.movesToAnotherTown(text),
              !text.recipeContains(#"[@＠_]|://|\b(?:hiring|jobs?|employment|residence|family|home|live[sd]?|landlord|plans? to|maybe|almost|last year|left|travelled|flew|rode)\b"#)
        else { return nil }
        let shops = SocialCafeTag.storefronts(in: text)
        guard shops.count == 1, let shop = shops.first, let span = text.range(of: shop.name),
              text[span.upperBound...].range(of: shop.name) == nil else { return nil }
        let lead = String(text[..<span.lowerBound]).recipeTrim
        let clauses = lead.split(whereSeparator: { ".!?;".contains($0) })
        let startsSentence = lead.last.map { ".!?;".contains($0) } ?? true
        let intro = String(clauses.last ?? "").recipeTrim
        guard startsSentence || visitIntro(intro) ||
              intro.recipeContains(#"\b(?:went to|got to|arrived at|stopped (?:by|at)|visited|tried|tried out|check(?:ed)? out|(?:coffee|espresso|latte|tea|cappuccino) at)$"#)
        else { return nil }
        let tail = String(text[span.upperBound...])
        let connector = #"(?i)^(?:\h*[,|–—:]?\h+|[.!?]\h+(?:(?:it['’]s|they['’]re|it is|they are|you can find (?:it|them))\h+)?)(?:(?:is |was )?(?:located )?(?:on|at) )?(?=[0-9])"#
        guard let link = tail.range(of: connector, options: .regularExpression) else { return nil }
        let rest = tail[link.upperBound...]
        let words = rest.prefix(76).prefix { !".,!?;|".contains($0) }.split(separator: " ").prefix(8)
        for end in words.indices.reversed() {
            let slice = String(rest[..<words[end].endIndex])
            var fields = [slice]
            guard let street = SocialCafeTag.takeStreet(from: &fields, explicit: true) else { continue }
            let after = String(rest[words[end].endIndex...])
            guard after.first.map({ $0.isWhitespace || ".,!?;|".contains($0) }) ?? true,
                  !after.contains(where: \.isNumber) else { return nil }
            var towns = Geography(caption: text, evidence: [], namedStores: true).labels
            var nearby = visitTown(clauses.suffix(startsSentence ? 1 : 2).joined(separator: ". "))
            var region: String?
            if let regex = TownPhrase.townAndRegion,
               let match = regex.firstMatch(in: after, range: NSRange(after.startIndex..., in: after)),
               let location = Range(match.range(at: 1), in: after),
               let town = SocialCafeTag.printedTown(String(after[location])) {
                towns[town.townKey] = town
                nearby = town
                region = Range(match.range(at: 2), in: after).map { String(after[$0]) }
            }
            guard let town = nearby, towns.count == 1, towns[town.townKey] != nil,
                  !TownPhrase.months.contains(town.lowercased()), town.townKey != shop.name.townKey else { return nil }
            return (shop.name, town, street, region)
        }
        return nil
    }

    /// On a compact location card, a separate opener can introduce
    /// the visit. The same image must name both shop and locality.
    /// A spoken mention needs an actual visit verb as well.
    private static func visitCard(_ text: String, printed: Bool) -> (name: String, town: String, street: String, region: String?)? {
        guard text.utf8.count <= 240, text.contains(where: \.isNewline), publicAddressContext(text),
              !text.contains(where: { "@＠#＃_".contains($0) || $0.isNumber }),
              !text.recipeContains(#"\b(?:ad|credit|song|cast|brand|product|sponsor|home|inspired by|copycat|recipe|giveaway|customer|ticket|office|work)\b"#)
        else { return nil }
        let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { String($0).recipeTrim }
        guard (2...3).contains(rows.count), let place = rows.last else { return nil }
        let fields = place.components(separatedBy: ",").map(\.recipeTrim)
        guard fields.count == 2, fields[1].count == 2, fields[1].allSatisfy(\.isUppercase) else { return nil }
        let lead = rows.count == 3 ? unmarked(rows[0]) : ""
        let line = unmarked(rows[rows.count - 2]).trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        let names = SocialCafeTag.storefronts(in: line)
        guard names.count == 1, let shop = names.first,
              let card = SocialCafeTag.addressCard([shop.name, unmarked(place)], city: nil, coffeeContext: false)
        else { return nil }
        if rows.count == 3 {
            guard printed, line == shop.name, visitIntro(lead) else { return nil }
        } else {
            guard shop.introduced, line.hasSuffix(shop.name),
                  visitIntro(String(line.dropLast(shop.name.count))) else { return nil }
        }
        return (card.name, card.city, "", card.tag?.regionCode)
    }

    /// Hold a stated name for private review without a general location
    /// search. With a town, check an exact coffee listing before offering it.
    static func statedStores(_ post: SocialPublicPost, evidence: [SocialEvidence],
                             found: SocialFindings, tour: Bool, allowGuide: Bool = true) -> ([Candidate], Bool) {
        guard !Task.isCancelled, !post.missingDescription, evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(post.caption.utf8.count, { $0 + $1.text.utf8.count }) <= RecipeReader.limit
        else { return ([], false) }
        let passages = [SocialEvidence(kind: .frame, position: 0, text: post.caption)] + evidence
        let combined = passages.map(\.text).joined(separator: "\n")
        guard SocialCafeTag.hasCoffeeContext(combined), !SocialCafeTag.rejectsVisit(combined),
              !promotional(combined), !merchandise(combined),
              !combined.recipeContains(#"\b(?:ads?|adverts?|sponsored|advertisement|paid partnership|promo code)\b"#)
        else { return ([], false) }
        let excluded = deniedNames(in: combined)
        let conflicts = disputedPlaces(in: passages.map(\.text))
        guard excluded.count <= 32 else { return ([], true) }
        var mentions = [(name: String, town: String?, index: Int, visit: Bool)]()
        var headings = [String: String](), locations = Set<String>()
        var canInherit = !SocialCafeTag.movesToAnotherTown(combined)
        if let town = post.taggedCity {
            headings[town.townKey] = town
            locations.insert(town.townKey)
        }
        for (index, block) in passages.enumerated() where !block.text.isEmpty {
            if Task.isCancelled { return ([], false) }
            for section in visitSections(block.text) {
                if let town = statedTown(in: section) {
                    headings[town.townKey] = town
                    locations.insert(town.townKey)
                }
                for (name, span) in SocialCafeTag.explicitStores(in: section) where post.permitsCafe(name) {
                    guard mentions.count < 96 else { return ([], true) }
                    let context = townContext(in: section, store: span)
                    if case .blocked = context { continue }
                    if let town = context.name { locations.insert(town.townKey) }
                    guard !conflicts.contains(name.placeWords), !excluded.contains(where: { !distinct(name, from: $0) }) else { continue }
                    let lead = String(section[..<span.lowerBound].suffix(96)).recipeTrim
                    let visit = lead.recipeContains(#"\b(?:stopped (?:at|by)|arrived at|went to|visited|(?:cafe|shop|stop|place|spot)(?: (?:we|i) (?:visited|tried)| for (?:coffee|espresso))? (?:is|was))$"#)
                    mentions.append((name, context.name, index, visit))
                }
            }
        }
        if locations.count > 1 { canInherit = false }
        // Keep store, town and street together. A second mention,
        // a recipe ingredient or another town can veto this inference.
        if !tour, allowGuide, canInherit, excluded.isEmpty, post.taggedCafe == nil,
           combined.contains(where: { $0.isNumber || $0.isNewline }),
           !SocialCafeTag.hasPrivateAddress(post.caption, evidence: evidence),
           !combined.recipeContains(#"\b(?:wrong|incorrect|correction|corrected|relocated|error|moved|update|retract|outdated|actually|closed|changed)\b"#) {
            var stops = [Candidate]()
            for (i, block) in passages.enumerated() {
                guard !Task.isCancelled else { return ([], false) }
                guard block.text.utf8.count <= 700, block.text.contains(where: { $0.isNewline || $0.isNumber }) else { continue }
                let text = block.text.asciiCafe
                let address = found.recipes.isEmpty ? visitAddress(text) : nil
                guard let stop = address ?? visitCard(text, printed: i == 0 || block.kind != .speech),
                      !conflicts.contains(stop.name.placeWords),
                      !found.recipes.contains(where: { draft in
                          ([draft.drink] + draft.components).contains { part in
                              ([part.name] + part.items.map(\.name)).contains {
                                  (" " + $0.placeWords + " ").contains(" " + stop.name.placeWords + " ")
                              }
                          }
                      }),
                      post.permitsCafe(stop.name), locations.isSubset(of: [stop.town.townKey]),
                      mentions.allSatisfy({ $0.name.placeWords == stop.name.placeWords }),
                      found.cafes.allSatisfy({ $0.name.placeWords == stop.name.placeWords && ($0.city.isEmpty || $0.city.townKey == stop.town.townKey) })
                else { continue }
                stops.append(.init(name: stop.name, city: stop.town, second: block.position, supportedByAuthor: i == 0,
                                   supportedBySign: i > 0 && block.kind != .speech, introduced: false,
                                   exactListingOnly: true, requiresCity: true, street: stop.street, regionCode: stop.region))
            }
            if var first = stops.first, stops.allSatisfy({ $0.clue.query.placeWords == first.clue.query.placeWords }) {
                let regions = Set(stops.compactMap(\.regionCode))
                guard regions.count <= 1 else { return ([], false) }
                first.regionCode = regions.first
                return ([first], false)
            }
        }
        let shared = canInherit && headings.count == 1 ? headings.values.first : nil
        if allowGuide, canInherit, excluded.isEmpty, found.recipes.isEmpty, mentions.count < 12 {
            let guide = groupedStops(passages, city: shared, locations: locations, conflicts: conflicts, post: post)
            // A single stop with "Coffee" in its title can already have
            // matched. Fill in its neighbors only if the complete ordered
            // list accounts for every mention and its stated location.
            if guide.count > mentions.count, mentions.allSatisfy({ item in
                guide.contains { name, town, _ in
                    name.placeWords == item.name.placeWords && (item.town == nil || item.town?.townKey == town.townKey)
                }
            }) {
                mentions = guide.map { ($0.0, $0.1, $0.2, false) }
            }
        }
        // A loose destination heading cannot override a different town
        // on a title card, even if the speech could not be aligned.
        let printed = shared != nil && post.album == nil && !tour && post.taggedCity == nil
            ? signTowns(evidence) : [:]
        var result = [Candidate](), remaining = 24 - found.cafes.count
        var used = Set<String>(), omitted = false
        let names = Set(mentions.map { $0.name.placeWords })
        for (name, local, index, visit) in mentions {
            let city = local ?? shared ?? ""
            if local == nil, printed[name.placeWords]?.contains(where: { $0 != city.townKey }) == true { continue }
            let item = passages[index]
            if city.isEmpty {
                guard locations.isEmpty, visit, (index == 0 || item.kind == .speech),
                      found.recipes.isEmpty, found.cafes.isEmpty else { continue }
            }
            guard city.townKey != name.townKey, post.taggedCity == nil || city.townKey == post.taggedCity?.townKey,
                  found.recipes.isEmpty || visit || tour,
                  !found.recipes.contains(where: { $0.drink.name.placeWords == name.placeWords }) else { continue }
            let same = found.cafes.filter { $0.name.placeWords == name.placeWords }
            if !found.cafes.isEmpty, !tour, names.count == 1, same.isEmpty { continue }
            guard used.insert(name.placeWords + "|" + city.townKey).inserted else { continue }
            if !same.contains(where: { $0.city.isEmpty || $0.city.townKey == city.townKey }) {
                guard remaining > 0 else { omitted = true; continue }
                remaining -= 1
            }
            // A rejected regional listing must not return via the fallback.
            let region = !tour && names.count == 1 && local != nil
                ? regionalVisit(item.text, name: name, town: city)?.tag?.regionCode : nil
            result.append(.init(name: name, city: city, second: item.position, supportedByAuthor: index == 0,
                                supportedBySign: index > 0 && item.kind != .speech, introduced: false,
                                exactListingOnly: true, requiresCity: true, regionCode: region))
        }
        return (result, omitted)
    }
}
#endif
