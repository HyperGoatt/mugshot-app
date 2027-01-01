#if DEBUG
import CryptoKit
import Foundation

extension RecipePortion {
    /// A vessel's advertised capacity is not a drink ingredient.
    var isMeasuredVessel: Bool {
        guard amount != nil else { return false }
        let type = #"(?:mugs?|tumblers?|pitchers?|glass(?:es)?|bottles?|flasks?|thermos(?:es)?|carafes?|decanters?|jugs?|steins?)"#
        let end = #"(?:\s+(?:with|and|includes?)\s+.*|[.!,]?)$"#
        if name.recipeContains(#"\b"# + type + end) { return true }
        // A unit like "1 cup" is consumed by RecipePortion.parse. In a
        // listing like "350 ml ceramic cup" the remaining noun is the item.
        let capacity = unit.recipeContains(#"^(?:fl\.?\s*oz|oz|ounces?|ml|millilit(?:er|re)s?|l|lit(?:er|re)s?)$"#)
        return name.recipeContains((capacity ? #"\b"# : "^") + "cups?" + end)
    }
}

struct SocialMapPlace: Identifiable, Equatable, Sendable, Codable {
    var id: String
    var name: String
    var address: String
    var latitude: Double
    var longitude: Double
    var coffeeCategory: Bool
    /// Optional Maps locality fields. A listing's formatted postal address
    /// can omit its district. Older saved reviews have neither value.
    var locality: String?
    var district: String?

    // The persisted shortlist has a separate 12-place limit. Never
    // infer uniqueness from a prefix of an oversized provider response.
    static let directoryLimit = 64

    var valid: Bool {
        !id.recipeTrim.isEmpty && !name.recipeTrim.isEmpty && !address.recipeTrim.isEmpty &&
            id.utf8.count <= 1024 && name.utf8.count <= 512 && address.utf8.count <= 1200 &&
            (-90...90).contains(latitude) && (-180...180).contains(longitude) &&
            [locality, district].compactMap { $0 }.allSatisfy {
                $0.utf8.count <= 240 && !$0.recipeTrim.isEmpty && !$0.recipeContains(#"[\p{C}@<>#]|://|www\."#)
            }
    }

    /// A street may be named for a neighboring town. Compare complete
    /// locality fields after the street, never substrings of an address.
    func hasLocality(_ key: String) -> Bool {
        let expected = key.townKey
        guard !expected.isEmpty else { return false }
        if locality?.townKey == expected || district?.townKey == expected { return true }
        let fields = address.split(separator: ",").dropFirst().map { part in
            // International addresses can put a postal code on either
            // side of the locality, including on a separate district row.
            var words = String(part).placeWords.split(separator: " ")
            func postal(_ word: Substring) -> Bool {
                (4...6).contains(word.count) && word.allSatisfy(\.isNumber)
            }
            if let first = words.first, postal(first) { words.removeFirst() }
            if let last = words.last, postal(last) { words.removeLast() }
            return words.joined(separator: " ").townKey
        }
        // If Maps identifies a different city, a district may still appear
        // before it. Later fields describe postal regions or countries.
        if let locality {
            guard let city = fields.firstIndex(of: locality.townKey) else { return false }
            return fields[..<city].contains(expected)
        }
        return fields.contains(expected)
    }
}

struct SocialCafe: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var name: String
    var city = ""
    var area = ""
    var tip = ""
    var choices: [SocialMapPlace] = []
    var selectedID: String?
    var confirmedManually = false
    var requiresLocationConfirmation: Bool?
    /// A completed, locality-constrained search must not be followed by
    /// a less specific automatic search. Manual search is always available.
    var directoryChecked: Bool?
    /// A single exact name and city can cross a neighborhood boundary.
    /// Keep a conflicting address apart from all matched choices.
    var differentDistrict: SocialMapPlace?
    var hasAddressToReview: Bool { !choices.isEmpty || differentDistrict != nil }
    var awaitsLookup: Bool { directoryChecked != true && !confirmedManually && !hasAddressToReview }
    var tag: SocialCafeTag?
    var chosen: SocialMapPlace? {
        // Pending reviews can contain a choice inferred by an older
        // reader. Recheck its geography, preserving explicit decisions.
        choices.first { $0.id == selectedID && $0.valid && (confirmedManually || agreesWithGeography($0)) }
    }
    var query: String { [name, tag?.street ?? "", area, city].filter { !$0.recipeTrim.isEmpty }.joined(separator: ", ") }

    /// The display string and local branch identity include the street.
    /// Do not put it in an automatic search, even for a previously saved
    /// clue. Check the full label for contact information before omission.
    var directoryQuery: String? {
        func locality(_ value: String) -> Bool {
            guard value.contains(where: \.isNumber) else { return true }
            return value.recipeContains(#"^(?:(?:district|ward|zone|sector|zona|distrito)\h+\d{1,3}|\d{1,3}(?:st|nd|rd|th)\h+(?:district|ward))$"#)
        }
        guard !name.recipeTrim.isEmpty, tag?.validRegion != false, SocialCafeTag.safeDirectoryText(query),
              !SocialCafeTag.hasPrivateAddress(query, evidence: []),
              locality(area), locality(city), !SocialCafeTag.containsStreet(name)
        else { return nil }
        return [name, area, city].filter { !$0.recipeTrim.isEmpty }.joined(separator: ", ")
    }

    init(name: String, city: String = "", area: String = "", tip: String = "") {
        self.id = UUID()
        self.name = name
        self.city = city
        self.area = area
        self.tip = tip
    }

    /// A city name in a district field (or vice versa) can help a person
    /// recognize an address. It cannot override what Maps explicitly
    /// reports for the two roles when choosing a branch automatically.
    private func agreesWithGeography(_ place: SocialMapPlace) -> Bool {
        tag?.permitsRegion(of: place.address, city: city) != false &&
            (city.isEmpty || place.locality == nil || place.locality?.townKey == city.townKey) &&
            (area.isEmpty || place.district == nil || place.district?.townKey == area.townKey)
    }

    /// Neighborhood boundaries vary. Keep an otherwise verified address
    /// apart from the matching choices, never as a one-tap confirmation.
    func canReviewDistrict(of place: SocialMapPlace) -> Bool {
        guard place.valid, !area.isEmpty, let district = place.district,
              district.townKey != area.townKey, place.hasLocality(city) else { return false }
        guard let tag else { return place.name.placeWords == name.placeWords }
        // Only a numbered storefront in the tagged city can overcome a
        // neighborhood disagreement. Reuse strict street and business
        // matching. No fallback by name, vicinity or category alone.
        guard place.coffeeCategory, tag.street.contains(where: \.isNumber),
              place.locality == nil || place.locality?.townKey == city.townKey else { return false }
        var numbered = self
        numbered.area = ""
        return tag.matches(place, for: numbered) && !tag.matches(place, for: self)
    }

    /// Only a coffee listing with the exact name, Maps city and any
    /// supplied neighborhood can displace a namesake in another town.
    /// Keep the provider's order within each group. This is for automatic
    /// lookups only. A person can always search and choose another address.
    private func reviewChoices(_ candidates: [SocialMapPlace]) -> [SocialMapPlace] {
        let town = city.townKey, local = area.townKey, expected = name.placeWords
        guard candidates.count > 1, !town.isEmpty, !expected.isEmpty else { return candidates }
        var exact = [SocialMapPlace](), nearby = [SocialMapPlace](), possible = [SocialMapPlace]()
        for place in candidates {
            if place.locality?.townKey == town {
                if place.coffeeCategory, place.name.placeWords == expected,
                   local.isEmpty || (place.hasLocality(local) && agreesWithGeography(place)) {
                    exact.append(place)
                } else {
                    nearby.append(place)
                }
            } else if tag != nil || place.locality == nil || place.hasLocality(town) || place.hasLocality(local) {
                // A district can have a different postal city. A tagged
                // street or missing city must never be ruled out by rank.
                possible.append(place)
            }
        }
        guard !exact.isEmpty else { return candidates }
        // A common district label can recur in unrelated towns. Require
        // both structured fields on both sides before ruling that out.
        // A numbered street shared across postal boundaries, a town used
        // as a district, or a tagged storefront still merits review.
        if tag == nil, !local.isEmpty, local != town,
           exact.contains(where: { $0.district?.townKey == local }) {
            func street(_ place: SocialMapPlace) -> String {
                SocialCafeTag.streetKey(String(place.address.prefix { $0 != "," }))
            }
            let streets = Set(exact.map(street).filter { $0.contains(where: \.isNumber) })
            possible.removeAll { place in
                guard let other = place.locality?.townKey, !other.isEmpty, other != local,
                      place.district?.townKey == local, !place.hasLocality(town) else { return false }
                return !streets.contains(street(place))
            }
        }
        return exact + nearby + possible
    }

    /// A spelled-out region in a post and its postal abbreviation on a Maps
    /// card are the same constraint. Never infer a region from the device.
    private static let postalRegions: [String: String] = [
        "alabama": "AL", "alaska": "AK", "arizona": "AZ", "arkansas": "AR", "california": "CA",
        "colorado": "CO", "connecticut": "CT", "delaware": "DE", "district of columbia": "DC",
        "florida": "FL", "georgia": "GA", "hawaii": "HI", "idaho": "ID", "illinois": "IL",
        "indiana": "IN", "iowa": "IA", "kansas": "KS", "kentucky": "KY", "louisiana": "LA",
        "maine": "ME", "maryland": "MD", "massachusetts": "MA", "michigan": "MI", "minnesota": "MN",
        "mississippi": "MS", "missouri": "MO", "montana": "MT", "nebraska": "NE", "nevada": "NV",
        "new hampshire": "NH", "new jersey": "NJ", "new mexico": "NM", "new york": "NY",
        "north carolina": "NC", "north dakota": "ND", "ohio": "OH", "oklahoma": "OK",
        "oregon": "OR", "pennsylvania": "PA", "rhode island": "RI", "south carolina": "SC",
        "south dakota": "SD", "tennessee": "TN", "texas": "TX", "utah": "UT", "vermont": "VT",
        "virginia": "VA", "washington": "WA", "west virginia": "WV", "wisconsin": "WI", "wyoming": "WY",
        "puerto rico": "PR", "alberta": "AB", "british columbia": "BC", "manitoba": "MB",
        "new brunswick": "NB", "newfoundland and labrador": "NL", "northwest territories": "NT",
        "nova scotia": "NS", "nunavut": "NU", "ontario": "ON", "prince edward island": "PE",
        "quebec": "QC", "saskatchewan": "SK", "yukon": "YT"
    ]

    static func postalCode(for region: String) -> String? {
        if region.utf8.count == 2, region.utf8.allSatisfy({ (65...90).contains($0) }) { return region }
        return postalRegions[region.placeWords]
    }

    static func isPostalRegion(_ code: String) -> Bool { postalRegions.values.contains(code) }

    var sheetTown: (name: String, region: String?) {
        let fields = city.components(separatedBy: ",").map(\.recipeTrim)
        if fields.count == 2, !fields[0].isEmpty, let code = Self.postalCode(for: fields[1]) {
            return (fields[0], code)
        }
        if fields.count == 1, let split = city.lastIndex(of: " ") {
            let code = String(city[city.index(after: split)...])
            if code.count == 2, Self.postalRegions.values.contains(code) {
                return (String(city[..<split]).recipeTrim, code)
            }
        }
        return (city, nil)
    }

    var directoryTown: String {
        let town = sheetTown
        return town.region.map { town.name + ", " + $0 } ?? city
    }

    /// Preserve the business words. "Finch Coffee Shop" can be listed as
    /// "Finch Coffee" or "Finch", never an arbitrary partial name.
    var shorterCafeNames: [String] {
        let words = name.placeWords
        for suffix in [" coffee roasters", " coffee shop", " coffee house", " coffee bar", " coffee", " cafe"] where words.hasSuffix(suffix) {
            let stem = String(words.dropLast(suffix.count))
            guard stem.count >= 3, !stem.contains(where: \.isNumber),
                  !["the", "coffee", "cafe", "best", "local", "new", "our", "your", "shop"].contains(stem)
            else { return [] }
            return suffix.hasPrefix(" coffee ") ? [stem + " coffee", stem] : [stem]
        }
        return []
    }

    private func sameTownForReview(_ place: SocialMapPlace) -> Bool {
        let town = sheetTown
        guard !town.name.isEmpty, place.hasLocality(town.name),
              place.locality == nil || place.locality?.townKey == town.name.townKey else { return false }
        guard let region = town.region else { return true }
        let fields = place.address.components(separatedBy: ",").map(\.recipeTrim)
        guard let index = fields.dropFirst().firstIndex(where: { $0.townKey == town.name.townKey }),
              fields.indices.contains(index + 1) else { return false }
        let printed = fields[index + 1].replacingOccurrences(
            of: #"\s+(?:\d{4,6}(?:-\d{4})?|[A-Z]\d[A-Z]\s?\d[A-Z]\d)$"#,
            with: "", options: [.regularExpression, .caseInsensitive]).recipeTrim
        return Self.postalCode(for: printed) == region
    }

    /// A single compatible directory listing can appear above the Save button.
    /// It never becomes a selection until the person taps that button.
    var addressForConfirmation: SocialMapPlace? {
        if let chosen { return chosen }
        if let taggedMatch { return taggedMatch }
        guard tag == nil, choices.count == 1, let place = choices.first, place.valid,
              place.coffeeCategory, sameTownForReview(place),
              place.name.placeWords == name.placeWords || shorterCafeNames.contains(place.name.placeWords),
              area.isEmpty || place.district == nil || place.district?.townKey == area.townKey
        else { return nil }
        return place
    }

    /// Match older unresolved pins locally. Previous readers stored the postal
    /// town as the area when the platform supplied a different municipality.
    /// A shared name, a failed search or a nearby coordinate is insufficient.
    func duplicates(_ verified: SocialCafe, at place: SocialMapPlace) -> Bool {
        guard !confirmedManually, selectedID == nil, differentDistrict == nil,
              name.placeWords == verified.name.placeWords, !name.placeWords.isEmpty,
              place.valid, place.coffeeCategory else { return false }
        if !choices.isEmpty {
            guard choices.count == 1, let match = addressForConfirmation else { return false }
            return match.id == place.id && match.address.placeWords == place.address.placeWords
        }
        guard place.name.placeWords == name.placeWords else { return false }
        if let tag {
            let street = SocialCafeTag.streetKey(tag.street)
            let first = SocialCafeTag.streetKey(String(place.address.prefix { $0 != "," }))
            guard street.contains(where: \.isNumber), street == first, !city.isEmpty else { return false }
            if sameTownForReview(place) && tag.matches(place, for: self, forReview: false) { return true }
            // A legacy storefront tag may have swapped city and district.
            // Cross that boundary only for the exact numbered business with
            // an independently verified postal city. Never for a city pin.
            return tag.cityOnly != true && tag.district.isEmpty && !area.isEmpty &&
                place.locality?.townKey == area.townKey && verified.sheetTown.name.townKey == area.townKey &&
                tag.permitsRegion(of: place.address, city: area)
        }
        // A verified numbered tag may have a second, town-only caption.
        guard let pin = verified.tag, pin.street.contains(where: \.isNumber),
              !verified.city.isEmpty, sameTownForReview(place) else { return false }
        return area.isEmpty || place.district?.townKey == area.townKey
    }

    /// Text from a post is only a search clue. A nearby point of interest,
    /// name alone or two matching branches never suffice for a selection.
    mutating func resolve(_ matches: [SocialMapPlace]) {
        differentDistrict = nil
        confirmedManually = false
        selectedID = nil
        guard matches.count <= SocialMapPlace.directoryLimit else {
            choices = []
            return
        }
        var seen: Set<String> = []
        let valid = matches.filter(\.valid)
        let town = city.placeWords, local = area.placeWords, expected = name.placeWords
        let candidates = valid.filter { place in
            if let tag { return tag.matches(place, for: self) }
            // Consider exact names together. A fuzzy name must have local evidence.
            let candidate = place.name.placeWords
            if sheetTown.region != nil, !sameTownForReview(place) { return false }
            if candidate == expected { return true }
            if shorterCafeNames.contains(candidate), place.coffeeCategory, sameTownForReview(place) { return true }
            let named = " " + candidate + " "
            guard !expected.isEmpty, named.contains(" " + expected + " ") else { return false }
            if town.isEmpty { return true }
            return place.hasLocality(town) || place.hasLocality(local)
        }.filter { seen.insert($0.id).inserted }
        // Only the displayed choices are capped. An otherwise complete
        // postal address can lack the provider's structured locality fields.
        let ranked = reviewChoices(candidates)
        let canSelect = tag == nil && requiresLocationConfirmation != true &&
            !town.isEmpty && !local.isEmpty && local.townKey != town.townKey && !expected.isEmpty
        let inTown = canSelect || ranked.count > 12 ? candidates.filter { place in
            !town.isEmpty && place.name.placeWords == expected && place.hasLocality(town) &&
                (local.isEmpty || place.hasLocality(local))
        } : []
        if ranked.count > 12, !inTown.isEmpty {
            let ids = Set(inTown.map(\.id))
            let grouped = ranked.filter { ids.contains($0.id) } + ranked.filter { !ids.contains($0.id) }
            choices = Array(grouped.prefix(12))
        } else {
            choices = Array(ranked.prefix(12))
        }
        if tag != nil, choices.isEmpty {
            let alternatives = valid.filter { canReviewDistrict(of: $0) && seen.insert($0.id).inserted }
            if alternatives.count == 1 {
                differentDistrict = alternatives.first
                requiresLocationConfirmation = true
                directoryChecked = true
            }
        }
        // Every candidate still counts toward a tie, including branches
        // omitted from the visible shortlist.
        if canSelect, inTown.count == 1, let single = inTown.first, single.coffeeCategory,
           agreesWithGeography(single), choices.contains(where: { $0.id == single.id }) {
            selectedID = single.id
        }
    }

    /// A city-only roundup with a single named branch can hide the other
    /// addresses. Use the returned venue as the center, never the device.
    var branchAnchor: SocialMapPlace? {
        guard requiresLocationConfirmation == true, area.isEmpty, !confirmedManually,
              selectedID == nil, choices.count == 1, let anchor = choices.first,
              anchor.valid, anchor.coffeeCategory, (3...68).contains(name.count),
              name.recipeContains(#"^[\p{L}][\p{L}0-9 ’'&.-]+$"#),
              anchor.name.placeWords != name.placeWords,
              isLocalBranch(anchor.name, address: anchor.address) else { return nil }
        return anchor
    }

    func isLocalBranch(_ title: String, address: String) -> Bool {
        let base = name.placeWords, candidate = title.placeWords, town = city.placeWords
        guard !town.isEmpty, !base.isEmpty, tag?.permitsRegion(of: address, city: city) != false,
              address.split(separator: ",").dropFirst().contains(where: { String($0).placeWords == town })
        else { return false }
        return candidate == base || candidate.hasPrefix(base + " on ") || candidate.hasPrefix(base + " at ")
    }

    mutating func includeBranches(_ places: [SocialMapPlace], for original: Self) {
        guard self == original, branchAnchor != nil else { return }
        var seen = Set(choices.map(\.id))
        for place in places where choices.count < 4 {
            guard place.valid, place.coffeeCategory, isLocalBranch(place.name, address: place.address),
                  seen.insert(place.id).inserted else { continue }
            choices.append(place)
        }
    }

    /// Compare the short sign locally. Neither the text nor the ranking
    /// goes into the search, the selected place or a saved post.
    func branchMatching(_ sign: String?) -> SocialMapPlace? {
        guard let sign, let separator = sign.range(of: " · ") else { return nil }
        let lines = sign[separator.upperBound...].components(separatedBy: " / ")
        guard lines.count == 2, lines[0].placeWords == name.placeWords else { return nil }
        let suffix = lines[1].placeWords
        guard suffix.hasPrefix("on ") || suffix.hasPrefix("at ") else { return nil }
        let matches = choices.filter {
            $0.valid && $0.coffeeCategory && $0.name.placeWords == name.placeWords + " " + suffix
                && isLocalBranch($0.name, address: $0.address)
        }
        return matches.count == 1 ? matches.first : nil
    }

    mutating func choose(_ place: SocialMapPlace) {
        guard place.valid else { return }
        differentDistrict = nil
        if !choices.contains(where: { $0.id == place.id }) { choices = [place] + Array(choices.prefix(11)) }
        selectedID = place.id
        confirmedManually = true
    }
}

extension String {
    var placeWords: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"['’]"#, with: "", options: .regularExpression)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct SocialEvidence: Sendable {
    enum Kind: String, Sendable { case slide, speech, frame }
    /// An unfinished movie track is never an additional transcript.
    /// Its valid packets can only supply a reason to withhold a result.
    enum Channel: Sendable { case spoken, timed, noticeOnly, dictation }
    // The public reader can yield 192 frames plus two independent text
    // tracks. Keep a separate total byte limit for untrusted observations.
    static let blockLimit = 384
    /// Safety notices can arrive after enough material to fill the
    /// positive reader several times. A scan can only remove a proposal.
    /// Include both tracks and the frames, without an unbounded join.
    static func withinNoticeLimit(_ caption: String, _ items: [Self]) -> Bool {
        var bytes = 1024 * 1024 - caption.utf8.count
        guard bytes >= 0, items.count <= 2048 else { return false }
        for item in items {
            bytes -= item.text.utf8.count
            if bytes < 0 { return false }
        }
        return true
    }
    let kind: Kind
    /// 1-based slide number, or elapsed whole seconds for speech and frames.
    let position: Int
    let text: String
    var channel: Channel?

    /// Only local, final speech can supply a clock. These word times are
    /// transient, bounded by the transcript and never part of a ticket.
    struct WordTime: Sendable {
        let start: Double
        let end: Double
        let confidence: Double
    }
    var speechTimes: [WordTime]?

    /// A preview or an alternative label can repeat a later card before
    /// any slide has loaded. It can correct facts, never number the cards.
    var isSupportingDetail = false
    var supportingDetail: Self {
        var copy = self
        copy.isSupportingDetail = true
        return copy
    }
}

struct SocialFindings: Equatable, Codable, Sendable {
    enum DraftSource: String, Codable, Sendable { case photos, narration, collection }
    var recipes: [RecipeImport] = []
    var cafes: [SocialCafe] = []
    var incomplete = false
    var credit: SocialPreviewCredit?
    var captionRecipe: UUID?
    var draftSource: DraftSource?
    /// A preview may be fully measured before media or a correction
    /// arrives. Keep this distinction across an interruption or relaunch.
    var awaitingMedia: Bool?
    var isEmpty: Bool { recipes.isEmpty && cafes.isEmpty }

    /// An earlier card is evidence for reconciling this live read only.
    /// Never persist it or infer that a reopened draft had a matching card.
    var earlierCardItems: [RecipePortion]?
    private enum CodingKeys: String, CodingKey {
        case recipes, cafes, incomplete, credit, captionRecipe, draftSource, awaitingMedia
    }
}

extension RecipeImport {
    var isCompleteForSocialSave: Bool {
        warnings.isEmpty && hasMeasuredParts && SocialReader.supportsAutomaticSave(self)
    }

    var hasMeasuredParts: Bool {
        let parts = [drink] + selected
        guard canSave, parts.allSatisfy({ part in
            !part.name.recipeTrim.isEmpty && part.hasMethod && !part.items.isEmpty &&
                part.items.contains { $0.amount != nil } && part.items.allSatisfy { !$0.name.recipeTrim.isEmpty }
        }) else { return false }
        return selected.allSatisfy { component in
            drink.items.contains { $0.componentID == component.id && $0.amount != nil }
        }
    }
}

/// Conservative extraction for material actually supplied to Mugshot. Never
/// invokes a resolver. A mention or an attractive photo is not a recipe.
enum SocialReader {
    // Require the output of a preparation, not just an ingredient that
    // happens to have a drink name. Unfamiliar names still allow review.
    private static let beverage = #"\b(?:latte|mocha|cappuccino|espresso|cortado|americano|macchiato|flat white|frapp(?:e|uccino)|affogato|cold brew|pour[- ]over|filter coffee|coffee|chai|matcha|hojicha|tea|cocoa|hot chocolate|smoothie|shake|milkshake|soda|lemonade|tonic|steamer|fizz|juice|spritz|milk|drink|syrup|sauce|spice mix|foam|cream|concentrate|topping)s?\s*(?:recipe)?\s*[:.!]?$"#

    static func supportsAutomaticSave(_ recipe: RecipeImport) -> Bool {
        let title = recipe.drink.name.recipeTrim
        guard title.count <= 72, title.recipeContains(beverage),
              !title.recipeContains(#"[.!?]\s|\b(?:tips?|directions|shop|tutorial|benefits|review|diy|how to|for sale|sale|clean(?:er|ing)?|scrub|edible|calories|body|soap|wax|mould|disinfect|shampoo|nutrition)\b"#) else { return false }
        return ([recipe.drink] + recipe.selected).allSatisfy { part in
            // A measured pair cannot vouch for the rest of a list.
            // An explicit but nonnumeric instruction can supplement two
            // measured ingredients. Never invent a number for a pinch.
            let measured = part.items.filter { $0.amount != nil && !$0.unit.isEmpty }
            return measured.count >= 2 && part.items.allSatisfy { item in
                if item.amount == nil {
                    return SocialRecipeDrafts.isServingMeasure(item)
                }
                return !item.name.recipeContains(#"(?::\s*$|^for (?:the |your )?(?:syrup|batch|drink|base|foam|serving)\b|[#$@]|://|\b(?:nutrition facts|per serving|directions|equipment|instructions|step \d|serves \d)\b)"#)
            }
        }
    }

    /// Exclude an explicit different product or meal at the level of a
    /// single recipe. A drink named after a dessert is still a drink.
    private static func unrelatedProduct(_ draft: RecipeImport) -> Bool {
        let name = draft.drink.name.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        if SocialMeasuredRecipe.otherUse(name) { return true }
        if name.recipeContains(#"\b(?:cleaning (?:spray|solution)|detergent|descaler|polish|scrub|skin care|hair (?:mask|rinse)|face (?:wash|mask)|facial|masks?|soap|balm|moisturi[sz]er|bath (?:salts?|bombs?)|body (?:wash|butter)|candles?|wax melts?|resin|play ?dough|paint|slime|fertili[sz]er|plant food|pet food|dog treats?|shampoo|potpourri|room spray|air freshener|deodorant)\b"#) { return true }
        if name.recipeContains(#"\b(?:biscuits?|cookies?|muffins?|cakes?|pancakes?|waffles?|cupcakes?|cheesecakes?|brownies?|doughnuts?|donuts?|scones?|pastries|tarts?|bread|dough|frosting|icing|pudding|oatmeal|overnight oats|granola|tiramisu|pies?|fudge|gelato|ice cream|popsicles?|marinade|dressing|salad|soup|supper|breakfast|sandwich(?:es)?|chicken|steak|ribs|tofu|pasta|rice|noodles|meatballs|burgers?|glaze|gravy|stew|porridge|rub)\s*(?:recipe)?\s*[:.!]?$"#) {
            return true
        }
        // Older/numbered formats can leave a method sentence among the
        // unmeasured lines. It can still describe the intended use.
        let unmeasured = draft.drink.items.filter { $0.amount == nil && $0.name.split(separator: " ").count > 3 }
        let method = (draft.drink.steps + unmeasured.map(\.name)).joined(separator: "\n")
        let supplies = draft.drink.items.map(\.name).joined(separator: "\n")
        // Counters on an equipment tour can look like serving sizes,
        // even when a tool name starts with the name of a drink.
        if !draft.drink.hasMethod && SocialRecipeDrafts.listsEquipmentOnly(draft.drink.items) { return true }
        let offersDrink = method.recipeContains(#"\b(?:serve (?:over|with) ice|(?:pour|serve|strain) into (?:a |your )?(?:glass|cup|mug)|drink|sip|steam (?:the )?milk|froth|extract (?:the )?espresso)\b"#)
        let namedDrink = name.recipeContains(beverage)
        // A recipe can introduce coffee as an ingredient in a baked
        // dish. Require both supplies and method before rejecting it.
        if !offersDrink, supplies.recipeContains(#"\b(?:flour|yeast|baking powder|sourdough)\b"#),
           (name + "\n" + method + "\n" + supplies).recipeContains(#"\b(?:bak(?:e|ing)|knead|dough|oven|batter|proof the)\b"#) {
            return true
        }
        // Text on packaging and nutrition panels can look remarkably
        // like quantities. A recipe can still follow either in the post.
        if !offersDrink && name.recipeContains(#"\b(?:nutrition|calories|supplement|intake|portions?|fees|serving size|tablets?|capsules?|gummies|for sale|bundle|price|kcal)\b"#)
            && !method.recipeContains(#"\b(?:brew|steep|shake|stir|mix|combine|blend|whisk|pour)\b"#) { return true }
        if !namedDrink && !offersDrink {
            // A label such as "recipe for ..." is not evidence of a drink
            // by itself. In particular inspirational cards use cooking
            // verbs and units for abstract nouns. A signature name can be
            // supported by a liquid, a brewing action or a serving vessel.
            if !draft.asComponent && draft.components.isEmpty && !SocialMeasuredRecipe.hasDrinkHeading(name) &&
                !name.recipeContains(SocialRecipeDrafts.drinkHeading) &&
                !supplies.recipeContains(#"\b(?:"# + SocialRecipeDrafts.preparation + #"|water|milk|cream|juice|soda|sparkling|yogurt|kefir|kombucha|ice|lemon|lime|sugar|honey|liqueur|vodka|gin|rum|wine|agua|leche|eau|lait|leite|acqua|suco|zumo)\b"#) &&
                !method.recipeContains(#"\b(?:brew|infuse|steep|froth|steam|glass|pitcher|cup|mug|ice|shaker)\b"#) {
                return true
            }
            // An unfamiliar name may be a perfectly good signature drink.
            // Require independent evidence of a different intended use.
            if method.recipeContains(#"\b(?:bak(?:e|ing)|knead|preheat (?:the |your )?oven|marinate|pan[- ]fry|sear|saut[eé]|toss with (?:the )?(?:salad|pasta)|cook (?:the )?(?:chicken|steak|meat)|brush (?:it )?onto|chill and cut|slice|scrape into|roll in|soak (?:the )?bread)\b"#) ||
                supplies.recipeContains(#"\b(?:flour|yeast|bread|sourdough|baking powder|chicken|fish|beef|glue|paint|perlite|soil|soap)\b"#) ||
                name.recipeContains(#"\b(?:clean(?:er|ing)|washing|resetting|rinse|stain remover|craft|potting|cosmetic|eye pads|face|pet|paper)\b"#) {
                return true
            }
        }
        // Do not turn nutrient amounts, package sizes or prices into a
        // recipe, even when the label names an actual beverage.
        return !draft.drink.items.isEmpty && draft.drink.items.allSatisfy {
            $0.name.recipeContains(#"\b(?:calories|kcal|carbs?|carbohydrates?|protein|sodium|fiber|fat|caffeine|servings?|price|off|sale|discount|shipping)\b"#)
        }
    }

    /// A preparation method and precise units can describe many kinds of
    /// products. Respect explicit intended use across all available channels
    /// before any format-specific parser can propose a drink.
    private static func nonfoodInstructions(_ text: String) -> Bool {
        // These warnings can appear on a container even when the
        // narration and the rest of the recipe are in English.
        if text.recipeContains(#"\b(?:n[aã]o (?:beber|ingerir)|ne pas (?:boire|ing[eé]rer)|non (?:bere|ingerire)|uso (?:externo|esterno)|usage externe|nicht (?:trinken|verzehren))\b"#) {
            return true
        }
        // A warning can be a whole subtitle or a label on a picture.
        // Require an imperative ending, unlike "Do not drink until cool."
        let stop = #"(?:do\h+not|don['’]?t|never)\h+(?:eat|drink|ingest|consume)"#
        if text.recipeContains(#"(?m)(?:^|[.!?;:])[\h\p{S}\p{P}\p{M}]{0,16}(?:(?:warning|caution|attention|important)[\h:–—-]{1,6})?(?:"# +
            stop + #"|for (?:decoration|display) only|not for internal use)\h*(?:[.!?]|$)"#) {
            return true
        }
        // A creator may label a replica. A passing mention of supplies
        // on the same page is not a statement about the recipe.
        if text.recipeContains(#"(?m)(?:^|[.!?])\h*(?:this is|these are|it['’]s)\h+(?:an?\h+)?(?:craft supplies|art materials|pretend food|photo props?|display models?)\h*(?:[.!?]|$)"#) {
            return true
        }
        if text.recipeContains(#"\b(?:(?:not|unsafe) (?:intended |safe )?for (?:human )?(?:consumption|ingestion|drinking)|(?<!\bi )(?<!\bwe )"# +
            stop + #" (?:this|these|the mixture|it)|not (?:a drink|edible|drinkable|to be consumed)|external use only|non[- ]?edible|no (?:beber|ingerir|apto para consumo))\b"#) {
            return true
        }
        if text.recipeContains(#"\b(?:apply|rub|spray|massage|applying|exfoliate|dab|spread)\b[^\n.!?]{0,48}\b(?:skin|face|body|hair|hands|fabric|clothes|scalp|lips|feet|arms|legs|countertops?|floors?|tiles?|rugs?|carpets?|upholstery|bedding|linens?)\b"#) {
            return true
        }
        // Require the mixture to be used for cleaning or bathing. A
        // separate reminder to rinse tools or an ice bath is normal.
        if text.recipeContains(#"\b(?:use|run|flush|pour|spray|apply|rub|scrub|soak) (?:it|this|that|the (?:mix(?:ture)?|solution|liquid)|over|through|onto|into)\b[^.!?;\n]{0,60}\bto (?:clean|descale|disinfect|degrease|polish|unclog|remove (?:stains?|scale|rust|residue|mou?ld))\b"#) ||
            text.recipeContains(#"\b(?:mix|stir|add|pour|dissolve|sprinkle)\b[^.!?;\n]{0,40}\b(?:into|to|in) (?:your |my |the |a )?(?:bath(?:tub|water)?|foot bath|laundry|washing machine)\b"#) {
            return true
        }
        if text.recipeContains(#"\b(?:descal(?:e|ing|er)|decalcif(?:y|ying)|backflush(?:ing)?|cleaning (?:cycle|solution|spray)|disinfectant|pour (?:it |the mixture )?down (?:the )?drain|unclog|clean (?:the |your )?(?:espresso machine|coffee (?:machine|maker)|kettle|grinder))\b"#)
            && text.recipeContains(#"\b(?:vinegar|baking soda|citric acid|cleanser|detergent|cleaning (?:cycle|solution)|bleach|descaler|soap)\b"#) {
            return true
        }
        let cleaner = text.recipeContains(#"\b(?:vinegar|baking soda|citric acid|cleanser|cleaner|detergent|bleach|soap|descaler|disinfectant)\b"#)
        if cleaner && text.recipeContains(#"\b(?:wash(?:ing)?|clean(?:er|ing)|descal(?:e|ing)|stain removal|scrub)\b"#) &&
            text.recipeContains(#"\b(?:discard|pour (?:it )?out|pour down|wipe|rinse|spray|scrub|cloth|sponge|cleaning cycle)\b"#) {
            return true
        }
        if text.recipeContains(#"\b(?:dip|brush|paint|spread|apply|spray|dab)\b[^.!?\n]{0,48}\b(?:canvas|paper|book pages?|wood|cotton pads?|furniture)\b"#) { return true }
        // Instructions to give a mixture to pets or plants describe a
        // different intended recipient. A pet in the scene is irrelevant.
        if text.recipeContains(#"\b(?:for (?:my |your |the )?(?:dogs?|puppies|pups?|cats?|kittens?|pets?|houseplants?|plants?)|(?:dog|puppy|cat|pet)['’]?s? (?:bowl|treats?|food)|(?:feed|water) (?:your |the )?(?:pets?|dog|cat|plants?)|(?:pour|spray|apply|mix) [^.!?\n]{0,35}\b(?:soil|houseplants?|garden bed)|plant (?:food|fertili[sz]er))\b"#) {
            return true
        }
        // A safety veto must work before and after layout recognition.
        // Check a labelled amount in either direction, even on a replay.
        let materialName = #"(?:soy wax|wax flakes|paraffin|lye|perfume|fragrance oil|rubbing alcohol|isopropyl alcohol|detergent|bleach|borax|glue|resin|acrylic paint|dish soap|shampoo|hydrogen peroxide|essential oil|shea butter)\b"#
        let quantity = #"(?:[\d.,/½¼¾⅓⅔⅛⅜⅝⅞]+\h*(?:mg|kg|g|ml|oz|grams?|ounces?|tsp|tbsp|drops?|cups?|pounds?))"#
        if text.recipeContains(#"\b(?:"# + quantity + #"|add|mix|melt|combine)\s+(?:of\s+)?"# + materialName) ||
            text.recipeContains(#"\b"# + materialName + #"\s*[:=·(–—-]?\s*"# + quantity + #"\b"#) {
            return true
        }
        // A passing mention of decor or packaging is insufficient.
        let object = text.recipeContains(#"\b(?:candles?|wax melts?|soap|cosmetics?|perfume|fragrance|diffuser|scrub|moisturi[sz]er|lotion|incense|air freshener|room spray|resin|slime|body butter|balm|bath bombs?|play ?dough)\b"#)
        let material = text.recipeContains(#"\b(?:wax|wicks?|lye|fragrance|essential oils?|pigment|mou?lds?|glue|resin|perfumer['’]s|beads?|paraffin|shea butter|detergent)\b"#)
        return object && material && text.recipeContains(#"\b(?:g|ml|oz|grams?|ounces?|tsp|tbsp|drops?|cups?|pounds?)\b"#)
    }

    static func fictionalVenue(_ text: String) -> Bool {
        text.asciiCafe.recipeContains(#"\b(?:(?:imaginary|fictional|invented|made[- ]up|fictitious|virtual) (?:cafes?|coffee shops?|places?|restaurants?|map|town)|(?:cafes?|coffee shops?|places?) (?:that )?(?:do not|does not|don['’]t|doesn['’]t|never) (?:actually |really )?exist)\b"#)
    }

    static func describesFiction(_ caption: String, _ evidence: [SocialEvidence]) -> Bool {
        fictionalVenue(caption) || (!evidence.isEmpty && fictionalVenue(
            evidence.prefix(SocialEvidence.blockLimit).map(\.text).joined(separator: "\n")))
    }

    static func labelledTitle(_ title: String?) -> String {
        guard let title, title.utf8.count <= 1_024 else { return "" }
        let line = title.recipeTrim
        if line.recipeContains(#"^(?:📍|cafe\s*:|coffee shop\s*:).{2,80}[|,·—–]\s*[\p{L}]"#) ||
            (line.recipeContains(#"^(?:drink|recipe)\s*:"#) && line.contains("\n")) {
            return line
        }
        return ""
    }

    /// Only exclude an exact title explicitly identified as something
    /// else. Its creator can visit other shops in the same post. Restrict
    /// the relationship to a single line and the keys to this reading.
    private static let work = #"(?:songs?|tracks?|albums?|music|soundtracks?|playlists?|novels?|books?|films?|movies?|videos?|games?|poems?|paintings?|photo series|podcasts?|characters?)"#
    private static let objectTitle: NSRegularExpression? = {
        let item = #"(?:candles?|scents?|fragrances?|perfumes?|soaps?|syrups?|coffee blends?|products?)"#
        let type = "(?:" + work + "|" + item + ")"
        let article = #"(?:(?:our|my|the|this|an?|his|her|their)\h+)?(?:(?:new|latest|scented|first|favorite|original|homemade|fictional|hand[- ]poured)\h+){0,2}"#
        let relation = #"\b(?:is|was)\h+(?:just\h+)?(?:(?:the\h+)?(?:name|title)\h+of\h+)?"# + article +
            type + #"(?:\h+(?:title|scent|fragrance))?(?=\h*(?:$|[.!,;:?]|\R|(?:by|about|on)\b))"#
        let called = #"\b"# + type + #"(?:\h+(?:name|title))?(?:\h*[:–—-]\h*|\h+(?:(?:i|we)\h+(?:read|wrote|made|watched|played)\h+)?(?:(?:is|was)\h+)?(?:named|called|titled|entitled)\h+|\h+(?:is|was|by)\h+|\h+(?=["“‘']))"#
        return try? NSRegularExpression(pattern: "(?i)(" + relation + ")|" + called)
    }()

    private static let objectName: (before: NSRegularExpression?, after: NSRegularExpression?) = {
        let word = #"\p{Lu}[\p{L}\p{M}\p{N}'’-]{0,30}"#
        let printed = word + #"(?:\h+(?:(?:of|&|and|the|de|la|del|le|y)\h+)?(?!I\b)"# + word + #"){0,5}"#
        let spoken = #"(?:\p{Ll}[\p{Ll}’'-]{0,18}\h+){0,4}(?:coffee|cafe|roasters|espresso)(?:\h+\p{Ll}[\p{Ll}’'-]{0,18}){0,3}"#
        let text = #"["“‘']?("# + printed + "|" + spoken + #")["”’']?"#
        return (try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}#@])"# + text + #"\h+$"#),
                try? NSRegularExpression(pattern: "^" + text + #"(?![\p{L}\p{N}])"#))
    }()

    // A separate credit sometimes becomes the final direction, or the
    // tail of one. Require a complete statement and a printed title.
    // Syrup, product and blend names may describe actual ingredients.
    private static let creditSuffix: NSRegularExpression? = {
        let type = #"(?i:(?:"# + work + #"|scents?|fragrances?|perfumes?))"#
        let article = #"(?i:(?:(?:the|this|my|our|his|her|their|a|an)\h+)?(?:new\h+)?)"#
        let word = #"\p{Lu}[\p{L}\p{M}’'-]{0,30}"#
        let name = #"["“‘']?"# + word + #"(?:\h+(?:(?:of|&|and|the)\h+)?"# + word + #"){0,5}["”’']?"#
        let intro = article + type + #"(?i:\h*[:–—]\h*|\h+(?:(?:is|was)\h+)?(?:named|called|titled|by)\h+)"# + name
        let outro = name + #"(?i:\h+(?:is|was)\h+(?:the\h+(?:name|title)\h+of\h+)?)"# + article + type
        return try? NSRegularExpression(pattern: #"(?:^|(?<=[.!?])\h+|\R)(?:"# + intro + "|" + outro + #")[.!?]?$"#)
    }()

    static func removingCredit(_ step: String) -> String? {
        guard let hit = creditSuffix?.firstMatch(in: step, range: NSRange(step.startIndex..., in: step)),
              let span = Range(hit.range, in: step) else { return step }
        // Ambiguous cooking or safety language stays visible.
        if String(step[span]).recipeContains(#"\b(?:do not|never|avoid|warning|allerg\w*|use|stir|add|heat|boil|cool|mix|pour|tsp|tbsp|ml|cups?|grams?|minutes?|seconds?)\b"#) { return step }
        let kept = String(step[..<span.lowerBound])
        return kept.isEmpty ? nil : kept
    }

    private static func objectNames(_ text: String) -> Set<String> {
        guard let objectTitle, let before = objectName.before, let after = objectName.after else { return [] }
        var names = Set<String>(), remaining = 96
        objectTitle.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            remaining -= 1
            guard remaining >= 0, names.count < 32, !Task.isCancelled, let match, let span = Range(match.range, in: text)
            else { stop.pointee = true; return }
            let leading = match.range(at: 1).location != NSNotFound
            let nearby = leading ? String(text[..<span.lowerBound].suffix(98)) : String(text[span.upperBound...].prefix(98))
            let label = leading ? before : after
            guard let hit = label.firstMatch(in: nearby, range: NSRange(nearby.startIndex..., in: nearby)),
                  let range = Range(hit.range(at: 1), in: nearby), nearby[range].utf8.count <= 96 else { return }
            names.insert(String(nearby[range]).placeWords)
        }
        return names
    }

    /// A post may advertise a nonfood product with the same name as
    /// a real recipe. Keep both the recipe and the need to check it.
    private static func productWithSameName(_ name: String, in text: String) -> Bool {
        let kind = #"(?:candles?|wax melts?|(?:body |hand )?(?:soaps?|lotions?)|perfumes?|fragrances?|scents?|diffusers?|room sprays?)"#
        let key = name.placeWords
        guard key.contains(" "), text.recipeContains(#"\b"# + kind + #"\b"#) else { return false }
        let ending = #"^ (?:(?:is|was) (?:a |an )?)?(?:scented )?"# + kind + #"(?: |$)"#
        let needle = " " + key + " "
        for line in text.split(whereSeparator: { $0.isNewline || ".!?;".contains($0) }) {
            let words = " " + String(line).placeWords + " "
            guard let found = words.range(of: needle, options: .backwards) else { continue }
            if (" " + words[found.upperBound...].prefix(56)).recipeContains(ending) { return true }
        }
        return false
    }

    private static let qualification = #"^(?:if|unless|until|when|while|except|without|before|only|for|just kidding|instead|because)\b"#

    // Use the same serving boundaries for an explicit title, a relative
    // reference and an entire-post withdrawal. A compact card or a
    // measured instruction can be the first serving of a longer menu.
    private static func noticeRows(_ text: String) -> [String]? {
        let rows = text.recipeReplacing(#"(?<=[.!?])\h+|[•*;]|:\h*(?=\p{N})|\h[-–—]\h+"#, with: "\n")
            .split(maxSplits: SocialEvidence.blockLimit, whereSeparator: \.isNewline)
        guard rows.count <= SocialEvidence.blockLimit, rows.allSatisfy({ $0.utf8.count <= 900 }) else { return nil }
        return rows.map { String($0).recipeTrim }
    }

    private static func measuredRow(_ row: String) -> Bool {
        if SocialRecipeDrafts.beginsMeasurement(row) { return true }
        guard let start = row.firstIndex(where: \.isNumber), SocialRecipeDrafts.isInstruction(row),
              let dose = SocialRecipeDrafts.listedAmount(String(row[start...])) else { return false }
        return dose.amount != nil && !dose.unit.isEmpty && !dose.isMeasuredVessel
    }

    /// A notice cannot invent a serving. Resolve its subject against measured
    /// headings from the same read. Keep an error about quantities separate
    /// from an instruction not to make the drink at all.
    private struct RecipeNotices {
        var withdrawn = Set<String>()
        var disputed = Set<String>()

        private static let doses = #"(?:amounts?|measurements?|quantit(?:y|ies)|doses?|ratios?|proportions?|units?|numbers)"#
        private static let verdict = #"(?:wrong|incorrect|inaccurate|unreliable|(?:way )?off|not (?:right|correct|accurate))"#
        private static let invalid = #"^(.+?)\h+(?:(?:is|are|was|were)\h+"# + verdict +
            #"|(?:does not|doesn['’]?t|did not|didn['’]?t)\h+work)$"#
        private static let action = #"^(?:(?:please )?(?:ignore|disregard|discard|stop (?:making|following|using)|(?:do not|don['’]?t|never) (?:make|try(?: making)?|use|follow|prepare|recreate|rely on|trust))|"# +
            #"(?:i|we)(?:['’]ve| have)? (?:(?:decided to )?(?:withdraw|withdrew|withdrawn|retract(?:ed)?|take back)|no longer recommend (?:making|following))|"# +
            #"(?:i(?: am|['’]m)|we(?: are|['’]re)) (?:withdrawing|retracting|taking back))\h+(.+?)"# +
            #"(?:\h+because (?:the )?(?:amounts|measurements|ratios|proportions|recipe|it) (?:are|were|is|was) "# + verdict + #")?$"#
        private static let error = #"^(?:i|we)(?:['’]ve| have)? (?:(?:got|wrote|listed|posted) (.+?)(?: down)? wrong|"# +
            #"(?:miscalculated|made a mistake (?:in|with)|posted the wrong) (.+))$"#
        private static let unitError = #"^(?:i|we)(?:['’]ve| have)? (?:accidentally )?(?:mixed up|confused|got) "# +
            #"(?:the |my |our )?("# + doses + #")(?: mixed up| confused| when (?:i|we) (?:wrote|posted|shared) (?:this|the) recipe)?$"#
        private static let scalingError = #"^(?:i|we)(?:['’]ve| have)? (?:accidentally|mistakenly) "# +
            #"(?:doubled|halved|tripled|swapped|reversed) (?:all (?:of )?)?(.+)$"#

        private static func claim(_ line: String) -> (subject: String, withdrawal: Bool)? {
            guard line.recipeContains(marker) else { return nil }
            var text = line.recipeReplacing(#"(?i)^(?:(?:update|correction|edit|warning|important)\h*[:—–-]|for (?:your|our|everyone['’]s) safety,)\h*|[.!;]+$"#, with: "")
            // A self-contained imperative after a preamble still has
            // a subject. Do not lift it out of a condition or quotation.
            if !text.recipeContains(#"[\u0022“”:]|\b(?:if|unless|until|except|only|when|said|says?|asked|never)\b"#),
               let request = text.recipeGroups(#",\h+(?:but )?(please (?:ignore|disregard|don['’]?t|do not) .+)$"#).first {
                text = request
            }
            if let message = text.recipeGroups(#"^for (?:anyone|everyone|those) (?:making|trying|following) (?:this|the recipe),\h+(.+)$"#).first {
                text = message
            }
            let serving = #"(?:drink|recipe|drink recipe)"#
            let rejected = #"(?:withdrawn|retracted|recalled|cancelled|canceled|posted (?:in error|by mistake))"#
            if text.recipeContains("^" + serving + " " + rejected + "$") ||
                text.recipeContains(#"^(?:this (?:is not|isn['’]?t)|it is not) (?:an? )?(?:real |actual |working )?"# + serving + "$") {
                return ("recipe", true)
            }
            if let item = text.recipeGroups(action).first ??
                text.recipeGroups(#"^(.+?)\h+(?:is|was|has been)\h+(?:"# + rejected +
                    #"|(?:unsafe|not safe|dangerous|unusable)(?: to (?:make|use|drink|consume))?)$"#).first {
                return (item, true)
            }
            // Separate an explicit retraction of the whole dish from
            // an assertion about an amount. Neither supplies a new dose.
            if let item = text.recipeGroups(#"^(?:i|we)(?:['’]ve| have)? (?:(?:need|have) to take (.+?) back|pulled (.+?)(?: after (?:posting|filming))?)$"#).first(where: { !$0.isEmpty }) ??
                text.recipeGroups(#"^(?:i['’]m|i am|we['’]re|we are) asking (?:you|everyone) to stop (?:using|following|making) (.+)$"#).first ??
                text.recipeGroups(#"^(?:i|we) (?:can['’]?t|cannot|do not|don['’]?t) recommend (?:making|following|using) (.+?) (?:anymore|any longer)$"#).first {
                return (item, true)
            }
            if let item = text.recipeGroups(scalingError).first, item.recipeContains(#"\b"# + doses + #"\b"#) {
                return (item, false)
            }
            if let item = text.recipeGroups(unitError).first, text.recipeContains(#"\b(?:mixed up|confused)\b"#) {
                return (item, false)
            }
            if let item = text.recipeGroups(invalid).first ??
                text.recipeGroups(error).first(where: { !$0.isEmpty }) ??
                text.recipeGroups(#"^there(?:['’]s| is| was) (?:a mistake|an error|a typo) (?:in|with) (.+)$"#).first ??
                text.recipeGroups(#"^(.+?) (?:has|had) (?:the )?wrong "# + doses + "$").first {
                return (item, false)
            }
            return nil
        }

        private static func title(_ subject: String, in titles: [String], preceding: Int,
                                  ordered: Bool) -> String? {
            let key = subject.recipeReplacing(#"(?i)^(?:the|this|my|our|these|those)\h+(?:(?:whole|entire)\h+)?"#, with: "")
            let serving = #"(?:drink(?: recipe)?|recipe(?: card)?)"#
            if ordered, key.recipeContains("^(?:" + serving + "|" + doses +
                #")(?: (?:as (?:posted|written)|shown here|i (?:posted|gave(?: you)?)(?: for this (?:drink|recipe))?|(?:(?:shown|listed|printed|written|displayed) )?(?:in|on) (?:(?:the|this|my|our) )?(?:screen|recipe|video|post|reel|card|caption)))?$"#) {
                return titles.count == 1 ? titles.first : nil
            }
            let prefix = "^(?:" + doses + #"|recipe) (?:in|for) (?:the )?"#
            let qualifier = #"^for (?:the )?(.+?),? (?:the |our |my )?"# + doses + "$"
            let name = key.recipeGroups(qualifier).first ??
                key.recipeReplacing("(?i)" + prefix, with: "").recipeReplacing("(?i) " + doses + "$", with: "")
            let label = name.placeWords
            if let exact = titles.first(where: { $0 == label || $0 + " recipe" == label }) { return exact }
            // The first read may contain just the last line of a card
            // title. Carry an explicit full name for an exact check after
            // recovery. Never use the suffix alone to withdraw a serving.
            let named = name.recipeReplacing(#"(?i) recipe$"#, with: "")
            if titles.contains(where: { named.placeWords.hasSuffix(" " + $0) }),
               let full = SocialRecipeDrafts.separateServingTitle(named) { return full.placeWords }
            // Bare numbers and ordinals are not references to a recipe.
            guard ordered else { return nil }
            if titles.count == 1 && ["recipe above", "drink above"].contains(label) { return titles.first }
            if ["previous recipe", "previous drink", "recipe above", "drink above"].contains(label) {
                return preceding > 0 ? titles[preceding - 1] : nil
            }
            guard titles.count > 1 else { return nil }
            let index = label.recipeGroups(#"^(?:(\w+) (?:recipe|drink)|(?:recipe|drink) (?:number )?(\w+))$"#)
            guard let word = index.first(where: { !$0.isEmpty }) else { return nil }
            if word == "last" { return titles.last }
            let ordinal = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth"]
            let number = ["one", "two", "three", "four", "five", "six", "seven", "eight"]
            return titles.indices.first { ordinal[$0] == word || number[$0] == word || String($0 + 1) == word }
                .map { titles[$0] }
        }

        // An imperative can itself be read as the displayed name.
        // Strip it only to compare with an existing exact withdrawal.
        static func directiveSubject(_ title: String) -> String? {
            guard title.count <= 96, let reference = title.recipeGroups(action).first else { return nil }
            return reference.recipeReplacing(#"(?i)^(?:the|my|our)\h+| recipe$"#, with: "").placeWords
        }

        /// A separate statement may have been appended to the last
        /// method in a caption. Move only a whole, named equipment
        /// requirement. A temperature, allergy or other condition stays
        /// in its original words. Never match a command to discard food.
        static func separateNotes(in part: inout RecipePart) {
            guard part.steps.count <= 32, part.steps.contains(where: { $0.localizedCaseInsensitiveContains("recipe") }) else {
                return
            }
            var tools = part.tools ?? []
            let name = part.name.placeWords
            part.steps.removeAll { step in
                guard step.count <= 192, step.recipeContains(#"\brecipe\b"#), !step.contains("?") else { return false }
                let request = #"^(?:please )?(?:do not|don['’]?t|never) (?:use|make|try|follow|prepare) (?:the |my |our )?"#
                let equipment = request + #"(.+?) recipe without (?:a |an |the )?("# + SocialRecipeDrafts.tool + #")[.!]?$"#
                let fields = step.recipeGroups(equipment)
                if fields.count == 2, fields[0].placeWords == name, tools.count < 8 {
                    if !tools.contains(where: { $0.placeWords == fields[1].placeWords }) { tools.append(fields[1]) }
                    return true
                }
                guard let note = claim(step), note.withdrawal, note.subject.recipeContains(#"\brecipe$"#),
                      let other = named(note.subject), other != name else { return false }
                return true
            }
            if !tools.isEmpty { part.tools = tools }
        }

        static func heading(_ row: String, collection: String? = nil) -> String? {
            let label = SocialRecipeDrafts.explicitTitle(row) ?? row.socialTitleText
            if collection != nil || label.recipeContains(SocialRecipeDrafts.preparationType + "$") ||
                label.recipeContains(#"\bmix$"#) {
                if let title = SocialPhotoRecipes.cardTitle(label, kind: collection) { return title.placeWords }
            }
            return SocialRecipeDrafts.separateServingTitle(row)?.placeWords
        }

        /// The post may have lost a long description, or the measured
        /// card may be in a previous preview. A full title can still
        /// withdraw only that exact name. Never assign a number or a
        /// pronoun when we could not establish the original order.
        private static func named(_ subject: String) -> String? {
            let title = subject.recipeReplacing(#"(?i)^(?:the|this|my|our)\h+| recipe$"#, with: "")
            guard title.split(separator: " ").count >= 2, !title.recipeContains(
                #"\b(?:this|previous|next|above|earlier|another|below|first|second|third|last|instead|only)\b"#)
            else { return nil }
            return heading(title)
        }

        private static let marker = #"\b(?:withdraw\w*|withdrew|retract\w*|cancel\w*|pulled|recalled|stop|error|ignore|disregard|discard|never|not|isn['’]?t|don['’]?t|take|taking|wrong|incorrect|inaccurate|unreliable|off|work|mistake|miscalculated|recommend|unsafe|dangerous|unusable|typo|mixed up|confused|accidentally|mistakenly)\b"#

        private static func qualified(_ following: String) -> Bool {
            following.recipeContains(qualification) || following.recipeContains(#"^(?:use|follow|try|make|new)\b"#)
        }

        /// The title and doses can all be legible even though an
        /// independent sentence calls the preparation into question.
        /// Insufficient evidence to remove a card can still make an
        /// unattended save inappropriate. Never join a topic in one
        /// observation to a negative word in another.
        static func needsContextReview(_ text: String) -> Bool {
            let concern = #"\b(?:failed|failure|invalid|fictional|fake|false|bogus|prank|joke|mistakes?|typos?|errors?|wrong|unreliable|unusable|unsafe|dangerous|withdraw\w*|retract\w*|cancel\w*|messed up|mixed up|no longer|not (?:safe|reliable|valid|accurate|real)|(?:might|may|way|all)(?: be)? off)\b"#
            let refusal = #"\b(?:no (?:actual |working |real )?recipe|none of (?:the |these |those )?"# +
                doses + #"|(?:removed?|deleted?|take down|took down|pull(?:ed)?) (?:my|our|this|the) (?:drink )?recipe)\b"#
            let directive = #"\b(?:don['’]?t|do not|never|stop|shouldn['’]?t|wouldn['’]?t|mustn['’]?t) (?:try|copy|serve|make|recreate|follow|trust|repeat|use)\b"#
            guard text.recipeContains(concern + "|" + directive + "|" + refusal) else { return false }
            let subject = #"\b(?:recipes?|ingredients?|instructions?|steps?|method|batch|serving|math|"# + doses + #")\b"#
            let referent = #"\b(?:this|that|these|those|it|what|drink|above|below|here|on screen|at home)\b"#
            for line in text.split(whereSeparator: { $0.isNewline || ".!;".contains($0) }) {
                guard !Task.isCancelled else { return true }
                let words = String(line).recipeTrim
                guard words.utf8.count <= 900, !words.contains("?"),
                      !words.recipeContains(#"\b(?:if|unless|until|without|except|previous|yesterday|not wrong|not incorrect|no mistake|can['’]?t go wrong)\b"#)
                else { continue }
                if words.recipeContains(refusal) { return true }
                let topic = words.recipeContains(subject)
                if words.recipeContains(directive), topic || words.recipeContains(referent) { return true }
                if words.recipeContains(concern), topic ||
                    (words.recipeContains(#"\b"# + correctionUnit) && words.recipeContains(#"\b(?:swapped|switched|mixed up|confused)\b"#)) {
                    return true
                }
            }
            return false
        }

        private static let cue = try? NSRegularExpression(pattern: marker, options: [.caseInsensitive])

        private mutating func keepNamedWithdrawals(_ text: String) {
            guard let cue = Self.cue else { return }
            // Scan once even if an oversized track contains thousands of
            // short rows. Consider each candidate line at most once. Its
            // neighbors can disqualify a claim, never complete it.
            let raw = text as NSString
            let visible = CharacterSet.whitespacesAndNewlines.inverted
            var end = 0, checked = 0
            var names = Set<String>()
            cue.enumerateMatches(in: text, range: NSRange(location: 0, length: raw.length)) { hit, _, stop in
                guard !Task.isCancelled, checked < 24 else { stop.pointee = true; return }
                guard let hit, hit.range.location >= end else { return }
                let span = raw.lineRange(for: hit.range)
                end = NSMaxRange(span)
                guard span.length <= 482 else { return }
                let row = raw.substring(with: span).recipeTrim
                guard row.utf8.count <= 480, row.contains(" "), !row.contains("?") else { return }
                checked += 1
                guard let claim = Self.claim(row), claim.withdrawal, let name = Self.named(claim.subject) else { return }
                let before = raw.rangeOfCharacter(from: visible, options: .backwards, range: NSRange(location: 0, length: span.location))
                if before.location != NSNotFound, raw.substring(with: before) == ":" { return }
                let after = raw.rangeOfCharacter(from: visible, range: NSRange(location: end, length: raw.length - end))
                if after.location != NSNotFound {
                    let next = NSRange(location: after.location, length: min(192, raw.length - after.location))
                    if Self.qualified(raw.substring(with: next)) { return }
                }
                names.insert(name)
            }
            withdrawn.formUnion(names)
        }

        init(_ text: String, caption: String, evidence: [SocialEvidence]) {
            guard text.recipeContains(Self.marker) else { return }
            guard text.utf8.count <= RecipeReader.limit else { keepNamedWithdrawals(text); return }
            let sequence = evidence.filter { !$0.isSupportingDetail }
            let extra = evidence.filter(\.isSupportingDetail)
            let main = extra.isEmpty ? text : ([caption] + sequence.map(\.text)).joined(separator: "\n")
            guard let orderedRows = noticeRows(main),
                  let labels = noticeRows(extra.map(\.text).joined(separator: "\n")),
                  orderedRows.count + labels.count <= SocialEvidence.blockLimit else {
                keepNamedWithdrawals(text)
                return
            }
            let collection = SocialPhotoRecipes.collectionKind(caption, cover: sequence.first?.text ?? "")
            let rows = orderedRows + labels
            var titles = [String](), heading: String?
            var ordered = true
            var claims = [(subject: String, withdrawal: Bool, preceding: Int)]()
            for (i, row) in rows.enumerated() {
                guard !Task.isCancelled else { return }
                guard titles.count <= 8, claims.count <= 24 else { keepNamedWithdrawals(text); return }
                let primary = i < orderedRows.count
                if primary && measuredRow(row) {
                    guard let heading else { ordered = false; continue }
                    if !titles.contains(heading) { titles.append(heading) }
                    continue
                }
                if row.count <= 192, !row.contains("?"), let claim = Self.claim(row) {
                    guard i == 0 || !rows[i - 1].hasSuffix(":") else { continue }
                    let next = i + 1 < rows.count ? rows[i + 1] : ""
                    guard !Self.qualified(next) else { continue }
                    var subject = claim.subject
                    // An unspecific pronoun requires a separate explicit
                    // explanation. It might otherwise refer to a single step.
                    if subject.placeWords == "this one",
                       next.recipeContains(#"^(?:the|this) recipe (?:was|is) (?:a mistake|unsafe|wrong|incorrect)[.!]?$"#) {
                        subject = "recipe"
                    }
                    claims.append((subject, claim.withdrawal, titles.count))
                } else if primary, row.count <= 88, let name = Self.heading(row, collection: collection) {
                    heading = name
                } else if primary, row.recipeContains(#"^(?:recipe|drink)\h*:\h*\S"#) {
                    // An unknown heading breaks numbering. Exact names
                    // can still resolve elsewhere in the post.
                    heading = nil
                    ordered = false
                }
            }
            guard titles.count <= 8 else { keepNamedWithdrawals(text); return }
            for claim in claims {
                let reference = Self.title(claim.subject, in: titles, preceding: claim.preceding, ordered: ordered)
                guard let name = reference ?? (claim.withdrawal ? Self.named(claim.subject) : nil) else { continue }
                if claim.withdrawal && !claim.subject.recipeContains(#"\b"# + Self.doses + #"\b"#) {
                    withdrawn.insert(name)
                    // A wrapped card can be bound before the full title
                    // is recovered. Require the adjacent printed words,
                    // a measured next row and just one possible heading.
                    if titles.count == 1, let suffix = titles.first, name != suffix {
                        func sameCard(_ text: String) -> Bool {
                            let card = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                            return card.indices.contains { i in
                                i > 0 && i + 1 < card.count && String(card[i]).placeWords == suffix &&
                                    (String(card[i - 1]) + " " + String(card[i])).placeWords == name &&
                                    SocialRecipeDrafts.beginsMeasurement(String(card[i + 1]).recipeTrim)
                            }
                        }
                        if sameCard(caption) || evidence.contains(where: { $0.kind != .speech && sameCard($0.text) }) {
                            withdrawn.insert(suffix)
                        }
                    }
                } else { disputed.insert(name) }
            }
        }
    }

    // The author must withdraw the recipe itself. Keep the statement in
    // one observation and require a complete object, never a dose or step.
    private static let recipeWithdrawal: NSRegularExpression? = {
        let target = #"(?:(?:this|the)\h+(?:(?:whole|entire)\h+)?recipe(?:\h+in\h+this\h+(?:post|video))?)"#
        let instruction = #"(?:please\h+)?(?:ignore|disregard|discard|(?:do\h+not|don['’]?t|never)\h+(?:make|try|use|follow|prepare|recreate))"#
        let author = #"(?:(?:i|we)\h+(?:withdr(?:aw|ew)|retract(?:ed)?|take back)|(?:i(?:['’]m| am)|we(?:['’]re| are))\h+(?:withdrawing|retracting|taking back)|(?:i|we)(?:['’]ve| have)\h+(?:withdrawn|retracted))"#
        let notice = "(?:(?:" + instruction + "|" + author + #")\h+"# + target +
            "|" + target + #"\h+(?:is|was|has been)\h+(?:withdrawn|retracted))"#
        let start = #"(?:^|[.!;]\h+)\h{0,12}(?:(?:update|edit|correction|warning|important)\h*[:—–-]\h*)?"#
        let reason = #"(?:\h*(?:[,;.!–—-]|\bbecause\b)\h*(?:(?:it|this|the recipe)(?:['’]s| is| was| turned out) (?:wrong|incorrect)|"# +
            #"it (?:doesn['’]t work|didn['’]t work|never worked)|the (?:proportions|amounts) (?:are|were) (?:wrong|incorrect)|"# +
            #"not (?:just|only) (?:the )?(?:[\p{L}-]{2,32} ){0,2}[\p{L}-]{2,32}))?"#
        return try? NSRegularExpression(pattern: start + notice + reason + #"[.!]{0,3}\h*$"#,
                                        options: [.caseInsensitive, .anchorsMatchLines])
    }()

    /// A standalone notice or a post with competing servings cannot
    /// tell us which drink the author is withdrawing.
    /// Use only transient evidence from this read, never the saved draft.
    private static func withdrawnRecipeTitle(_ text: String) -> String? {
        guard text.utf8.count <= RecipeReader.limit, text.localizedCaseInsensitiveContains("recipe"), let recipeWithdrawal,
              let match = recipeWithdrawal.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let span = Range(match.range, in: text),
              !text.recipeContains(#"\b(?:recipes|(?:first|second|other|another|next|previous|old|new|corrected|updated|replacement|different)\h+(?:recipe|drink|version))\b"#)
        else { return nil }
        // A quote, condition or replacement can continue on the next
        // printed row or speech cue. A neighboring cue can only veto.
        let before = String(text[..<span.lowerBound].suffix(40)).recipeTrim
        let after = String(text[span.upperBound...].prefix(192)).recipeTrim
        guard !before.hasSuffix(":"), !after.recipeContains(
            #"^(?:if|unless|until|when|while|except|without|before|only|for|just kidding|use|follow|try|make|new|instead)\b"#)
        else { return nil }
        guard let rows = noticeRows(text) else { return nil }
        var title: String?
        var measured = false
        for row in rows {
            guard !Task.isCancelled else { return nil }
            if measuredRow(row) { measured = true; continue }
            guard row.count <= 88, let name = RecipeNotices.heading(row) else {
                if row.recipeContains(#"^(?:drink|recipe)\h*:\h*\S"#) { return nil }
                continue
            }
            if let title, title != name.placeWords { return nil }
            title = name.placeWords
        }
        return measured ? title : nil
    }

    /// An explicit contradiction is different from a network error or an
    /// unreadable frame. Keep only the verdict until the current read ends.
    struct Rejections: Sendable {
        var recipes = false
        var cafes = false
        // Transient disagreement about the one returned shop's city.
        // Never veto its name or a separately extracted recipe.
        var conflictingLocation = false
        // This is still a location veto. A hard refusal from any channel
        // takes precedence. Never store this distinction on a ticket.
        var possibleAddressReference = false
        var objects = Set<String>()
        var drinkTitles = Set<String>()
        // Only pending requests need to recognize a sender-only title
        // after relaunch. Scope comparisons to the request UUID. Aliases
        // can carry independent checks without retaining the actual words.
        typealias TitleChecks = [UUID: Set<Data>]
        var titleChecks: TitleChecks = [:]
        var hasTitles: Bool { !objects.isEmpty || !drinkTitles.isEmpty || !titleChecks.isEmpty }
        var isEmpty: Bool { !recipes && !cafes && !conflictingLocation && !hasTitles }

        private func digest(_ title: String, for request: UUID) -> Data {
            let key = request.uuidString + title.precomposedStringWithCanonicalMapping
            return Data(SHA256.hash(data: Data(key.utf8)))
        }

        // Existing place checks use only normalized words. A drink and
        // a cafe with the same name must never exclude each other.
        private func drinkKey(_ title: String) -> String { "drink:" + title }

        func pendingTitles(for request: UUID) -> TitleChecks? {
            var checks = titleChecks
            if !objects.isEmpty || !drinkTitles.isEmpty {
                let names = objects.union(drinkTitles.map(drinkKey))
                checks[request, default: []].formUnion(names.map { digest($0, for: request) })
            }
            return checks.isEmpty ? nil : checks
        }

        mutating func useTitles(from other: Self) {
            objects = other.objects
            drinkTitles = other.drinkTitles
            titleChecks = other.titleChecks
        }

        private func hasCheck(_ key: String) -> Bool {
            titleChecks.contains { request, checks in checks.contains(digest(key, for: request)) }
        }

        func excludesDrink(_ name: String) -> Bool {
            if recipes { return true }
            guard !drinkTitles.isEmpty || !titleChecks.isEmpty else { return false }
            let label = name.placeWords
            if drinkTitles.contains(label) || hasCheck(drinkKey(label)) { return true }
            guard let item = RecipeNotices.directiveSubject(name) else { return false }
            return drinkTitles.contains(item) || hasCheck(drinkKey(item))
        }

        func excludes(_ name: String) -> Bool {
            if cafes { return true }
            guard hasTitles else { return false }
            // A heading or list number can still be attached to the title.
            let label = name.replacingOccurrences(of: #"^\d{1,2}[.)]\h+"#, with: "", options: .regularExpression)
            func matches(_ key: String) -> Bool {
                objects.contains(key) || hasCheck(key)
            }
            return matches(label.placeWords) || SocialReader.objectNames(label).contains(where: matches)
        }

        func including(_ other: Self) -> Self {
            .init(recipes: recipes || other.recipes, cafes: cafes || other.cafes,
                  conflictingLocation: conflictingLocation || other.conflictingLocation,
                  possibleAddressReference: (cafes || other.cafes) &&
                    (!cafes || possibleAddressReference) && (!other.cafes || other.possibleAddressReference),
                  objects: objects.union(other.objects), drinkTitles: drinkTitles.union(other.drinkTitles),
                  titleChecks: titleChecks.merging(other.titleChecks) { $0.union($1) })
        }

        func affects(_ recipe: RecipeImport) -> Bool {
            excludesDrink(recipe.drink.name) || recipe.components.contains { excludesDrink($0.name) }
        }

        /// Keep a measured serving, but remove the instructions for
        /// a withdrawn batch and all links to it. Do not transfer the
        /// serving quantity to a different component or invent a substitute.
        @discardableResult
        func unlinkWithdrawnParts(in result: inout SocialFindings) -> Set<UUID> {
            guard hasTitles && !recipes else { return [] }
            var changed = Set<UUID>()
            for index in result.recipes.indices {
                var recipe = result.recipes[index]
                let removed = recipe.components.filter { excludesDrink($0.name) }
                guard !removed.isEmpty else { continue }
                func detach(_ part: inout RecipePart) {
                    // RecipeReader.link supplies a bare name when a batch
                    // has no serving. Keep a dose, an existing item or a
                    // separate direction to use the ingredient.
                    let directions = " " + part.steps.joined(separator: " ").placeWords + " "
                    part.items.removeAll { item in
                        guard item.amount == nil, item.unit.isEmpty, item.savedVersionID == nil,
                              let id = item.componentID, removed.contains(where: { $0.id == id && $0.name == item.name })
                        else { return false }
                        return !directions.contains(" " + item.name.placeWords + " ")
                    }
                    for i in part.items.indices {
                        if let id = part.items[i].componentID, removed.contains(where: { $0.id == id }) {
                            part.items[i].componentID = nil
                            part.items[i].savedVersionID = nil
                        }
                    }
                }
                recipe.components.removeAll { excludesDrink($0.name) }
                detach(&recipe.drink)
                for part in recipe.components.indices { detach(&recipe.components[part]) }
                recipe.warn("The creator withdrew a component recipe. Check the ingredients before saving.")
                result.recipes[index] = recipe
                changed.insert(recipe.id)
            }
            if !changed.isEmpty {
                result.captionRecipe = nil
                result.draftSource = nil
                result.earlierCardItems = nil
            }
            return changed
        }

        func apply(to result: inout SocialFindings) {
            result.cafes.removeAll { excludes($0.name) }
            let count = result.recipes.count
            result.recipes.removeAll { excludesDrink($0.drink.name) }
            unlinkWithdrawnParts(in: &result)
            if recipes || result.recipes.count != count {
                result.captionRecipe = nil
                result.draftSource = nil
                result.earlierCardItems = nil
            }
        }
    }

    /// A direct statement about the whole place or visit can withdraw a
    /// suggestion. Require a complete clause, including its object, on
    /// one line so a question, quote or correction of one detail cannot.
    private static let withdrawnVisit: NSRegularExpression? = {
        let cafe = #"(?:caf(?:e\u0301?|\u00e9)|coffee shop|coffeehouse)"#
        let shop = "(?:" + cafe + "|shop|venue|business|place)"
        // Even on a tour, only withdraw a complete proposed title.
        let name = #"["“‘']?([\p{L}\p{N}][\p{L}\p{M}\p{N} &’'–-]{0,72}?)["”’']?"#
        let target = "(?:(?:this|that|the) " + shop + "|" + name + ")"
        let negative = #"(?:is not|was not|isn['’]t|wasn['’]t)"#
        let invented = target + " (?:" + negative + " (?:real|a real business)|never existed|(?:is|was) (?:entirely )?(?:fake|fictional|made[- ]up))"
        let unreal = "(?:(?:this|that|it) " + negative + #"|(?:that|it)['’]s not) (?:(?:a real|an actual) "# + shop + "|a " + cafe + ")"
        let fake = #"(?:(?:this|that|it) (?:is|was)|(?:that|it)['’]s) a fake "# + shop
        let deniedBusiness = negative + #" (?:a(?: real)?|an actual) "# + shop
        let counter = #"(?:coffee|espresso) (?:bar|corner|station|setup)"#
        let setup = "(?:(?:own )?home (?:" + cafe + "|" + counter + ")|" + counter + " at home)"
        let homeBar = "(?:is|was) (?:(?:just|only) )?(?:a name for )?(?:my|our) " + setup + "(?:, not a business)?"
        let personal = name + " (?:" + deniedBusiness + "|(?:is|was) a (?:fake|pretend) " + shop + "|" + homeBar + ")"
        let none = "there (?:is|was) no (?:real|such) " + shop + "|no such " + shop + " exists"
        let made = "(?:i|we) (?:(?:invented|made up) " + target + "|made " + target + " up)"
        let denied = #"(?:i|we) (?:never (?:actually )?(?:visited|went to|stopped at)|(?:did not|didn['’]t) (?:actually )?(?:visit|go to|stop at)) "#
        let absent = #"(?:we (?:were (?:never|not)|weren['’]t)|i (?:was (?:never|not)|wasn['’]t)) at "#
        let remove = "(?:please )?(?:(?:ignore|disregard|scratch) " + target + "(?: recommendation| suggestion)?|remove " +
            target + " from the list|leave " + target + " off the list)"
        let retract = #"(?:(?:i|we) (?:take back|withdr(?:aw|ew)|retract(?:ed)?)|(?:i['’]m|we['’]re) retracting) (?:my|our|the) "# +
            "(?:" + shop + " (?:recommendation|suggestion)|recommendation for " + target + ")"
        let forms = [invented, unreal, fake, none, made, denied + target, absent + target, remove, retract, personal].joined(separator: "|")
        // A bare contrast can describe a menu or a preference. A
        // correction marker plus a complete disavowal can exclude
        // only the title it names, under the same scoped checks below.
        let marker = #"(?:correction|update|edit)\h*[:–—-]\h*"#
        let corrected = marker + "(?:not|(?:it|that|this) " + negative + ") " + name
        // A corrected identity can name both places. Keep the denied
        // title separate from the replacement and its optional locality.
        let subject = #"(?:(?:it|that|this) (?:is|was)|the (?:name|cafe) is)"#
        let movement = #"(?:visited|stopped at|went to)"#
        let arrived = "(?:(?:i|we) (?:actually )?" + movement + "|i was at|we were at)"
        let intro = "(?:(?:" + marker + ")?(?:" + arrived + "|(?:i|we) meant) |" + marker + "(?:" + subject + " )?)"
        func venue(_ role: String) -> String {
            "(?<" + role + ">" + name + ")(?: in (?<" + role + #"Town>[\p{L}][\p{L} .’'-]{1,58}?))?"#
        }
        let forward = intro + venue("new") + "(?:,? not | instead of | rather than )" + venue("old")
        let denial = "(?:not|(?:it|that|this) " + negative + ") "
        let reverse = marker + denial + venue("before") + ", (?:but |" + subject + " )" + venue("after")
        let rename = marker + venue("error") + " (?:should (?:read|say|be)|was supposed to be) " + venue("correct")
        // A denied visit can be followed by a second independent clause
        // or a coordinated verb with the same subject.
        let declined = "(?:" + denied + "|" + absent + "|(?:i|we) (?:skipped|(?:accidentally|mistakenly) tagged) |(?:it|that) " + negative + " )"
        let join = "(?:(?:, (?:but )?| [–—-] )(?:" + arrived + "|" + subject + ") |,? (?:but|and) (?:actually )?" + movement + " )"
        let contrast = "(?:" + marker + ")?" + declined + venue("missed") + join + venue("went") + "(?: instead)?"
        let identity = "(?:it|that) " + negative + " " + venue("incorrect") + "[.!] " + arrived + " " + venue("actual")
        let tagError = "(?:the (?:location |place )?tag for (?<badTag>" + name + ") (?:is|was) (?:wrong|incorrect)|" +
            "(?:i|we) tagged (?<tagged>" + name + ") by (?:mistake|accident)|(?:i|we) (?:accidentally|mistakenly) tagged (?<mistake>" + name + "))"
        // Keep complete denials effective independently of the next sentence.
        let standalone = "(?:" + marker + ")?(?:" + forms + ")"
        // A single denial can start with a pronoun. Consume that clause
        // before considering any of its words as a replacement title.
        let notice = "(?:" + [corrected, reverse, contrast, identity, standalone, forward, rename, tagError].joined(separator: "|") + ")"
        return try? NSRegularExpression(pattern: #"(?:^\h*|[.!;]\h+)"# + notice +
            #"(?=\h*(?:[.!](?:\h|$)|$))"#, options: [.caseInsensitive, .anchorsMatchLines])
    }()

    private static let supportingVisit = try? NSRegularExpression(
        pattern: #"(?:^\h*|[.!;]\h+)(?:(?:i|we) (?:actually )?(?:visited|went to|stopped at)|we were at|i was at) "# +
            #"([\p{L}\p{N}][\p{L}\p{M}\p{N} &’'–-]{0,72}?)(?: in ([\p{L}][\p{L} ’'-]{1,58}?))?(?=\h*(?:[.!](?:\h|$)|$))"#,
        options: [.caseInsensitive, .anchorsMatchLines])

    /// Exclude explicit titles individually. Only a clearly singular
    /// visit can be withdrawn without naming its subject.
    private static func withdrawnVisitName(_ text: String, tag: String?, excluded: inout Set<String>) -> String? {
        guard text.utf8.count <= 8192, let withdrawnVisit else { return nil }
        func complete(_ span: Range<String.Index>) -> Bool {
            !String(text[..<span.lowerBound].suffix(40)).recipeTrim.hasSuffix(":") &&
                !String(text[span.upperBound...].prefix(80)).recipeTrim.recipeContains(
                    #"^[.!]?\s*(?:if|unless|until|when|while|except|for|because|only|just kidding)\b"#)
        }
        // Never infer a new branch from a correction. Match a separate,
        // affirmative visit with its own title and optional town.
        func supported(_ name: String, town: String? = nil) -> Bool {
            guard let supportingVisit else { return false }
            return supportingVisit.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains { proof in
                guard let span = Range(proof.range, in: text), complete(span),
                      let title = Range(proof.range(at: 1), in: text), String(text[title]).placeWords == name.placeWords
                else { return false }
                guard let city = Range(proof.range(at: 2), in: text) else { return town == nil && tag != nil }
                guard SocialCafeTag.printedTown(String(text[city])) != nil else { return false }
                return town == nil || String(text[city]).placeWords == town?.placeWords
            }
        }
        var anonymous = false
        withdrawnVisit.enumerateMatches(in: text, range: NSRange(text.startIndex..., in: text)) { match, _, stop in
            guard !Task.isCancelled else { stop.pointee = true; return }
            guard let match, let span = Range(match.range, in: text), complete(span) else { return }
            func field(_ key: String) -> String? {
                Range(match.range(withName: key), in: text).map { String(text[$0]).asciiCafe }
            }
            func title(_ raw: String) -> Bool {
                SocialCafeTag.displayName(raw) && SocialCafeTag.isShopName(raw) &&
                    SocialCafeTag.businessLabel(raw) != nil && !raw.recipeContains(#"\b(?:by|from|to|for|after|another|my|our|stop|sponsor)\b"#)
            }
            let pairs = [("old", "new"), ("before", "after"), ("error", "correct"), ("missed", "went"), ("incorrect", "actual")]
            for (first, second) in pairs {
                guard let old = field(first) else { continue }
                guard excluded.count < 32, let new = field(second), title(old), title(new),
                      SocialVenueTimeline.distinct(new, from: old.placeWords) else { return }
                // A bare coffee label can describe a drink rather than a shop.
                if first == "error", new.placeWords.hasSuffix(" coffee"),
                   field("correctTown") == nil, tag != new.placeWords, !supported(new) { return }
                if let town = field(second + "Town"), SocialCafeTag.printedTown(town) == nil { return }
                // A town qualifying the denial could identify a different
                // branch. Require separate evidence for that exact pair.
                if let town = field(first + "Town") {
                    let other = String(text[..<span.lowerBound]) + "\n" + String(text[span.upperBound...])
                    guard SocialCafeTag.printedTown(town) != nil,
                          (" " + other.placeWords + " ").components(separatedBy: " " + old.placeWords + " ").count == 2,
                          supported(old, town: town)
                    else { return }
                }
                excluded.insert(old.placeWords)
                return
            }
            if let old = field("badTag") ?? field("tagged") ?? field("mistake") {
                // A tag may be wrong only about a branch. Require an
                // independent, complete first-person visit to another shop.
                guard excluded.count < 32, title(old), !SocialVenueTimeline.mentionsTour(text),
                      tag == nil || tag == old.placeWords,
                      !(" " + String(text[span.upperBound...]).placeWords + " ").contains(" " + old.placeWords + " ")
                else { return }
                let other = Set(SocialCafeTag.storefronts(in: text).filter {
                    $0.introduced && $0.name.placeWords != old.placeWords
                }.map(\.name))
                guard other.count == 1, let new = other.first, title(new),
                      SocialVenueTimeline.distinct(new, from: old.placeWords) else { return }
                guard supported(new) else { return }
                excluded.insert(old.placeWords)
                return
            }
            for i in 1..<match.numberOfRanges {
                guard let part = Range(match.range(at: i), in: text) else { continue }
                let title = String(text[part]).recipeTrim
                guard excluded.count < 32, title.utf8.count <= 96 else { return }
                let key = title.placeWords
                if key == tag || SocialCafeTag.isShopName(title) { excluded.insert(key) }
                return
            }
            anonymous = true
        }
        guard anonymous, !SocialVenueTimeline.mentionsTour(text) else { return nil }
        // A single fragment may be checked before the rest of the post.
        // It cannot retract a tour or an as-yet unidentified shop.
        var names = Set(SocialCafeTag.storefronts(in: text).map { $0.name.placeWords })
        if let tag, !tag.isEmpty { names.insert(tag) }
        return names.count == 1 ? names.first : nil
    }

    /// A sender, a discarded description or a single track can describe
    /// only part of a post. Don't extend one such correction to other
    /// titles that may appear later. Safety and privacy notices still
    /// protect the whole post.
    static func rejections(_ caption: String, _ evidence: [SocialEvidence], taggedBusiness: String? = nil,
                           fragment: Bool = false) -> Rejections {
        decisions(caption, evidence, taggedBusiness: taggedBusiness, fragment: fragment).rejected
    }

    private static func decisions(_ caption: String, _ evidence: [SocialEvidence], taggedBusiness: String? = nil,
                                  fragment: Bool = false) -> (rejected: Rejections, disputed: Set<String>) {
        guard SocialEvidence.withinNoticeLimit(caption, evidence) else { return (.init(recipes: true, cafes: true), []) }
        let text = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        let privacy = SocialCafeTag.addressNotice(caption, evidence: evidence)
        let tag = taggedBusiness?.placeWords
        var excluded = objectNames(text)
        var withdrawn = fictionalVenue(text)
        if let name = withdrawnVisitName(text, tag: tag, excluded: &excluded) {
            if fragment || tag?.isEmpty == false { excluded.insert(name) }
            else { withdrawn = true }
        }
        let recipe = withdrawnRecipeTitle(text)
        let notices = RecipeNotices(text, caption: caption, evidence: evidence)
        let all = nonfoodInstructions(text) || (!fragment && recipe != nil)
        let titles = all ? [] : notices.withdrawn.union(fragment ? recipe.map { [$0] } ?? [] : [])
        return (.init(recipes: all,
                      cafes: withdrawn || privacy != .none,
                      possibleAddressReference: !withdrawn && privacy == .possibleReference,
                      objects: excluded, drinkTitles: titles), notices.disputed)
    }

    static func read(source: String, caption: String, supplemental: [SocialEvidence] = [],
                     allowDirectionAdditions: Bool = false) -> SocialFindings {
        RecipeMatchers.duringRead {
            interpret(source: source, caption: caption, supplemental: supplemental,
                      allowDirectionAdditions: allowDirectionAdditions)
        }
    }

    private static func interpret(source: String, caption: String, supplemental: [SocialEvidence],
                                  allowDirectionAdditions: Bool) -> SocialFindings {
        let originalCaption = caption
        let originalBlocks = supplemental
        let fits = supplemental.count <= SocialEvidence.blockLimit &&
            supplemental.reduce(caption.utf8.count, { $0 + $1.text.utf8.count }) <= RecipeReader.limit
        var adjusted = Set<String>()
        let annotation = fits && isMeasurementNote(caption)
        let caption = annotation ? "" : (fits ? SocialRecipeDrafts.labelledCard(caption, adjusted: &adjusted) ?? caption : caption)
        var unclearFraction = false
        var notes = [SocialEvidence]()
        let supplemental = fits ? supplemental.compactMap { item -> SocialEvidence? in
            if isMeasurementNote(item.text) { notes.append(item); return nil }
            let lines = SocialRecipeDrafts.visualFractions(item, unresolved: &unclearFraction)
            let text = SocialRecipeDrafts.labelledCard(lines, adjusted: &adjusted) ?? lines
            guard text != item.text else { return item }
            return SocialEvidence(kind: item.kind, position: item.position, text: text, channel: item.channel)
        } : supplemental
        var result = extract(source: source, caption: caption, supplemental: supplemental)
        if fits, result.recipes.count <= 2, result.cafes.isEmpty {
            readNamedServing(into: &result, source: source, caption: caption, evidence: supplemental)
        }
        if result.recipes.count <= 1 {
            readServingAfterVisit(into: &result, source: source, caption: caption, supplemental: supplemental)
        }
        if result.recipes.isEmpty, caption.utf8.count <= 8192, supplemental.count <= SocialEvidence.blockLimit,
           supplemental.reduce(caption.utf8.count, { $0 + $1.text.utf8.count }) <= RecipeReader.limit {
            readSpokenIntroduction(into: &result, source: source, caption: caption, evidence: supplemental)
        }
        SocialMeasuredRecipe.refine(&result, source: source, caption: caption, evidence: supplemental)
        if fits { readSeparateNarration(into: &result, source: source, caption: caption, evidence: supplemental) }
        if !result.isEmpty {
            let (rejected, disputed) = decisions(originalCaption, originalBlocks)
            let oneServing = result.recipes.count == 1
            // Compare the original cards together before withdrawing a
            // title. A surviving card must retain all its own warnings.
            var initial = rejected
            if result.recipes.count > 1 { initial.drinkTitles.removeAll() }
            initial.apply(to: &result)
            // Keep an explicit room label as a section boundary during
            // extraction so it cannot become the title of a recipe.
            result.cafes.removeAll { $0.city.isEmpty && $0.tag == nil && SocialCafeTag.isSetupLabel($0.name) }
            if !rejected.objects.isEmpty {
                for index in result.recipes.indices {
                    result.recipes[index].drink.steps = result.recipes[index].drink.steps.compactMap(removingCredit)
                }
            }
            result.recipes.removeAll(where: unrelatedProduct)
            SocialRecipeDrafts.checkReadings(in: &result, evidence: supplemental, caption: caption,
                                              allowDirectionAdditions: allowDirectionAdditions && fits)
            rejected.apply(to: &result)
            let disputedIDs = Set(result.recipes.compactMap { serving in
                ([serving.drink] + serving.selected).contains { disputed.contains($0.name.placeWords) } ? serving.id : nil
            })
            if fits && oneServing {
                SocialRecipeDrafts.readWrappedTitle(in: &result, caption: originalCaption, evidence: originalBlocks)
                if rejected.hasTitles { rejected.apply(to: &result) }
            }
            for index in result.recipes.indices {
                let recipe = result.recipes[index]
                guard disputedIDs.contains(recipe.id) || disputed.contains(recipe.drink.name.placeWords) else { continue }
                result.recipes[index].warn(SocialRecipeDrafts.correctionWarning)
                result.captionRecipe = nil
                result.draftSource = nil
            }
            // A label's net weight can be the only parseable quantity
            // in a post. A package can also appear inside a real recipe.
            if result.recipes.contains(where: { !$0.drink.hasMethod }) {
                let text = ([originalCaption] + originalBlocks.prefix(SocialEvidence.blockLimit).map(\.text)).joined(separator: "\n")
                if text.recipeContains(#"\b(?:packaging|net (?:weight|wt)|tasting notes|recyclable (?:bag|pouch)|roast date|best before|nutrition facts)\b"#) {
                    result.recipes.removeAll { !$0.drink.hasMethod && $0.components.isEmpty &&
                        $0.drink.items.filter { $0.amount != nil }.count <= 1 }
                }
            }
            if result.recipes.isEmpty {
                result.captionRecipe = nil
                result.draftSource = nil
            } else {
                if let id = result.captionRecipe, !result.recipes.contains(where: { $0.id == id }) {
                    result.captionRecipe = nil
                }
                if !rejected.cafes {
                    includeVenueClues(in: &result, caption: originalCaption, supplemental: originalBlocks)
                    rejected.apply(to: &result)
                }
            }
        }
        if unclearFraction {
            for index in result.recipes.indices {
                result.recipes[index].warn("Check the amounts, fractions and units against the original.")
            }
            result.draftSource = nil
            result.captionRecipe = nil
        }
        if !adjusted.isEmpty {
            for index in result.recipes.indices {
                let draft = result.recipes[index]
                guard ([draft.drink] + draft.selected).contains(where: { adjusted.contains($0.name.placeWords) }) else { continue }
                result.recipes[index].warn("Check which amount goes with each ingredient.")
                result.captionRecipe = nil
                result.draftSource = nil
            }
        }
        if fits, !originalCaption.isEmpty || !notes.isEmpty {
            let collection = result.recipes.count > 1 ? originalBlocks.first.flatMap {
                $0.kind == .slide ? SocialPhotoRecipes.collectionKind(originalCaption, cover: $0.text) : nil
            } : nil
            var remaining = Set(notes.map { $0.text.recipeTrim })
            if annotation { remaining.insert(originalCaption.recipeTrim) }
            checkCorrections(in: &result, evidence: notes, caption: originalCaption, collection: collection) {
                remaining.remove($0.recipeTrim)
            }
            // If a note cannot be tied to one printed dose, a guess
            // must not become the default. Leave every serving intact.
            if !remaining.isEmpty {
                for i in result.recipes.indices { result.recipes[i].warn(SocialRecipeDrafts.correctionWarning) }
                result.captionRecipe = nil
                result.draftSource = nil
            }
        }
        if fits, !result.recipes.isEmpty {
            let sources = ([originalCaption] + originalBlocks.map(\.text)).joined(separator: "\n")
            if result.recipes.count == 1, let serving = result.recipes.first,
               !serving.warnings.contains(SocialRecipeDrafts.correctionWarning),
               (serving.warnings.isEmpty || result.captionRecipe != nil || result.draftSource != nil),
               RecipeNotices.needsContextReview(sources) {
                result.recipes[0].warn("A note in the post may change this recipe. Check the original before saving.")
                result.captionRecipe = nil
                result.draftSource = nil
            }
            for i in result.recipes.indices {
                RecipeNotices.separateNotes(in: &result.recipes[i].drink)
                for j in result.recipes[i].components.indices {
                    RecipeNotices.separateNotes(in: &result.recipes[i].components[j])
                }
            }
            if result.recipes.contains(where: { $0.warnings.contains(SocialRecipeDrafts.correctionWarning) }),
               SocialRecipeDrafts.refersToOtherPost(sources) {
                for i in result.recipes.indices {
                    guard let index = result.recipes[i].warnings.firstIndex(of: SocialRecipeDrafts.correctionWarning) else { continue }
                    result.recipes[i].warnings[index] = "Check which measurements belong to this recipe."
                }
            }
            for index in result.recipes.indices where productWithSameName(result.recipes[index].drink.name, in: sources) {
                result.recipes[index].warn("A product has the same name. Check that these steps make a drink.")
                result.draftSource = nil
                result.captionRecipe = nil
            }
        }
        if fits, !result.recipes.isEmpty, SocialRecipeDrafts.disputedEquivalent(originalCaption) ||
            originalBlocks.contains(where: { SocialRecipeDrafts.disputedEquivalent($0.text) }) {
            for index in result.recipes.indices {
                result.recipes[index].warn("The two amounts may not be equivalent. Check the original post.")
            }
            result.captionRecipe = nil
            result.draftSource = nil
        }
        return result
    }

    // Treat a correction as a reason to compare, never a replacement
    // ingredient or step. Keep quantities even when the unit alone changes.
    private static let counts = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                                 "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                                 "eighteen", "nineteen", "twenty"]
    private static let correctionNumber = #"(?:\d+(?:\h+\d+/\d+|/\d+|\h*[½¼¾⅓⅔⅛⅜⅝⅞])?|(?:\d+)?[.,]\d+|[½¼¾⅓⅔⅛⅜⅝⅞]|"# +
        #"(?:a |one )?(?:half|quarter)(?: (?:of )?a)?|"# + counts.joined(separator: "|") + ")"
    private static let correctionUnit = #"(?:ml|millilit(?:er|re)s?|fl\.?\h*oz|oz|ounces?|g|grams?|kg|mg|cups?|teaspoons?|tablespoons?|tbsp|tsp|shots?|pumps?|scoops?|drops?|parts?)\b"#
    private static let rejectedDose = #"\b(?:not|instead of|rather than)\h+(?="# + correctionUnit + "|" + correctionNumber + ")"
    // A fronted ingredient can introduce a new dose without the
    // creator using the word "correction". Require a complete directive.
    private static let assignedDose = #"(?m)^\h*for\h+(?:the\h+)?([\p{L} ’'-]{1,48}),\h*use\h+"# +
        correctionNumber + #"\h*"# + correctionUnit + #"\h*[.!]?\h*$"#
    private static let measureLabel = #"(?:dose|quantity|amount|measurement)"#
    private static let changeLabel = #"(?:correct|corrected|revised|updated) "# + measureLabel
    private static let correctionCue = #"\b(?:correction|corrected|typo|wrong|mistake|meant|make that|actually|should (?:be|say|read)|instead(?!\h+of\b)|sorry|oops|edit|"# +
        changeLabel + #")\b|→|->|"# + rejectedDose

    /// A whole note assigning a revised dose is evidence to compare,
    /// never a heading or an extra ingredient. Mixed observations,
    /// questions and full instructions still go through the main read.
    private static func isMeasurementNote(_ text: String) -> Bool {
        guard text.utf8.count <= 300, text.recipeContains(#"\b(?:correct\w*|updated|revised|edit|should)\b"#) else { return false }
        let name = #"[\p{L}\p{M} ’'-]{1,56}"#
        let subject = #" (?:of|for) "# + name + " "
        let label = "(?:the )?" + changeLabel + subject + "(?:is|should be|should read)"
        let revision = "(?:the )?" + measureLabel + subject + "should (?:be|read)"
        let heading = #"(?:correction|edit) (?:to|for) "# + name + #"[.:\-–—]\h*(?:(?:it|the recipe) (?:needs|takes|uses|calls for) )?"#
        let start = "^(?:" + [label, revision, heading].joined(separator: "|") + ")"
        return text.recipeTrim.recipeContains(start + #"\h*"# + correctionNumber + #"\h*"# + correctionUnit + #"[.!]?$"#)
    }
    private static let correctionMeasure = try? NSRegularExpression(pattern:
        #"(?i)(?<![\p{L}\d/.,])(?:("# + correctionNumber + #")\h*)?("# + correctionUnit + ")")

    private static func correctedMeasures(_ line: String) -> [RecipePortion] {
        guard let hits = correctionMeasure?.matches(in: line, range: NSRange(line.startIndex..., in: line)),
              !line.recipeContains(#"\d\h*(?:[-–—]|to|or)\h*\d"#) else { return [] }
        var result = [RecipePortion]()
        for hit in hits.prefix(3) {
            guard let range = Range(hit.range(at: 2), in: line) else { return [] }
            let unit = unitKey(String(line[range]))
            guard let number = Range(hit.range(at: 1), in: line) else {
                result.append(RecipePortion(name: "", unit: unit))
                continue
            }
            var amount = String(line[number]).lowercased()
            if let position = counts.firstIndex(of: amount) { amount = String(position + 1) }
            if amount.contains("quarter") { amount = "1/4" }
            if amount.contains("half") { amount = "1/2" }
            // Supply a fixed noun to parse just the dose. Never include
            // surrounding speech, handles or contact details in the warning.
            guard amount.utf8.count <= 24, !amount.recipeContains(#"\d{7}"#) else {
                result.append(RecipePortion(name: "", unit: unit))
                continue
            }
            let raw = amount + " " + unit + " ingredient"
            guard let dose = SocialRecipeDrafts.listedAmount(raw), dose.name == "ingredient", dose.amount != nil else { return [] }
            let noun = line[range.upperBound...].drop(while: \.isWhitespace).prefix(while: \.isLetter)
            if RecipePortion(name: String(noun), amount: dose.amount, unit: unit).isMeasuredVessel { return [] }
            result.append(dose)
        }
        return result
    }

    /// The ordinary reader can have reported this pair in the creator's
    /// units. Keep that wording once. Match the exact ingredient, listed
    /// quantity and alternative number before comparing the last unit.
    private static func doseWarning(_ prior: RecipePortion, _ other: RecipePortion, in warnings: inout [String]) -> String {
        let prefix = "Check \(prior.name). The post mentions \(prior.quantity) and "
        let number = other.quantity.prefix { !$0.isWhitespace }
        let pair = prefix + number + " "
        var first: String?
        warnings.removeAll { previous in
            guard previous.hasPrefix(pair), previous.hasSuffix("."),
                  unitKey(String(previous.dropFirst(pair.count).dropLast())) == other.unit else { return false }
            if first != nil { return true }
            first = previous
            return false
        }
        return first ?? prefix + other.quantity + "."
    }

    @discardableResult
    static func checkCorrections(in result: inout SocialFindings, evidence: [SocialEvidence], caption: String = "",
                                 collection: String? = nil, handled: ((String) -> Void)? = nil) -> Set<String> {
        guard !result.recipes.isEmpty,
              evidence.count <= SocialEvidence.blockLimit,
              evidence.reduce(caption.utf8.count, { $0 + $1.text.utf8.count }) <= RecipeReader.limit else { return [] }
        let text = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        let cue = correctionCue + "|" + assignedDose
        guard text.recipeContains(cue) else { return [] }
        let lines = text.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
        let notes = SocialRecipeDrafts.correctionTargets(result.recipes, caption: caption, evidence: evidence,
                                                         collection: collection, cue: cue) {
            !correctedMeasures($0).isEmpty
        }
        let lists = result.recipes.map { ([$0.drink] + $0.selected).flatMap(\.items).filter {
            $0.amount != nil && !$0.unit.isEmpty && $0.name.recipeContains(#"^\p{L}[\p{L} '’-]{1,47}$"#) &&
                $0.name.split(separator: " ").count <= 4 && !$0.name.recipeContains(correctionCue)
        } }
        var seen = Set<SocialRecipeDrafts.Correction>()
        var directed = Set<String>()
        for note in notes where seen.insert(note).inserted {
            guard !Task.isCancelled else { return directed }
            if let row = note.directedRow { directed.insert(row) }
            let line = note.text
            let words = " " + line.placeWords + " "
            let doses = correctedMeasures(line)
            // A single mention of a cup or a correction to the opening
            // hours cannot challenge a measured ingredient.
            if doses.count == 1, doses.first?.amount == nil { continue }
            if doses.isEmpty, !line.recipeContains(#"\b(?:amounts?|measurements?|dose|unit|less|more|double|half)\b"#) { continue }
            // A matching number on another card cannot overrule a named ingredient.
            let declared = line.recipeGroups(assignedDose).first?.placeWords
            let names = lists.map { items in items.filter { item in
                if let declared { return item.name.placeWords == declared }
                return words.contains(" " + item.name.placeWords + " ")
            } }
            if declared != nil {
                // A condition can start in the following subtitle.
                guard !lines.indices.contains(where: { i in
                    lines[i] == line.recipeTrim && ((i > 0 && lines[i - 1].hasSuffix(":")) ||
                        (i + 1 < lines.count && lines[i + 1].recipeContains(qualification)))
                }) else { continue }
                let matched = names.flatMap { $0 }
                guard matched.count == 1, let prior = matched.first, doses.count == 1,
                      unitKey(prior.unit) == doses.first?.unit else { continue }
            }
            let unnamed = names.allSatisfy(\.isEmpty)
            // A title alone cannot identify an ingredient. Never pair
            // alternatives with several cards by order or coincidence.
            let ambiguous = note.directedRow != nil && (unnamed ||
                (note.targets.count > 1 && (doses.count > 1 || line.recipeContains(#"\bor\b"#))))
            for index in note.targets where result.recipes[index].warnings.count < 10 {
                let targets = unnamed && doses.count == 2 ? lists[index].filter { item in
                    doses.contains { $0.unit == unitKey(item.unit) && ($0.amount == nil || $0.amount == item.amount) }
                } : names[index]
                guard !targets.isEmpty || (ambiguous && unnamed) else { continue }
                var warning = SocialRecipeDrafts.correctionWarning
                if !ambiguous, targets.count == 1, let prior = targets.first, (1...2).contains(doses.count) {
                    let alternatives = doses.filter {
                        $0.unit != unitKey(prior.unit) || ($0.amount != nil && $0.amount != prior.amount)
                    }
                    if alternatives.isEmpty && !line.recipeContains(#"\b(?:wrong|mistake|make that)\b|"# + rejectedDose) { continue }
                    if alternatives.count == 1, let other = alternatives.first {
                        if doses.count == 2, doses.last == other,
                           let denial = line.range(of: rejectedDose, options: [.regularExpression, .caseInsensitive]),
                           !correctedMeasures(String(line[..<denial.lowerBound])).isEmpty { continue }
                        warning = other.amount != nil ?
                            doseWarning(prior, other, in: &result.recipes[index].warnings) :
                            "Check \(prior.name). The list says \(prior.quantity). The correction also mentions \(other.unit)."
                    } else if alternatives.isEmpty {
                        let standalone = #"\b(?:make that\h+("# + correctionNumber + #")\b|("# + correctionNumber + #")\h+(?:not|instead of)\h+\d)"#
                        // Without a unit, do not quote any digits from
                        // contact details or a partial number.
                        if SocialCafeTag.safeDirectoryText(line),
                           let number = line.recipeGroups(standalone).first(where: { !$0.isEmpty }),
                           number.utf8.count <= 24 {
                            warning = "Check \(prior.name). The list says \(prior.quantity). The correction says \(number) without a unit."
                        }
                    }
                } else if !ambiguous, !line.recipeContains(#"\b(?:correction|typo|wrong|mistake|meant|make that|sorry.{0,32}(?:double|half))\b"#) && doses.count < 2 {
                    continue
                }
                result.recipes[index].warn(warning)
                handled?(note.directedRow ?? line)
                result.captionRecipe = nil
                result.draftSource = nil
            }
        }
        return directed
    }

    /// A short note about when someone had tea or coffee is not
    /// necessarily the recipe name. Let one continuous measured
    /// narration establish its own title. Never drop a competing
    /// serving, a quantity, a restriction or a correction to do so.
    private static func readNamedServing(into result: inout SocialFindings, source: String,
                                         caption: String, evidence: [SocialEvidence]) {
        guard !Task.isCancelled, evidence.count >= 3, caption.count <= 96,
              !evidence.contains(where: { $0.kind == .slide }),
              result.recipes.allSatisfy({ $0.components.isEmpty && !$0.asComponent }) else { return }
        let speech = evidence.filter { $0.kind == .speech }
        guard (3...64).contains(speech.count), let first = speech.first,
              (0...12).contains(first.position), first.text.count <= 110,
              speech.allSatisfy({ $0.channel == first.channel }),
              zip(speech, speech.dropFirst()).allSatisfy({ $0.position <= $1.position }) else { return }
        let frames = evidence.filter { $0.kind == .frame }
        if result.recipes.count == 2 && frames.isEmpty { return }
        let intro = first.text.recipeTrim
        let invitation = intro.recipeGroups(#"^(?:make|prepare|brew|mix|recreate) (?:(?:my|this|an?) )?([\p{L}\p{M} ’'-]+) with me[.!]*$"#).first
        // A complete import may already have the doses but carry the
        // imperative verb into its title. Only shorten the exact phrase.
        if frames.isEmpty, let invitation, let draft = result.recipes.first,
           draft.drink.name.placeWords + " with me" == intro.placeWords,
           let heading = SocialRecipeDrafts.separateServingTitle(invitation),
           draft.drink.hasMethod, draft.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2 {
            result.recipes[0].drink.name = heading
            return
        }
        let note = caption.recipeTrim
        let generic = #"(?:(?:an?|my|our|fresh|a little) )?(?:(?:hot|iced|morning|evening|afternoon) )?(?:coffee|tea|latte|matcha|chai|drink)"#
        let aside = note.recipeGroups("^" + generic + #" (?:after|for|before|on|during|at|in) ([\p{L} ’'-]{2,55})[.!]*$"#).first
        if let aside {
            guard !aside.recipeContains(#"\b(?:no|not|without|never|instead|omit|skip|different|wrong|adjust|avoid|allerg\w*|one|two|three|four|five|six|half|cup|recipe|servings?|with|add|but|or|visit|shop|cafe)\b"#),
                  !aside.recipeContains(beverage),
                  !SocialRecipeDrafts.isIngredientLabel(aside) else { return }
        } else if !note.isEmpty && !note.recipeContains("^" + generic + #" time[.!]*$"#) { return }

        guard !note.isEmpty || invitation != nil,
              let name = servingName(in: invitation ?? intro),
              name.split(separator: " ").count >= 2, !name.recipeContains("^" + generic + "$"),
              let heading = SocialRecipeDrafts.separateServingTitle(name),
              !intro.recipeContains(#"[\d½¼¾]|\b(?:not|without|instead|correction|versus|wrong|other|next|second|two|one|half|then|another|try)\b"#)
        else { return }
        // The first utterance supplies only the title. Keep the original
        // evidence for the later checks across every channel.
        let narration = Array(speech.dropFirst())
        let retry = extract(source: source, caption: heading, supplemental: narration)
        guard retry.cafes.isEmpty, retry.recipes.count == 1, var draft = retry.recipes.first,
              draft.drink.name.ingredientKey == heading.ingredientKey, draft.components.isEmpty,
              draft.drink.hasMethod, draft.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2
        else { return }
        if !frames.isEmpty {
            // A partial list before the speaker's introduction can
            // acquire the generic caption as a second drink name. Only
            // collapse it if every label occurs in this one serving.
            if result.recipes.count == 2 {
                let list = result.recipes[0].drink
                let labels = Set(draft.drink.items.map { $0.name.ingredientKey } + [heading.ingredientKey])
                guard !list.hasMethod, list.yield.isEmpty, !list.items.isEmpty,
                      list.name.recipeContains("^" + generic + "$"),
                      result.recipes[1].drink.name.ingredientKey == heading.ingredientKey,
                      list.items.allSatisfy({ labels.contains($0.name.ingredientKey) }) else { return }
            }
            // Keep all independently measured information. If the written
            // reading has an extra dose don't trade it for the spoken one.
            if result.recipes.flatMap(\.drink.items).contains(where: { item in
                item.amount != nil && !item.unit.isEmpty && !draft.drink.items.contains(where: {
                    $0.name.ingredientKey == item.name.ingredientKey && $0.amount == item.amount &&
                        $0.unit.ingredientKey == item.unit.ingredientKey
                })
            }) {
                for index in result.recipes.indices {
                    result.recipes[index].warn("Check what was said against the recipe on screen.")
                }
                result.captionRecipe = nil
                result.draftSource = nil
                return
            }
            SocialRecipeDrafts.flagConflicts(in: &draft, evidence: frames, checkingCaption: note)
            // A title or instruction echoed on screen is one observation,
            // never an additional drink. Preserve all other claims for review.
            let spoken = Set(([heading, intro] + narration.map(\.text)).map { $0.recipeTrim.lowercased() })
            if frames.contains(where: { !spoken.contains($0.text.recipeTrim.lowercased()) }) {
                draft.warn("Check what was said against the text on screen.")
            }
        }
        draft.warn("Check the amounts and steps from the post.")
        result.recipes = [draft]
        result.captionRecipe = nil
        result.draftSource = draft.warnings.count == 1 ? .narration : nil
        result.incomplete = result.incomplete || retry.incomplete
    }

    /// A complete caption and a different spoken tutorial can otherwise
    /// collapse into one recipe or lose every portion after the first.
    /// Require a title before the directions and two independent lists.
    private static func readSeparateNarration(into result: inout SocialFindings, source: String,
                                              caption: String, evidence: [SocialEvidence]) {
        guard !Task.isCancelled, !result.incomplete, result.cafes.isEmpty,
              (1...2).contains(result.recipes.count), let original = result.recipes.first,
              original.hasMeasuredParts, original.components.isEmpty, !original.asComponent,
              !caption.isEmpty, caption.utf8.count <= 8192, (3...64).contains(evidence.count),
              let first = evidence.first, first.kind == .speech, (0...12).contains(first.position), first.text.count <= 110,
              evidence.allSatisfy({ $0.kind == .speech && $0.channel == first.channel }),
              zip(evidence, evidence.dropFirst()).allSatisfy({ $0.position <= $1.position }) else { return }
        let intro = first.text.recipeTrim
            .replacingOccurrences(of: #"(?i)^recipe:\h+|\h+(?:with me|recipe)[.!]*$"#, with: "", options: .regularExpression)
        guard let name = servingName(in: intro), name.split(separator: " ").count >= 2,
              let heading = SocialRecipeDrafts.separateServingTitle(name),
              heading.ingredientKey != original.drink.name.ingredientKey,
              result.recipes.count == 1 || result.recipes[1].drink.name.ingredientKey == heading.ingredientKey,
              evidence.dropFirst().allSatisfy({ block in
                  let text = block.text.recipeTrim
                  return SocialRecipeDrafts.isInstruction(text) || RecipePortion.parse(text).amount != nil
              }) else { return }
        let joined = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        guard !joined.recipeContains(correctionCue),
              !joined.recipeContains(#"\b(?:not|never|ignore|without|instead|rather|versus|another|other|second|sponsored|sale|promo|advertisement)\b|n['’]t\b"#)
        else { return }

        // Each read omits the other source, so this split cannot recur.
        // Keep the existing written recipe, its warnings and save state.
        func same(_ lhs: RecipePortion, _ rhs: RecipePortion) -> Bool {
            lhs.name.ingredientKey == rhs.name.ingredientKey && lhs.amount == rhs.amount && unitKey(lhs.unit) == unitKey(rhs.unit)
        }
        let written = read(source: source, caption: caption)
        guard !Task.isCancelled, !written.incomplete, written.cafes.isEmpty,
              written.recipes.count == 1, let card = written.recipes.first,
              card.hasMeasuredParts, card.components.isEmpty, !card.asComponent,
              card.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2,
              card.drink.name.ingredientKey == original.drink.name.ingredientKey,
              card.drink.steps == original.drink.steps,
              card.drink.items.elementsEqual(original.drink.items, by: same) else { return }
        let spoken = read(source: source, caption: "", supplemental: evidence)
        guard !Task.isCancelled, !spoken.incomplete, spoken.cafes.isEmpty,
              spoken.recipes.count == 1, var draft = spoken.recipes.first,
              draft.drink.name.ingredientKey == heading.ingredientKey, draft.components.isEmpty, !draft.asComponent,
              draft.hasMeasuredParts, draft.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2,
              !SocialRecipeDrafts.reusesWrittenList(draft, from: card, in: evidence) else { return }
        let writtenNames = Set(card.drink.items.map { $0.name.ingredientKey })
        guard writtenNames.isDisjoint(with: draft.drink.items.map { $0.name.ingredientKey }) else { return }
        if result.recipes.count == 2 {
            let prior = result.recipes[1]
            guard prior.components.isEmpty, !prior.asComponent, prior.drink.items.count < draft.drink.items.count,
                  Set(prior.drink.items.map { $0.name.ingredientKey }).count == prior.drink.items.count,
                  prior.drink.items.allSatisfy({ item in draft.drink.items.contains { same(item, $0) } }) else { return }
        }
        if draft.warnings.isEmpty { draft.warn(SocialRecipeDrafts.mediaWarning) }
        result.recipes = [original, draft]
        result.captionRecipe = nil
        result.draftSource = nil
    }

    /// A conversational opening can sound like a second recipe. Retry
    /// once from the explicit serving when the earlier voice supplied
    /// no instructions or measurements. Keep every other channel and
    /// recheck the complete post for contradictions before offering it.
    private static func readSpokenIntroduction(into result: inout SocialFindings, source: String,
                                               caption: String, evidence: [SocialEvidence]) {
        var preamble = Set<Int>()
        for (index, item) in evidence.enumerated() where item.kind == .speech {
            let words = item.text.recipeTrim
            guard item.position <= 12, words.count <= 120,
                  !words.recipeContains(#"[\d½¼¾]|\b(?:one|two|three|half|quarter|cup|teaspoon|tablespoon|shots?|ounce|grams?|water|instead|correction|rather|versus|second|next)\b"#),
                  !SocialRecipeDrafts.isInstruction(words) else { return }
            if words.recipeContains(#"^(?:this is|today (?:i['’]m|we['’]re) making|let['’]s make|here['’]s how to make) "#),
               let name = servingName(in: words) {
                guard !preamble.isEmpty, preamble.allSatisfy({ evidence[$0].channel == item.channel }) else { return }
                let media = evidence.indices.compactMap { preamble.contains($0) ? nil : evidence[$0] }
                let retry = extract(source: source, caption: caption, supplemental: media)
                guard retry.recipes.count == 1, var draft = retry.recipes.first,
                      draft.drink.name.ingredientKey == name.ingredientKey, draft.drink.hasMethod,
                      draft.drink.items.filter({ $0.amount != nil && !$0.unit.isEmpty }).count >= 2 else { return }
                draft.warn("Check the amounts and steps from the post.")
                result.recipes = [draft]
                result.draftSource = .narration
                result.incomplete = result.incomplete || retry.incomplete
                return
            }
            guard words.recipeContains(#"\b(?:coffee|tea|drink|morning|day|hello|welcome)\b"#) else { return }
            preamble.insert(index)
        }
    }

    /// A normal heading, a first-person introduction and a narration of
    /// a visit can describe the same serving. Keep a literal title from
    /// the speaker. Avoid converting directions, dates and locations into
    /// flavors, or mistaking a product mention for a recipe.
    private static func servingName(in sentence: String) -> String? {
        // Match the first introducing verb. The title itself may end
        // with a shared verb and noun such as "brew" or "shake".
        let title = sentence.socialTitleText
            .replacingOccurrences(of: #"(?i)^.*?\b(?:makes?|making|prepares?|brews?|does|mixes|serves|recreate|recreating|it['’]s|this is|version of)\h+(?:(?:their|an?|my|our|the|your)\h+)?"#,
                                  with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\h+(?:at|from|after|before|during|like|i (?:had|tried|ordered))\b.*$"#,
                                  with: "", options: .regularExpression)
            .socialTitleText
        guard (3...66).contains(title.count), title.split(separator: " ").count <= 8,
              title.recipeContains(beverage) || title.recipeContains(SocialRecipeDrafts.drinkHeading),
              !SocialRecipeDrafts.isInstruction(title),
              !title.recipeContains(#"[.!?:;#@\d]|\b(?:shop|barista|roasters|visited|order|in|was|the|i|we|you|they|and then|for|menu|price|promo|paid|sponsored|buy|new|sale)\b"#)
        else { return nil }
        return title
    }

    /// Ignore a sales line only when the *other* channels independently
    /// describe a recipe. Neither a package size nor a menu price is a
    /// measurement, and the words "add" or "mix" alone prove very little.
    private static func hasSeparateCard(_ media: [SocialEvidence]) -> Bool {
        let cards = media.filter { $0.kind != .speech }.flatMap { $0.text.split(whereSeparator: \.isNewline) }
        guard !cards.contains(where: { String($0).recipeContains(#"[\p{Sc}%]|\b(?:prices?|menu|add[- ]ons?|sample size|off|sale|shipping|small|medium|large)\b"#) })
        else { return false }
        let names = Set(cards.compactMap { text -> String? in
            let portion = RecipePortion.parse(String(text))
            guard portion.amount != nil, !portion.unit.isEmpty, !portion.name.isEmpty else { return nil }
            return portion.name.ingredientKey
        })
        guard names.count >= 2 else { return false }
        let actions = media.filter { $0.kind == .speech }.flatMap {
            $0.text.split(whereSeparator: { ".!?\n".contains($0) }).map { String($0).recipeTrim }
        }.filter { SocialRecipeDrafts.isInstruction($0) }
        let words = " " + actions.joined(separator: " ").placeWords + " "
        return !actions.isEmpty && names.contains { name in
            name.placeWords.split(separator: " ").contains { $0.count >= 3 && words.contains(" " + $0 + " ") }
        }
    }

    /// A creator often introduces a shop, then gives its recipe in the
    /// remainder of the same sentence. Keep the original words and block
    /// positions for the venue pass. Only isolate an explicit serving when
    /// the ordinary reader found no usable title. Never synthesize a name,
    /// ingredient, method or quantity from the shop or from the directory.
    private static func readServingAfterVisit(into result: inout SocialFindings, source: String, caption: String,
                                               supplemental: [SocialEvidence]) {
        guard !caption.isEmpty, caption.utf8.count <= 8192, supplemental.count <= SocialEvidence.blockLimit,
              result.recipes.first?.components.isEmpty != false,
              supplemental.reduce(caption.utf8.count, { $0 + $1.text.utf8.count }) <= RecipeReader.limit
        else { return }
        let heading = String(caption.prefix(while: { !$0.isNewline }))
        guard heading.count <= 300 else { return }
        let ad = caption.recipeContains(#"\b(?:sponsor(?:ed)?|promo code|ad|paid partnership|discount|on sale|ordered online|coupon|affiliate)\b"#)
        let tutorial = heading.recipeContains(#"\b(?:how to|how (?:we|i) (?:make|brew)|copy|recreate|try (?:it|this) at home)\b"#)
        let visit = heading.asciiCafe.recipeContains(#"📍|\b(?:at|from|in|visited|order|shop|barista|owner|roasters)\b"#)
        guard ad || tutorial || visit else { return }
        let list = caption.recipeContains(#"\b(?:menu|prices?|order now|sold out)\b"#)
        if list && !tutorial { return }
        var input = caption
        var changed = false
        let titles = heading.split(whereSeparator: { ".!?".contains($0) }).compactMap { servingName(in: String($0)) }
        if ad {
            guard result.recipes.isEmpty, let title = servingName(in: heading), !caption.contains("://"),
                  !caption.recipeContains(#"\d\h*(?:ml|g|oz|grams?|cups?|tsp|tbsp|shots?|doses?)\b"#),
                  hasSeparateCard(supplemental) else { return }
            input = title
            changed = true
        } else if titles.count == 1, let title = titles.first, title != heading.socialTitleText,
                  !heading.recipeContains(#"\d|[½¼¾⅓⅔]"#) {
            input = title + String(caption.dropFirst(heading.count))
            changed = true
        } else if tutorial, !caption.contains("\n"), !heading.recipeContains(#"\d|[½¼¾⅓⅔]"#) {
            input = ""
            changed = true
        }
        // Keep each step in its own timeline block. A title spoken at
        // the start of a step is evidence in its own right.
        let media = supplemental.map { part -> SocialEvidence in
            guard part.kind == .speech, part.text.utf8.count <= 1600 else { return part }
            var body = part.text.replacingOccurrences(
                of: #"(?i)^(?:at|from|when (?:i|we) visited)\h+[^.!?\n\d]{3,140}?\h+(?:(?:i|we)\h+(?:learned|was taught|were taught)|(?:they|the barista)\h+(?:taught|showed)\h+(?:me|us))\h+(?:how\h+)?to\h+"#,
                with: "", options: .regularExpression)
            if input.isEmpty, let end = body.firstIndex(where: { ".!?".contains($0) }),
               let title = servingName(in: String(body[..<end])) {
                let directions = String(body[body.index(after: end)...]).recipeTrim
                if SocialRecipeDrafts.isInstruction(directions) {
                    input = title
                    body = directions
                }
            }
            body = body.replacingOccurrences(of: #"(?i)^at home[, ]+(?:(?:i|we)\h+)?"#, with: "", options: .regularExpression)
            guard body != part.text, SocialRecipeDrafts.isInstruction(body) else { return part }
            changed = true
            return SocialEvidence(kind: .speech, position: part.position, text: body, channel: part.channel)
        }
        if !changed, !supplemental.isEmpty,
           !result.cafes.isEmpty || caption.recipeContains(#"\b(?:order|ordered|visit(?:ed)?|barista|owner|recipe)\b.{0,44}\b(?:from|at)\b"#),
           !caption.contains("\n"), !caption.recipeContains(#"\d|[½¼¾⅓⅔]"#),
           supplemental.contains(where: { block in
               block.text.split(whereSeparator: { ".!\n".contains($0) }).first
                   .map { String($0).recipeTrim.recipeContains(beverage) } == true
           }) {
            input = ""
            changed = true
        }
        guard changed else { return }
        let serving = extract(source: source, caption: input, supplemental: media)
        guard serving.recipes.count == 1, var draft = serving.recipes.first,
              draft.drink.name.recipeContains(beverage) || draft.drink.name.recipeContains(SocialRecipeDrafts.drinkHeading),
              draft.drink.hasMethod,
              draft.drink.items.filter({ $0.amount != nil }).count >= 2 else { return }
        if let previous = result.recipes.first {
            guard previous.components.isEmpty, previous.drink.items.count == draft.drink.items.count,
                  zip(previous.drink.items, draft.drink.items).allSatisfy({
                      $0.name.ingredientKey == $1.name.ingredientKey && $0.unit == $1.unit && $0.amount == $1.amount
                  }) else { return }
            for warning in previous.warnings { draft.warn(warning) }
        }
        draft.warn(ad || list ? "Check the recipe separately from the offer." : "Check the recipe alongside the cafe details.")
        result.recipes = [draft]
        result.captionRecipe = nil
        result.draftSource = nil
        result.incomplete = result.incomplete || serving.incomplete
    }

    /// The formatted drink readers can finish before the line-oriented
    /// place reader. A shop must have its own evidence. Never send a drink
    /// title, a package label or an ingredient list to the directory.
    private static func includeVenueClues(in findings: inout SocialFindings, caption: String,
                                          supplemental: [SocialEvidence]) {
        let drinks = Set(findings.recipes.map { $0.drink.name.placeWords })
        var seen = Set(findings.cafes.map { $0.query.placeWords })
        func include(_ shop: SocialCafe) {
            guard !drinks.contains(shop.name.placeWords),
                  !shop.name.hasRecipeAction, !shop.city.isEmpty,
                  !findings.cafes.contains(where: {
                      $0.name.placeWords == shop.name.placeWords && $0.city.townKey == shop.city.townKey &&
                          ($0.area.isEmpty || shop.area.isEmpty || $0.area.townKey == shop.area.townKey)
                  }),
                  seen.insert(shop.query.placeWords).inserted else { return }
            guard findings.cafes.count < 24 else { findings.incomplete = true; return }
            var pin = shop
            pin.requiresLocationConfirmation = true
            // The line parser can already have kept the name from the
            // first row of this same card. Complete that one empty pin.
            let empty = findings.cafes.indices.filter {
                let row = findings.cafes[$0]
                // An unlocated pin suppresses implicit nearby searches
                // until we have a town. That flag is not a user choice.
                return row.name.placeWords == pin.name.placeWords && row.area.isEmpty &&
                    row.city.isEmpty && row.tip.isEmpty && row.tag == nil && !row.hasAddressToReview &&
                    !row.confirmedManually && row.selectedID == nil
            }
            if empty.count == 1, let index = empty.first {
                findings.cafes[index] = pin
                return
            }
            findings.cafes.append(pin)
        }
        var budget = RecipeReader.limit
        var sources = [SocialEvidence]()
        if let card = SocialCafeTag.captionAddress(caption) { include(card) }
        func inspect(_ text: String, kind: SocialEvidence.Kind?) {
            guard text.utf8.count <= budget else { return }
            budget -= text.utf8.count
            let text = text.asciiCafe
            guard text.recipeContains(#"📍|\b(?:cafe|coffee|coffeehouse|coffeeshop|roasters|roastery|espresso|location)\b"#),
                  !text.recipeContains(#"\b(?:sponsored by|presented by|paid partnership|promo code)\b"#) else { return }
            let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .prefix(80).map { String($0).recipeTrim }
            if kind != .speech, let card = SocialCafeTag.addressCard(rows, city: nil, coffeeContext: false) {
                include(card)
                return
            }
            for line in rows where line.utf8.count <= 900 &&
                line.recipeContains(#"📍|^(?:location|cafe|coffee shop)\s*:|\b(?:cafe|coffee|roasters|roastery|coffeehouse)(?:\s+in\s+|\s*[,|·—–])"#) {
                if let place = cafe(line: line, city: "", inRoundup: false, coffeeContext: true, context: text) { include(place) }
            }
        }
        inspect(caption, kind: nil)
        for item in supplemental.prefix(SocialEvidence.blockLimit) {
            guard budget > 0 else { break }
            let before = budget
            inspect(item.text, kind: item.kind)
            if budget < before { sources.append(item) }
        }
        if findings.cafes.isEmpty, let introduction = SocialCafeTag.locationClue(
            nil, caption: caption, evidence: sources, introductionOnly: true
        ), SocialCafeTag.isShopName(introduction.name) || introduction.name.placeWords.hasSuffix(" espresso") {
            include(introduction)
        }
    }

    private static func extract(source: String, caption: String, supplemental: [SocialEvidence]) -> SocialFindings {
        let link = SocialPostLink(source)?.url.absoluteString ?? ""
        var findings = SocialFindings()
        if !link.isEmpty, let drafts = SocialRecipeDrafts.read(source: link, caption: caption, evidence: supplemental) {
            findings.recipes = drafts
            // A generic reading can stop at the bottom of a screen.
            // Prefer a demonstrably continuous card only for the same
            // serving, with an explicitly measured, complete preparation.
            if drafts.count == 1, let initial = drafts.first, initial.components.isEmpty,
               caption.recipeTrim.isEmpty || caption.placeWords == initial.drink.name.placeWords,
               let rows = SocialVisualEvidence.scrollingCard(supplemental),
               var card = drink(from: rows, link: link),
               card.drink.name.placeWords == initial.drink.name.placeWords,
               !card.selected.isEmpty, card.hasMeasuredParts,
               card.selected.allSatisfy({ batch in
                   initial.drink.items.contains { use in
                       use.amount != nil && use.name.placeWords == batch.name.placeWords &&
                           card.drink.items.contains { $0.componentID == batch.id && $0.quantity == use.quantity }
                   }
               }) {
                card.warn("Check the amounts and steps from the post.")
                findings.recipes = [card]
            }
            findings.draftSource = supplemental.first?.kind == .slide ? .photos :
                drafts.count > 1 ? .collection : .narration
            if drafts.count > 1 { shareBatches(&findings.recipes) }
            return findings
        }
        if let part = SocialVisualEvidence.numberedRecipe(caption) {
            let handle = URL(string: link)?.pathComponents.first { $0.hasPrefix("@") } ?? ""
            var draft = RecipeImport(source: link, creator: handle, drink: part)
            draft.asComponent = part.name.recipeContains(#"\b(?:syrup|foam|sauce)$"#)
            draft.warn("Check the amounts and steps from the post.")
            findings.recipes = [draft]
            findings.captionRecipe = draft.id
            return supplemental.isEmpty ? findings : compare(findings, with: supplemental, source: source)
        }
        var lines: [String] = []
        var context = ""
        var inRoundup = false
        var lastCafe: Int?
        var total = 0
        var seen: Set<String> = []
        var text: [(line: String, block: Int)] = []
        var drinkUsesMedia = false
        var preserveList = false
        let listed = SocialVisualEvidence.listedRecipe(caption)
        let compact = listed == nil ? SocialVisualEvidence.compactDrink(caption) : nil
        let structured = listed ?? compact?.lines
        if structured != nil, !supplemental.isEmpty {
            // A complete written recipe has its own end. A subtitle from the
            // next scene must never become its last step or start a new batch.
            let written = read(source: source, caption: caption)
            if written.recipes.count == 1,
               written.captionRecipe != nil || (compact != nil && written.recipes[0].hasMeasuredParts) {
                return compare(written, with: supplemental, source: source)
            }
        }
        let blocks = [structured?.joined(separator: "\n") ?? caption] + supplemental.prefix(SocialEvidence.blockLimit).map { part in
            part.kind == .speech ? spoken(part.text) : part.text
        }
        if supplemental.count > SocialEvidence.blockLimit { findings.incomplete = true }
        for (blockIndex, block) in blocks.enumerated() {
            let start = text.count
            for sourceLine in block.split(whereSeparator: \.isNewline) {
                let line = String(sourceLine).recipeTrim
                if line.isEmpty { continue }
                if line.utf8.count > 900 || text.count >= 512 || total + line.utf8.count > RecipeReader.limit {
                    findings.incomplete = true
                    continue
                }
                if blockIndex != 0, SocialVisualEvidence.isInterfaceLabel(line) { continue }
                // Drop only repeated lines across evidence sources. Repeated
                // ingredients inside a drink and its own batch are meaningful.
                if line.recipeContains(#"^(?:recipe|drink)\s*:\s*\S"#) && !seen.contains(line.ingredientKey) {
                    seen.removeAll()
                }
                if seen.contains(line.ingredientKey) { continue }
                total += line.utf8.count
                text.append((line, blockIndex))
            }
            if blocks.count > 1 { seen.formUnion(text[start...].map { $0.line.ingredientKey }) }
        }

        func finishDrink() {
            defer { lines = []; drinkUsesMedia = false }
            guard !lines.isEmpty else { return }
            guard findings.recipes.count < 8 else { findings.incomplete = true; return }
            guard var draft = drink(from: lines, link: link) else { return }
            if drinkUsesMedia,
               !draft.drink.items.contains(where: { $0.amount != nil && !$0.unit.isEmpty }) { return }
            if let match = findings.recipes.firstIndex(where: {
                $0.drink.name.ingredientKey == draft.drink.name.ingredientKey
            }) {
                let prior = findings.recipes[match]
                if prior.sourceText != draft.sourceText {
                    findings.recipes[match].warn("More than one set of directions uses this name. Check the original.")
                }
                return
            }
            if drinkUsesMedia {
                draft.warn(SocialRecipeDrafts.mediaWarning)
            }
            if structured != nil && findings.recipes.isEmpty {
                if let compact {
                    preserveList = SocialRecipeDrafts.checkCompactList(&draft, lines: compact.lines, skipped: compact.skipped)
                }
                if supplemental.isEmpty && draft.isCompleteForSocialSave { findings.captionRecipe = draft.id }
                draft.warn("Check the amounts and steps from the post.")
            }
            findings.recipes.append(draft)
        }

        // The caption may be just a venue label. The order can be spoken
        // or visible on a slide. Never join fragments of different names.
        let coffeeContext = text.contains { SocialCafeTag.hasCoffeeContext($0.line) }
        var lastBlock = 0
        for (raw, block) in text {
            let fromMedia = block != 0
            if block != lastBlock {
                // A heading can describe multiple slides. An order tip
                // belongs only to the stop on the same slide or utterance.
                lastCafe = nil
                lastBlock = block
            }
            let line = raw.replacingOccurrences(of: #"(?i)https?://\S+"#, with: "", options: .regularExpression).recipeTrim
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("@") { continue }
            if let town = roundupTown(line) {
                finishDrink()
                context = town
                inRoundup = true
                lastCafe = nil
                continue
            }
            if inRoundup, SocialCafeTag.anotherList(line) {
                lastCafe = nil
                context = ""
                inRoundup = false
                continue
            }
            if line.recipeContains(#"^(?:restaurant|bar|hotel|cocktails?)\s*[:—-]"#) {
                lastCafe = nil
                continue
            }
            if var place = cafe(line: line, city: context, inRoundup: inRoundup, coffeeContext: coffeeContext,
                                context: fromMedia ? supplemental[block - 1].text : caption) {
                if fromMedia { place.requiresLocationConfirmation = true }
                finishDrink()
                guard findings.cafes.count < 24 else { findings.incomplete = true; continue }
                if let old = findings.cafes.firstIndex(where: { $0.query.ingredientKey == place.query.ingredientKey }) {
                    lastCafe = old
                } else {
                    lastCafe = findings.cafes.count
                    findings.cafes.append(place)
                }
                continue
            }
            // An unresolved venue pin can have a house number. Leave it
            // for the location reader, never use it as a portion.
            if line.contains(where: \.isNumber),
               line.recipeContains(#"^(?:📍|📌|(?:address|location|cafe|coffee shop)\h*:)"#) || SocialRecipeDrafts.streetRow(line) {
                finishDrink()
                lastCafe = nil
                continue
            }
            if let index = lastCafe, line.recipeContains(#"^(?:order|try|ask for|my order|recommend|we got|i got|don't miss)\b"#) {
                findings.cafes[index].tip = String(line.prefix(220))
                continue
            }
            let namedDrink = line.recipeContains(#"^(?:recipe|drink)\s*:\s*\S"#)
            let drinkTitle = !line.recipeContains(#"^[\d½¼¾]"#) &&
                line.recipeContains(#"^.{0,64}\b(latte|cappuccino|cold brew|mocha|espresso tonic|frappe|tea|matcha|americano|macchiato)\s*:?$"#)
            if namedDrink || (drinkTitle && (inRoundup || lastCafe != nil || lines.contains(where: { $0.hasRecipeAction }))) {
                finishDrink()
                lastCafe = nil
                inRoundup = false
            }
            if lastCafe != nil || inRoundup { continue }
            drinkUsesMedia = drinkUsesMedia || fromMedia
            lines.append(line.replacingOccurrences(of: #"(?i)^(recipe|drink)\s*:\s*"#, with: "", options: .regularExpression))
        }
        finishDrink()
        if findings.isEmpty {
            let cafes = SocialVisualEvidence.inlineRoundup(caption)
            if !cafes.isEmpty {
                findings.cafes = cafes
                findings.incomplete = true
            }
        }
        if findings.recipes.isEmpty,
           let lines = SocialVisualEvidence.interleaved(text.map(\.line)),
           var draft = drink(from: lines, link: link) {
            draft.warn("Check the amounts and steps from the post.")
            findings.recipes.append(draft)
        }
        for part in supplemental.prefix(SocialEvidence.blockLimit) where part.kind != .speech {
            for place in SocialVisualEvidence.overlays(in: part.text) {
                if let index = findings.cafes.firstIndex(where: { $0.name.ingredientKey == place.name.ingredientKey }) {
                    if findings.cafes[index].tip.isEmpty,
                       findings.cafes.filter({ $0.name.ingredientKey == place.name.ingredientKey }).count == 1 {
                        findings.cafes[index].tip = place.tip
                    }
                } else if findings.cafes.count < 24 {
                    findings.cafes.append(place)
                }
                findings.incomplete = true
            }
        }
        SocialRecipeDrafts.reconcile(&findings, source: link, caption: caption, evidence: supplemental,
                                     preserveList: preserveList)
        if findings.recipes.isEmpty, let address = SocialCafeTag.captionAddress(caption) {
            if findings.cafes.isEmpty {
                findings.cafes = [address]
            } else if let index = findings.cafes.firstIndex(where: {
                $0.tag == nil && $0.city.isEmpty && $0.area.isEmpty && $0.name.placeWords == address.name.placeWords
            }) {
                var detailed = address
                detailed.tip = findings.cafes[index].tip
                findings.cafes[index] = detailed
            }
        }
        if findings.recipes.count > 1 {
            shareBatches(&findings.recipes)
        }
        return findings
    }

    private static func unitKey(_ unit: String) -> String {
        switch unit.ingredientKey {
        case "teaspoon", "teaspoons": return "tsp"
        case "tablespoon", "tablespoons": return "tbsp"
        case "milliliter", "milliliters", "millilitre", "millilitres": return "ml"
        case "gram", "grams": return "g"
        case "ounces", "ounce": return "oz"
        case "shots", "drops", "cups": return String(unit.ingredientKey.dropLast())
        default: return unit.ingredientKey
        }
    }

    private static func measureName(_ name: String) -> String {
        name.replacingOccurrences(
            of: #"(?i)^\(\s*\d+(?:[.,]\d+)?\s*(?:g|grams?|ml|fl\.?\s*oz|oz)\s*\)\s+"#,
            with: "", options: .regularExpression
        ).ingredientKey
    }

    private static func compare(_ written: SocialFindings, with media: [SocialEvidence], source: String) -> SocialFindings {
        var result = written
        let original = written.recipes[0]
        let portions = ([original.drink] + original.selected).flatMap(\.items)
        let byName = Dictionary(grouping: portions, by: { $0.name.ingredientKey })
        func agrees(_ item: RecipePortion) -> Bool {
            byName[measureName(item.name)]?.contains {
                $0.amount == item.amount && unitKey($0.unit) == unitKey(item.unit)
            } == true
        }
        let separate = read(source: source, caption: "", supplemental: media)
        result.incomplete = result.incomplete || separate.incomplete
        result.cafes = separate.cafes
        for other in separate.recipes where other.hasMeasuredParts {
            if other.drink.name.ingredientKey == original.drink.name.ingredientKey {
                // Subtitles can repeat just the measured ingredients in the
                // caption. Extra or incompatible amounts still require review.
                let amounts = ([other.drink] + other.selected).flatMap(\.items).filter { $0.amount != nil }
                if amounts.isEmpty || !amounts.allSatisfy(agrees) {
                    result.recipes[0].warn("Check the two versions of this recipe.")
                }
            } else if SocialRecipeDrafts.reusesWrittenList(other, from: original, in: media) {
                // Compare the measurements and spoken instructions below.
                // A closing serving idea doesn't own the earlier portions.
                result.recipes[0].warn("Check the serving suggestion against the original post.")
            } else if result.recipes.count < 8 {
                result.recipes.append(other)
            } else { result.incomplete = true }
        }
        // Check even a single spoken amount without a title. Preserve both
        // the written serving and any different dose in its homemade batch.
        var remaining = RecipeReader.limit
        for item in media.prefix(SocialEvidence.blockLimit) {
            guard item.text.utf8.count <= remaining else { result.incomplete = true; break }
            remaining -= item.text.utf8.count
            if item.kind == .speech {
                finishBatch(&result.recipes[0], speech: item.text)
            }
            let text = item.kind == .speech ? spoken(item.text) : item.text
            for line in text.split(whereSeparator: \.isNewline) {
                let observed = RecipePortion.parse(String(line))
                guard observed.amount != nil,
                      let first = byName[measureName(observed.name)]?.first, !agrees(observed) else { continue }
                result.recipes[0].warn("Check the amount of \(first.name) against the video.")
            }
        }
        SocialRecipeDrafts.flagConflicts(in: &result.recipes[0], evidence: media)
        if result.incomplete || !result.cafes.isEmpty || result.recipes.count != 1 || result.recipes[0].warnings.count > 1 {
            result.captionRecipe = nil
        }
        return result
    }

    /// A written batch may end at "let cool" with measured ingredients
    /// still to use. Only carry the spoken order across when the complete
    /// addition agrees with the existing written portions.
    private static func finishBatch(_ recipe: inout RecipeImport, speech: String) {
        guard recipe.asComponent, recipe.components.isEmpty,
              let last = recipe.drink.steps.last, last.recipeContains(#"\bcool(?:ing)?\b"#),
              !last.recipeContains(#"\b(?:not|never|don't|skip)\b"#) else { return }
        let pattern = #"\b(?:let (?:it|this|the syrup) cool(?: down)? before (?:you )?|once (?:it is )?cool,? )(?:add|stir in|mix in|go in with) (.{1,160})$"#
        let sentences = speech.components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
        for line in sentences where line.count <= 360 {
            guard !line.recipeContains(#"\b(?:never|not|don['’]t|skip|or|without|instead|optional|if|no)\b"#),
                  let additions = line.recipeTrim.recipeGroups(pattern).first else { continue }
            let parts = additions.lowercased().components(separatedBy: " and ")
            guard (1...3).contains(parts.count) else { continue }
            var names = [String]()
            for clause in parts {
                let measured = RecipePortion.parse(numberWords(clause))
                let matches = recipe.drink.items.filter { $0.name.ingredientKey == measured.name.ingredientKey }
                guard matches.count == 1, let written = matches.first,
                      let amount = measured.amount, !measured.unit.isEmpty, !names.contains(written.name) else { break }
                guard written.amount == amount, unitKey(written.unit) == unitKey(measured.unit) else {
                    recipe.warn("Check the amount of \(written.name) against the video.")
                    return
                }
                if last.localizedCaseInsensitiveContains(written.name) { break }
                names.append(written.name)
            }
            if names.count == parts.count {
                recipe.drink.steps.append("Once cool, add " + names.joined(separator: " and ") + ".")
                return
            }
        }
    }

    private static func numberWords(_ phrase: String) -> String {
        var amount = phrase
        for (word, number) in [("one", "1"), ("two", "2"), ("three", "3"), ("half a", "1/2"), ("a quarter of a", "1/4")] {
            amount = amount.replacingOccurrences(of: "(?i)^" + word + " ", with: number + " ", options: .regularExpression)
        }
        return amount
    }

    /// Speech results usually contain sentences, not line-separated amounts.
    /// Recognize only named drinks, explicitly measured additions and named
    /// stops. Keep the spoken instructions in order and always require review.
    private static func spoken(_ input: String) -> String {
        guard input.utf8.count <= RecipeReader.limit else { return input }
        let sentences = input.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression)
        var output: [String] = []
        var ingredients: [String] = []
        var steps: [String] = []
        func flush() {
            output += ingredients
            if !steps.isEmpty { output += ["Method:"] + steps }
            ingredients = []
            steps = []
        }
        for sentence in sentences.split(whereSeparator: \.isNewline) {
            let original = String(sentence).recipeTrim
            let line = original.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
            if let title = line.recipeGroups(#"^(?:let['’]s make|today (?:i['’]m|we['’]re) making|here['’]s how to make)\s+(?:an?\s+|my\s+)?(.{1,90}\b(?:latte|mocha|matcha|tea|cold brew|cappuccino|syrup|foam))$"#).first {
                flush()
                output.append("Recipe: " + title)
                continue
            }
            let stop = line.recipeGroups(#"^(?:(?:our |the )?(?:first|next|second|third|last|final) stop (?:is|was)|we (?:visited|tried)|we went to)\s+(.{1,80}?\b(?:coffee|cafe|roasters|coffeehouse|tea)) in (.{1,80})$"#)
            // A narration-derived line is not an author-supplied pin.
            // Validate its locality before giving it structured roles.
            if stop.count == 2, !isCafeCommentary(stop[0]),
               stop[1].components(separatedBy: ",").count <= 2,
               stop[1].components(separatedBy: ",").allSatisfy({ SocialCafeTag.printedTown($0.recipeTrim) != nil }) {
                flush()
                output.append("Cafe: " + stop[0] + " | " + stop[1])
                continue
            }
            let step = line.recipeGroups(#"^(?:then |next |now )?(?:start with|finish with|add|pour in|use|combine|stir in|mix in|whisk in|brew|pull)\s+(.{1,155})$"#)
            if let raw = step.first {
                let amount = numberWords(raw)
                let portion = RecipePortion.parse(amount)
                if portion.amount != nil, !portion.unit.isEmpty,
                   !portion.name.recipeContains(#"(?:\b(?:and|then|or|with|into|over)\b|[,;])"#) {
                    ingredients.append(amount)
                }
                steps.append(original)
            } else if !steps.isEmpty && line.hasRecipeAction {
                steps.append(original)
            } else {
                flush()
                output.append(original)
            }
        }
        flush()
        return output.joined(separator: "\n")
    }

    private static func shareBatches(_ recipes: inout [RecipeImport]) {
        let groups = Dictionary(grouping: recipes.flatMap(\.components), by: { $0.name.ingredientKey })
        let checkBatches = Set(recipes.filter { !$0.warnings.isEmpty }.flatMap(\.components).map(\.id))
        for index in recipes.indices {
            recipes[index].multipleFromPost = true
            let drink = recipes[index].drink
            for item in drink.items where item.amount != nil && item.componentID == nil {
                guard let matches = groups[item.name.ingredientKey], matches.count == 1, let original = matches.first,
                      !recipes[index].components.contains(where: { $0.id == original.id }) else { continue }
                RecipeReader.link(original, to: &recipes[index])
                if checkBatches.contains(original.id) {
                    recipes[index].warn("Check the shared component before saving this drink.")
                }
            }
        }
    }

    /// Old shares could mistake commentary before a comma or "in" for a
    /// business. Explicit stops are parsed separately from ordinary prose.
    static func isCafeCommentary(_ label: String) -> Bool {
        let words = label.placeWords
        return words.recipeContains(#"^(?:i |we |you |they |it |this |that |here |more than |just |such |what a |there |have you |if |(?:one of )?the (?:most |best |cutest |dreamiest |prettiest ))"#) ||
            words.recipeContains(#"\b(?:found|visited|discovered|feels?|felt|loved|amazing|prettiest|dreamiest|favorite|favourite)\b"#)
    }

    private static func roundupTown(_ line: String) -> String? {
        let prefix = #"^(?:(?:my |our )?(?:favorite|favourite|best|top) )?(?:\d{1,2} )?"#
        let heading = #"(?:coffee crawl|coffee shops|cafes|coffee spots|where to get coffee|matcha spots)(?: to (?:try|visit))?"#
        let town = #"(?:\s+in|\s*:|\s+·)\s+(.{2,60}?)[.!:]*$"#
        return line.asciiCafe.recipeGroups(prefix + heading + town).first.flatMap(SocialCafeTag.printedTown)
            ?? SocialVenueTimeline.guideHeading(line)
    }

    private static func cafe(line: String, city: String, inRoundup: Bool, coffeeContext: Bool,
                             context: String) -> SocialCafe? {
        let line = line.asciiCafe
        // A numbered guide can introduce the location before the shop.
        // Bind it to this entry only. It is not a city heading for other
        // cards, and a guide title alone cannot name a business.
        if line.contains(where: \.isNumber), line.count <= 170 {
            let fields = line.recipeGroups(#"^(.{2,60}?)\s+(?:cafes?|coffee)(?:\s+(?:shops?|spots?|stops?|guide|walk|tour))?\s+(?:#|no\.?\s*)?\d{1,3}\s*[|:•·–—-]\s*(.{2,72})$"#)
            if fields.count == 2, let town = SocialCafeTag.printedTown(fields[0]),
               city.isEmpty || city.townKey == town.townKey,
               let name = SocialCafeTag.businessLabel(fields[1]), SocialCafeTag.displayName(name),
               SocialCafeTag.isShopName(name), !name.hasRecipeAction {
                var shop = SocialCafe(name: name, city: town)
                shop.tag = .init(street: "", district: "", alternateName: nil, cityOnly: true)
                shop.requiresLocationConfirmation = true
                return shop
            }
        }
        let marker = line.range(of: #"(?i)📍\s*|\b(?:cafe|coffee shop|coffee spot|location)\s*:\s*"#,
                                options: .regularExpression)
        let explicit = marker != nil
        let numbered = #"^(?:\d{1,2}[.)]|\d\uFE0F?\u20E3|[•●▪–—-])\s+"#
        let body = line.replacingOccurrences(of: numbered, with: "", options: .regularExpression)
        let listed = body != line
        let listItem = inRoundup && listed
        var clue = marker.map { String(line[$0.upperBound...]) } ?? body
        clue = String(clue.prefix { $0 != "#" && !$0.unicodeScalars.contains { $0.properties.isEmojiPresentation } }).recipeTrim
        if let end = clue.range(of: #"(?i)\s+(?:is|was|has|had|feels|felt|offers|serves|makes|opened|opens|where|which)\s+|(?<!\bst)(?<!\bmt)(?<!\bft)[.!?]\s+"#,
                                options: .regularExpression) {
            clue = String(clue[..<end.lowerBound])
        }
        clue = clue.trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
        guard !clue.isEmpty, !clue.contains("@"), !clue.recipeContains(#"www\.|://|\d[.,]\d"#) else { return nil }
        if explicit, let start = clue.range(of: " ("), clue.hasSuffix(")") {
            let locality = String(clue[start.upperBound...].dropLast())
            guard locality.components(separatedBy: ",").allSatisfy({
                SocialCafeTag.printedTown($0.recipeTrim) != nil
            }) else { return nil }
            clue = String(clue[..<start.lowerBound]) + ", " + locality
        }
        if !explicit && !listItem && !clue.recipeContains(#"\b(?:cafe|coffee|espresso|roasters|roastery|coffeeshop|coffeehouse|cafeter[ií]a)\b"#) {
            return nil
        }
        var pieces = clue.components(separatedBy: CharacterSet(charactersIn: "|·•∙—–,"))
            .map(\.recipeTrim).filter { !$0.isEmpty }
        if let first = pieces.first {
            let split = first.recipeGroups(#"^(.{1,72}?)\s+(?:in|-)\s+(.{2,60})$"#)
            if !split.isEmpty { pieces.replaceSubrange(0...0, with: split) }
        }
        guard (1...4).contains(pieces.count) else { return nil }
        let title = pieces.removeFirst()
        var order = ""
        if inRoundup, listed || explicit {
            guard !SocialCafeTag.guideProduct(title) else { return nil }
            if !city.isEmpty, let last = pieces.last, SocialCafeTag.guideOrder(last) {
                order = pieces.removeLast()
            }
        }
        let business = SocialCafeTag.businessLabel(title)
        guard let name = business ?? SocialCafeTag.businessLabel(title, labeledStop: true) else { return nil }
        // A generic title can survive in a structured, located stop for
        // manual review only. Never infer a business from a loose mention.
        if business == nil {
            guard !pieces.isEmpty, pieces.allSatisfy({ SocialCafeTag.printedTown($0) != nil }),
                  explicit || listItem || (pieces.count == 1 && !listed && !title.hasRecipeAction)
            else { return nil }
        }
        let shopName = SocialCafeTag.isShopName(name)
        let shopMarker = marker.map { String(line[$0]).recipeContains(#"^(?:cafe|coffee)"#) } == true
        let pinInGuide = inRoundup && explicit && !city.isEmpty && SocialCafeTag.displayName(name)
        guard listItem || shopMarker || pinInGuide || (shopName && (explicit || !pieces.isEmpty)) ||
                (explicit && !pieces.isEmpty && (inRoundup || coffeeContext))
        else { return nil }
        if !inRoundup, !listed, city.isEmpty, pieces.count == 2,
           let visit = SocialVenueTimeline.regionalVisit(context, name: name, town: pieces[0]) { return visit }
        // An unlabeled sentence has no pin or list structure vouching
        // for either field. Never forward its trailing prose as a town.
        if !explicit && !listItem {
            // Without a city heading, every list item must stand on its
            // own as a named shop and locality, never a numbered direction.
            guard SocialCafeTag.displayName(name), !listed || !name.hasRecipeAction,
                  pieces.allSatisfy({ SocialCafeTag.printedTown($0) != nil }) else { return nil }
        } else {
            guard pieces.allSatisfy({ SocialCafeTag.localityLabel($0) != nil }) else { return nil }
        }
        let location = city.isEmpty ? pieces.popLast() ?? "" : city
        if pieces.last?.placeWords == location.placeWords { pieces.removeLast() }
        guard name.placeWords != location.placeWords else { return nil }
        var result = SocialCafe(name: name, city: location, area: pieces.joined(separator: ", "), tip: order)
        if location.isEmpty { result.directoryChecked = true }
        if business == nil || location.isEmpty || pinInGuide || !order.isEmpty || SocialCafeTag.isSetupLabel(name) ||
            (listed && (!inRoundup || !line.recipeContains(#"^\d"#))) || (explicit && !shopMarker && !shopName) ||
            (marker?.lowerBound ?? line.startIndex) != line.startIndex {
            result.requiresLocationConfirmation = true
        }
        return result
    }

    private static func drink(from lines: [String], link: String) -> RecipeImport? {
        var normalized: [String] = []
        var equipment: [String] = []
        var alternatives: [String] = []
        var observed: [String: String] = [:]
        var conflicts: [String] = []
        var part = 0
        for raw in lines {
            var line = raw
            if line.recipeContains(#"^(?:tools?|equipment)\s*:"#) {
                if let tool = line.recipeGroups(#"^(?:tools?|equipment)\s*:\s*(.+)$"#).first {
                    equipment.append(String(tool.prefix(100)))
                }
                continue
            }
            if line.recipeContains(#"^(?:or |variation|alternativ|for a (?:sweeter|milder))"#) {
                alternatives.append(String(line.prefix(180)))
                continue
            }
            let alternative = line.recipeGroups(#"^(.+?)\s*[(]((?:or\s+)?[0-9½¼¾].*(?:milder|sweeter|stronger|optional|less sweet).*)[)]$"#)
            if alternative.count == 2 {
                line = alternative[0]
                alternatives.append(alternative[1])
            }
            let measures = line.recipeGroups(#"^([0-9.]+)\s*(?:fl\s*)?oz\s*[/ (]\s*(\d+)\s*ml[)]?\s+(.+)$"#)
            if measures.count == 3, let ounces = Double(measures[0]), let ml = Double(measures[1]),
               abs(ounces * 29.5735 - ml) <= max(2, ml * 0.04) {
                line = measures[1] + " ml " + measures[2]
            }
            if line.hasSuffix(":"), line.recipeContains(#"(?:syrup|foam|sauce|mix|topping|cream|base|concentrate)\s*:$"#) { part += 1 }
            let item = RecipePortion.parse(line)
            if item.isMeasuredVessel { continue }
            if item.amount != nil {
                let key = String(part) + "|" + item.name.ingredientKey
                if let previous = observed[key], previous != item.quantity {
                    conflicts.append("Check \(item.name). The post mentions \(previous) and \(item.quantity).")
                    continue
                }
                observed[key] = item.quantity
            }
            normalized.append(line)
        }
        var draft = RecipeReader.read(normalized.joined(separator: "\n"), source: link,
                                      recognizesStep: SocialRecipeDrafts.isInstruction)
        guard draft.canSave, !draft.drink.items.isEmpty,
              draft.drink.name.recipeContains(#"\b(latte|iced coffee|coffee|tea|matcha|espresso|chai|cappuccino|cold brew|brew|smoothie|mocha|drink|americano|cortado|macchiato|syrup|foam|mix|sauce|concentrate|cream|topping|frappe|lemonade|tonic)\b"#),
              draft.drink.items.contains(where: { $0.amount != nil }) || (draft.drink.hasMethod && draft.drink.items.count > 1)
        else { return nil }
        draft.asComponent = draft.drink.name.recipeContains(#"\b(syrup|foam|mix|sauce|concentrate|cream|topping)$"#)
        draft.drink.alternatives = alternatives.isEmpty ? nil : Array(alternatives.prefix(8))
        draft.drink.tools = equipment.isEmpty ? nil : Array(equipment.prefix(8))
        for i in draft.components.indices {
            draft.components[i].yield = draft.components[i].yield.replacingOccurrences(
                of: #"(?i)^(makes|yield)\s*:?\s*"#, with: "", options: .regularExpression)
        }
        for conflict in conflicts { draft.warn(conflict) }
        if !draft.drink.hasMethod { draft.warn("The preparation steps are missing.") }
        return draft
    }
}

extension String {
    var hasRecipeAction: Bool {
        recipeContains(#"^(?:mix|add|pour|stir|heat|simmer|steep|whisk|brew|combine|fill|blend|melt|serve|shake)\b"#)
    }
}
#endif
