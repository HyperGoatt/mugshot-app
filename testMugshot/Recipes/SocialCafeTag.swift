#if DEBUG
import Foundation

/// Only the public business clues needed to check an address. A platform
/// place ID, coordinates and the raw address never enter a Mugshot ticket.
struct SocialCafeTag: Codable, Equatable, Sendable {
    let street: String
    let district: String
    let alternateName: String?
    /// The post tagged a city. The business came from a pinned address or
    /// a name on screen, in the caption or in the narration.
    var cityOnly: Bool?

    private static let coffeeTypes: Set<String> = [
        "coffee shop", "cafe", "coffee house", "coffeehouse", "espresso bar",
        "coffee roaster", "coffee roasters", "coffee tea", "coffee tea shop", "cafeteria"
    ]

    static func town(_ location: [String: Any]?, type: Any?) -> String? {
        guard let type = field(type, limit: 50)?.placeWords, ["city", "town", "locality"].contains(type),
              let name = field(location?["name"], limit: 60), !name.recipeContains(#"\d"#),
              !coffeeTypes.contains(name.placeWords) else { return nil }
        return name.asciiCafe
    }

    /// The Reel's own location can omit the category, town or street. Keep
    /// only a business label and bounded address text. An unclassified name
    /// needs a corresponding coffee shop in Maps before it enters a review.
    static func instagram(_ location: [String: Any]?, caption: String) -> (cafe: SocialCafe, needsCheck: Bool)? {
        guard let location, let name = field(location["name"], limit: 72)?.asciiCafe,
              !SocialReader.isCafeCommentary(name),
              !coffeeTypes.contains(name.placeWords), !name.placeWords.isEmpty else { return nil }
        let type = field(location["category_name"] ?? location["category"], limit: 60)?.placeWords ?? ""
        let namedCoffee = name.placeWords.recipeContains(#"\b(cafe|coffee|coffeehouse|roasters|espresso|coffeeshop|kaffee)\b"#)
        let cityTag = ["city", "town", "locality", "neighborhood", "district"].contains(type) ||
            (type.isEmpty && !namedCoffee && (name.placeWords.hasSuffix(" city") ||
                (" " + caption.placeWords + " ").contains(" in " + name.placeWords + " ")))
        if cityTag {
            guard let pinned = pinnedCafe(in: caption, city: name) else { return nil }
            return (pinned, false)
        }
        guard !type.recipeContains(#"\b(city|locality|region|country|state|province|district|neighborhood|hotel|park|airport|residence|home)\b"#) else { return nil }
        var parts: [String: Any] = [:]
        if let json = location["address_json"] as? String, json.utf8.count <= 1024,
           let address = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
            parts = address
        }
        func firstField(_ value: Any?, limit: Int) -> String? {
            guard let raw = value as? String, raw.utf8.count <= 512,
                  !raw.recipeContains(#"[\p{C}]|://|www\.|[<>@#]"#) else { return nil }
            return field(String(raw.prefix { $0 != "," }), limit: limit)
        }
        let city = firstField(location["city"], limit: 60) ?? firstField(parts["city_name"], limit: 60) ?? ""
        guard name.placeWords != city.placeWords else { return nil }
        let street = numberedStreet(firstField(location["address"], limit: 76)) ??
            numberedStreet(firstField(parts["street_address"], limit: 76)) ?? ""
        let needsCheck = !coffeeTypes.contains(type) && !namedCoffee
        // Public Reels frequently supply a name without a category. An
        // unclassified tag is only a temporary Maps query. Never send a
        // bare residential address or a label that declares another use.
        if needsCheck {
            guard type.isEmpty, numberedStreet(name) == nil,
                  !name.placeWords.recipeContains(#"\b(home|residence|apartment|airport|hotel|park|school|hospital|country|region|district)\b"#)
            else { return nil }
        }
        var shop = SocialCafe(name: name, city: city)
        let alias = street.isEmpty || city.isEmpty ? nil : aliasInCaption(caption, for: name)
        shop.tag = Self(street: street, district: "", alternateName: alias)
        shop.requiresLocationConfirmation = true
        return (shop, needsCheck)
    }

    /// The pin and its address must be adjacent. Never borrow a street from
    /// another stop, a hashtag, the creator's profile or the viewer's GPS.
    private static func pinnedCafe(in caption: String, city: String) -> SocialCafe? {
        guard caption.utf8.count <= 8192, caption.contains("📍"),
              caption.asciiCafe.recipeContains(#"\b(cafes?|coffee|espresso|latte|matcha|cappuccino)\b"#),
              caption.filter({ $0 == "📍" }).count == 1 else { return nil }
        let lines = caption.components(separatedBy: .newlines).map(\.recipeTrim)
        guard let i = lines.firstIndex(where: { $0.hasPrefix("📍") }), i + 1 < lines.count,
              let label = field(String(lines[i].dropFirst()), limit: 72)?.asciiCafe,
              label.placeWords != city.placeWords, !coffeeTypes.contains(label.placeWords),
              !SocialReader.isCafeCommentary(label), !label.hasRecipeAction else { return nil }
        var parts = lines[i + 1].components(separatedBy: ",").map(\.recipeTrim)
        guard (1...4).contains(parts.count) else { return nil }
        var first = parts.removeFirst()
        if let number = parts.first, number.recipeContains(#"^\d{1,5}[a-z]?$"#) {
            first += " " + parts.removeFirst()
        }
        guard let street = numberedStreet(field(first, limit: 76)) else { return nil }
        let area = parts.first.flatMap { locality($0, city: city) } ?? ""
        var shop = SocialCafe(name: label, city: city, area: area)
        guard shop.query.utf8.count + street.utf8.count + 2 <= 250 else { return nil }
        shop.tag = Self(street: street, district: "", alternateName: nil, cityOnly: true)
        shop.requiresLocationConfirmation = true
        return shop
    }

    private static func numberedStreet(_ line: String?) -> String? {
        guard let line, line.recipeContains(#"^(?:\d{1,5}[a-z]?\s+.+|.+\s+\d{1,5}[a-z]?)$"#) else { return nil }
        return line
    }

    static func read(_ poi: [String: Any]?, caption: String) -> SocialCafe? {
        guard let poi, let name = field(poi["name"], limit: 72),
              let city = field(poi["city"], limit: 60),
              name.placeWords != city.placeWords, !SocialReader.isCafeCommentary(name),
              let type = field(poi["ttTypeNameTiny"], limit: 50)?.placeWords,
              coffeeTypes.contains(type)
        else { return nil }

        var street = "", area = "", district = ""
        if let address = poi["address"] as? String, address.utf8.count <= 512,
           !address.recipeContains(#"[\p{C}]|://|www\.|[<>@#]"#) {
            let fields = address.split(separator: ",", omittingEmptySubsequences: false)
                .prefix(3).map { String($0).recipeTrim }
            if let first = numberedStreet(field(fields.first, limit: 76)) {
                street = first
                if fields.count > 1, let neighborhood = locality(fields[1], city: city) {
                    area = neighborhood
                }
                if fields.count > 2, let borough = locality(fields[2], city: city) {
                    district = borough
                }
            }
        }
        let alias = street.isEmpty ? nil : aliasInCaption(caption, for: name)
        var shop = SocialCafe(name: name.asciiCafe, city: city, area: area)
        shop.tag = Self(street: street, district: district, alternateName: alias)
        // A tagged business can share its building with another tenant.
        // The user must confirm the actual Maps listing.
        shop.requiresLocationConfirmation = true
        return shop
    }

    private static func field(_ value: Any?, limit: Int) -> String? {
        guard let raw = value as? String, raw.utf8.count <= limit * 4,
              !raw.recipeContains(#"[\p{C}]|www\.|\.com\b"#) else { return nil }
        let text = raw.recipeTrim
        guard (2...limit).contains(text.count),
              text.recipeContains(#"^[\p{L}\d][\p{L}\p{M}\d ’'&.()-]+$"#),
              text.contains(where: \.isLetter) else { return nil }
        return text
    }

    private static func locality(_ value: String, city: String) -> String? {
        guard let part = field(value, limit: 50), !part.recipeContains(#"\d"#),
              part.placeWords != city.placeWords else { return nil }
        return part
    }

    /// A hashtag may name the cafe inside a larger venue. It can corroborate
    /// words already in the tag. Never search for an arbitrary hashtag.
    private static func aliasInCaption(_ caption: String, for name: String) -> String? {
        guard caption.utf8.count <= 8192, caption.contains("#") else { return nil }
        let words = name.asciiCafe.split(separator: " ").map(String.init)
        guard (2...7).contains(words.count), words.last?.placeWords == "cafe" else { return nil }
        let tags = Set(caption.split(separator: "#", omittingEmptySubsequences: false).dropFirst().prefix(32).map {
            String($0.prefix { $0.isLetter || $0.isNumber }).placeWords
        })
        for start in 0..<(words.count - 1) {
            let part = words[start..<(words.count - 1)].joined(separator: " ")
            guard part.placeWords.count >= 4 else { continue }
            let proposed = "Cafe " + part
            if tags.contains(proposed.placeWords.replacingOccurrences(of: " ", with: "")) { return proposed }
        }
        return nil
    }

    func matches(_ place: SocialMapPlace, for cafe: SocialCafe) -> Bool {
        let exact = place.name.placeWords == cafe.name.placeWords
        guard exact || place.name.placeWords == alternateName?.placeWords else { return false }
        if cityOnly == true, street.isEmpty {
            // A town on its own is weaker than a tagged storefront. Do not
            // accept the town as part of a street or a neighboring town.
            return exact && place.coffeeCategory && !cafe.city.isEmpty &&
                place.address.split(separator: ",").dropFirst().contains { String($0).placeWords == cafe.city.placeWords }
        }
        let address = " " + place.address.placeWords + " "
        let inTown = !cafe.city.isEmpty && address.contains(" " + cafe.city.placeWords + " ")
        if street.isEmpty { return exact && (cafe.city.isEmpty ? place.coffeeCategory : inTown) }
        let streetLine = String(place.address.prefix { $0 != "," }).placeWords
        let expected = street.placeWords
        // Maps sometimes expands the street type. Arbitrary prefixes (West,
        // Old, a different building number) can denote a different address.
        let types = ["calle", "calle de", "avenida", "avenida de", "rue", "rue de", "via"]
        guard streetLine == expected || types.contains(where: { streetLine == $0 + " " + expected })
        else { return false }
        if cityOnly == true {
            // Maps can return the borough and an abbreviated postal region
            // instead of the tagged city. Require the written neighborhood
            // when present, as well as a matching coffee shop and number.
            let local = cafe.area.placeWords
            return exact && place.coffeeCategory &&
                (local.isEmpty ? inTown : address.contains(" " + local + " "))
        }
        return inTown || (cafe.city.isEmpty && place.coffeeCategory && exact) ||
            (!district.isEmpty && address.contains(" " + district.placeWords + " "))
    }
}

extension SocialCafe {
    var taggedMatch: SocialMapPlace? {
        guard let tag, !tag.street.isEmpty || tag.cityOnly == true, !city.isEmpty,
              chosen == nil, !confirmedManually, choices.count == 1,
              let place = choices.first, place.valid, tag.matches(place, for: self) else { return nil }
        return place
    }
}

extension SocialCafeTag {
    private static let introduction: NSRegularExpression? = {
        let lead = #"(?:^|\b(?:at|visit|visiting|try|went to|stopped by|welcome to)\s+)"#
        let name = #"((?:cafe|coffeehouse)\s+[\p{L}\d ’'&-]{2,65}?|[\p{L}\d ’'&-]{2,65}?\s+(?:coffee|cafe|roasters|coffeehouse))"#
        let street = #"(?:\s+on\s+[\p{L}\d ’'-]{1,48}?\s+(?:street|st|avenue|ave|road|rd|lane|ln|boulevard|blvd)\.?)?"#
        let town = #"\s+in\s+([\p{L} ’'-]{2,60})(?:[.,!?]|$)"#
        return try? NSRegularExpression(pattern: lead + name + street + town, options: [.caseInsensitive])
    }()

    /// Look for one short shop name. Join subtitle lines within a frame,
    /// never across cuts. Prefer an explicit introduction in the tagged
    /// city over unrelated menu text. Maps must independently confirm it.
    static func cityClue(_ city: String, caption: String, evidence: [SocialEvidence], introductionOnly: Bool = false) -> SocialCafe? {
        var introductions = [String: String]()
        var signs = [String: String]()
        let blocks = [caption] + evidence.prefix(80).map(\.text)
        for block in blocks where block.utf8.count <= 8192 {
            let lines = block.asciiCafe.split(whereSeparator: \.isNewline).prefix(40).map { String($0).recipeTrim }
            for line in lines {
                let label = String(line.prefix { $0 != "#" }).recipeTrim
                if let name = businessName(label) { signs[name.placeWords] = name }
            }
            let text = lines.joined(separator: " ")
            guard text.recipeContains(#"\b(?:cafe|coffee|roasters|coffeehouse)\b"#) else { continue }
            // The location must end the clause, not just occur somewhere
            // else in the video. A subtitle can use regional spelling.
            guard let introduction else { continue }
            let range = NSRange(text.startIndex..., in: text)
            for match in introduction.matches(in: text, range: range) {
                guard let label = Range(match.range(at: 1), in: text),
                      let town = Range(match.range(at: 2), in: text),
                      let name = businessName(String(text[label])),
                      String(text[town]).townKey == city.townKey else { continue }
                introductions[name.placeWords] = name
                if introductions.count > 1 { return nil }
            }
        }
        let candidates = introductions.isEmpty && !introductionOnly ? signs : introductions
        guard candidates.count == 1, let name = candidates.values.first, name.placeWords != city.placeWords else { return nil }
        var cafe = SocialCafe(name: name, city: city)
        cafe.tag = Self(street: "", district: "", alternateName: nil, cityOnly: true)
        cafe.requiresLocationConfirmation = true
        return cafe
    }

    private static func businessName(_ raw: String) -> String? {
        guard let name = field(raw, limit: 72), !coffeeTypes.contains(name.placeWords),
              name.recipeContains(#"^(?:cafe\s+.+|coffeehouse\s+.+|.+\s+(?:coffee|cafe|roasters|coffeehouse))$"#),
              (2...6).contains(name.split(separator: " ").count),
              !name.hasRecipeAction, !SocialReader.isCafeCommentary(name), !name.recipeContains(#"\d[.]\d"#),
              !name.recipeContains(#"\b(?:on|at|in|try|our|your|my|an?|the|and|is|was|new|local|best|cute|cutie|not|iced|hot|fresh|brewed|drip|roasted|menu|order|latte|milk|recipe|shop|tour|vlog|hours|hotel|airport|home)\b"#)
        else { return nil }
        return name
    }
}

extension SocialFindings {
    /// A single tag cannot replace a roundup or introduce a venue into a
    /// recipe. Merge only the same shop, preserving its written order tip.
    mutating func includeTaggedCafe(_ shop: SocialCafe) {
        guard let tag = shop.tag else { return }
        if cafes.isEmpty {
            if recipes.isEmpty { cafes = [shop] }
            return
        }
        let matches = cafes.indices.filter { index in
            let place = cafes[index]
            let name = place.name.placeWords
            let area = place.city.placeWords
            let sameCity = area.isEmpty || area == shop.city.placeWords || area == tag.district.placeWords
            let sameArea = !area.isEmpty && shop.area.agreesWithArea(area)
            let sameStreet = !place.area.isEmpty && place.area.placeWords == tag.street.placeWords
            guard sameCity || sameArea, place.area.isEmpty || sameStreet || shop.area.agreesWithArea(place.area.placeWords) else { return false }
            if name == shop.name.placeWords || name == tag.alternateName?.placeWords { return true }
            // One typo is tolerable only with a separate location clue.
            return cafes.count == 1 && sameArea && name.count >= 8 && name.count <= 80 &&
                name.difference(from: shop.name.placeWords).count <= 2
        }
        guard matches.count == 1, let index = matches.first else { return }
        var merged = shop
        let previous = cafes[index]
        if shop.area.hasSuffix("."), shop.area.agreesWithArea(previous.city.placeWords) {
            merged.area = previous.city
        }
        merged.tip = previous.tip
        cafes[index] = merged
    }
}

extension String {
    fileprivate var townKey: String {
        placeWords.split(separator: " ").map { $0 == "harbour" ? "harbor" : String($0) }.joined(separator: " ")
    }

    var asciiCafe: String {
        precomposedStringWithCanonicalMapping.replacingOccurrences(
            of: #"\b([cC][aA][fF])\u00e9([sS]?)\b"#, with: "$1e$2", options: .regularExpression)
            .replacingOccurrences(of: #"\b([cC][aA][fF])\u00c9([sS]?)\b"#, with: "$1E$2", options: .regularExpression)
    }

    fileprivate func agreesWithArea(_ expanded: String) -> Bool {
        guard !expanded.isEmpty, !isEmpty else { return false }
        if placeWords == expanded { return true }
        // A dotted suffix may be the abbreviated form of a neighborhood.
        let short = placeWords.split(separator: " "), full = expanded.split(separator: " ")
        guard hasSuffix("."), short.count == full.count, short.count >= 2,
              short.dropLast() == full.dropLast(), let a = short.last, let b = full.last,
              a.count >= 2, a.first == b.first, a.last == b.last, a.count < b.count else { return false }
        var rest = b[...]
        for letter in a {
            guard let i = rest.firstIndex(of: letter) else { return false }
            rest = rest[rest.index(after: i)...]
        }
        return true
    }
}
#endif
