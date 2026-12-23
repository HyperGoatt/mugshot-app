#if DEBUG
import Foundation

/// Only the public business clues needed to check an address. A platform
/// place ID, coordinates and the raw address never enter a Mugshot ticket.
struct SocialCafeTag: Codable, Equatable, Sendable {
    let street: String
    let district: String
    let alternateName: String?

    static func read(_ poi: [String: Any]?, caption: String) -> SocialCafe? {
        guard let poi, let name = field(poi["name"], limit: 72),
              let city = field(poi["city"], limit: 60),
              name.placeWords != city.placeWords, !SocialReader.isCafeCommentary(name),
              let type = field(poi["ttTypeNameTiny"], limit: 50)?.placeWords,
              ["coffee shop", "cafe", "coffee house", "coffeehouse", "espresso bar",
               "coffee roaster", "coffee roasters", "coffee tea"].contains(type)
        else { return nil }

        var street = "", area = "", district = ""
        if let address = poi["address"] as? String, address.utf8.count <= 512,
           !address.recipeContains(#"[\p{C}]|://|www\.|[<>@#]"#) {
            let fields = address.split(separator: ",", omittingEmptySubsequences: false)
                .prefix(3).map { String($0).recipeTrim }
            if let first = field(fields.first, limit: 76),
               first.recipeContains(#"^(?:\d{1,5}[a-z]?\s+.+|.+\s+\d{1,5}[a-z]?)$"#) {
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
        let address = " " + place.address.placeWords + " "
        let inTown = !cafe.city.isEmpty && address.contains(" " + cafe.city.placeWords + " ")
        if street.isEmpty { return exact && inTown }
        let streetLine = String(place.address.prefix { $0 != "," }).placeWords
        let expected = street.placeWords
        // Maps sometimes expands the street type. Arbitrary prefixes (West,
        // Old, a different building number) can denote a different address.
        let types = ["calle", "calle de", "avenida", "avenida de", "rue", "rue de", "via"]
        guard streetLine == expected || types.contains(where: { streetLine == $0 + " " + expected })
        else { return false }
        return inTown || (!district.isEmpty && address.contains(" " + district.placeWords + " "))
    }
}

extension SocialCafe {
    var taggedMatch: SocialMapPlace? {
        guard let tag, !tag.street.isEmpty, chosen == nil, !confirmedManually, choices.count == 1,
              let place = choices.first, place.valid, tag.matches(place, for: self) else { return nil }
        return place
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
