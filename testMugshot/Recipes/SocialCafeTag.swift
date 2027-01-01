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
    /// A two-letter suffix printed with a public town is only a local
    /// consistency check. It is never included in the directory query.
    var regionCode: String?

    var validRegion: Bool { regionCode.map { Self.region($0) != nil } ?? true }

    private static func region(_ value: String) -> String? {
        value.utf8.count == 2 && value.utf8.allSatisfy { (65...90).contains($0) } ? value : nil
    }

    private static let countryCodes = Set(Locale.Region.isoRegions.map(\.identifier))

    /// Only compare like codes immediately after the stated town. Never
    /// infer one from the street, district, country or device location.
    /// A missing or spelled-out region is still eligible for review.
    private static func region(in address: String, city: String, forReview: Bool = false) -> String? {
        guard !city.isEmpty, address.utf8.count <= 1200 else { return nil }
        let fields = address.components(separatedBy: ",").map(\.recipeTrim)
        let town = city.townKey
        guard let index = fields.firstIndex(where: { $0.townKey == town }),
              fields.indices.contains(index + 1) else { return nil }
        let parts = fields[index + 1].split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard let first = parts.first, parts.count == 1 ||
                String(parts[1]).recipeContains(#"^(?:\d{4,6}(?:-\d{4})?|[a-z]\d[a-z]\h?\d[a-z]\d)$"#)
        else { return nil }
        guard let code = region(String(first)) else { return nil }
        // A bare final country code is ambiguous in a Maps title. A
        // postcode or a following country gives the code a distinct role.
        // Ambiguity can keep an option visible, never authorize a choice.
        if forReview, parts.count == 1, index + 2 == fields.count, countryCodes.contains(code) { return nil }
        return code
    }

    func permitsRegion(of address: String, city: String, forReview: Bool = false) -> Bool {
        guard let regionCode else { return true }
        guard validRegion else { return false }
        return Self.region(in: address, city: city, forReview: forReview).map { $0 == regionCode } ?? true
    }

    /// Evidence that can clear an address warning has to be more
    /// precise than a search candidate. Only a postcode or a complete,
    /// compatible region field may follow the normalized town.
    func acceptsTownSuffix(_ suffix: String, in line: String, city: String) -> Bool {
        let postal = #"(?:\d{4,6}(?: \d{4})?|[a-z]\d[a-z] ?\d[a-z]\d)"#
        if suffix.isEmpty || suffix.recipeContains("^" + postal + "$") { return true }
        guard let printed = Self.region(in: line, city: city),
              suffix.recipeContains("^" + printed.lowercased() + "(?: " + postal + ")?$") else { return false }
        return regionCode == nil || regionCode == printed
    }

    private static let coffeeTypes: Set<String> = [
        "coffee shop", "cafe", "coffee house", "coffeehouse", "espresso bar",
        "coffee roaster", "coffee roasters", "coffee tea", "coffee tea shop", "cafeteria", "coffee and tea",
        "coffee shops", "cafes", "cafe and coffee shop"
    ]
    private static let foodTypes: Set<String> = ["food and drink", "food and beverage", "food drink"]
    private static let foodService: Set<String> = ["restaurant", "bakery", "bistro"]
    private static let localityTypes: Set<String> = ["city", "town", "locality", "district", "neighborhood", "neighbourhood"]
    private static let generalPlaces: Set<String> = [
        "place and address", "other", "other places", "place", "venue", "point of interest", "local business",
        "business", "county", "state", "province", "region", "country"
    ]

    /// A coffee word in a title does not override an explicit category.
    /// A missing category and a generic food label can be corroborated.
    private static func canRepresentShop(_ category: String, name: String) -> Bool {
        if category.isEmpty || coffeeTypes.contains(category) || foodTypes.contains(category) { return true }
        // A food service venue may operate a distinct coffee shop.
        // Even a matching name needs directory confirmation below.
        return foodService.contains(category) && isShopName(name)
    }

    /// For this post only. A caption repeated from a noncoffee place
    /// label is not independent evidence of a cafe. A separate, actually
    /// named shop inside the venue can still qualify on its own.
    static func incompatibleName(_ location: [String: Any]?, type: Any?) -> String? {
        guard let location, let name = taggedName(location["name"]),
              let category = field(type ?? location["category_name"] ?? location["ttTypeNameTiny"] ??
                location["category"], limit: 60)?.placeWords,
              !localityTypes.contains(category), !generalPlaces.contains(category),
              !foodService.contains(category), !canRepresentShop(category, name: name)
        else { return nil }
        return name
    }

    static func town(_ location: [String: Any]?, type: Any?) -> String? {
        let kind = field(type, limit: 50)?.placeWords ?? ""
        let category = field(location?["category"], limit: 50)?.placeWords
        guard let name = localityLabel(location?["name"]), !SocialReader.isCafeCommentary(name) else { return nil }
        if localityTypes.contains(kind) {
            return name.asciiCafe
        }
        if kind == "place and address" ||
            (category == "place and address" && ["", "county", "other places", "other"].contains(kind)) {
            // A generic address field is never a storefront. Restrict it
            // to a named locality without any street or business label.
            guard (location?["city"] as? String ?? "").recipeTrim.isEmpty,
                  !hasCoffeeContext(name), !name.recipeContains(#"\b(?:street|road|avenue|lane|boulevard|hotel|residence|address|places?|other|visit|follow|presented|located|near|review|guide|best)\b"#)
            else { return nil }
            return name.asciiCafe
        }
        return nil
    }

    /// The Reel's own location can omit the category, town or street. Keep
    /// only a business label and bounded address text. An unclassified name
    /// needs a corresponding coffee shop in Maps before it enters a review.
    static func instagram(_ location: [String: Any]?, caption: String) -> (cafe: SocialCafe, needsCheck: Bool)? {
        guard let location, let name = taggedName(location["name"]),
              !SocialReader.isCafeCommentary(name),
              !coffeeTypes.contains(name.placeWords), !name.placeWords.isEmpty else { return nil }
        let type = field(location["category_name"] ?? location["category"], limit: 60)?.placeWords ?? ""
        let namedCoffee = name.placeWords.recipeContains(#"\b(cafe|coffee|coffeehouse|roasters|espresso|coffeeshop|kaffee)\b"#)
        let cityTag = localityTypes.contains(type) || type == "place and address" ||
            (type.isEmpty && !namedCoffee && (name.placeWords.hasSuffix(" city") ||
                (" " + caption.placeWords + " ").contains(" in " + name.placeWords + " ")))
        if cityTag {
            guard let pinned = pinnedCafe(in: caption, city: name) else { return nil }
            return (pinned, false)
        }
        guard canRepresentShop(type, name: name) else { return nil }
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
        let direct = firstField(location["city"], limit: 60)
        let city = direct ?? firstField(parts["city_name"], limit: 60) ?? ""
        let label = (direct == nil ? parts["city_name"] : location["city"]) as? String
        let code = label.flatMap { Self.region(in: $0, city: city) }
        guard name.placeWords != city.placeWords else { return nil }
        let street = numberedStreet(firstField(location["address"], limit: 76)) ??
            numberedStreet(firstField(parts["street_address"], limit: 76)) ?? ""
        let needsCheck = !coffeeTypes.contains(type) && (!type.isEmpty || !namedCoffee)
        // Public Reels frequently supply a name without a category. An
        // unclassified tag is only a temporary Maps query. Never send a
        // bare residential address or a label that declares another use.
        if needsCheck && !suitableForLookup(name) { return nil }
        let postal = postalAddress(location["address"] ?? parts["street_address"], street: street)
        var shop = SocialCafe(name: name, city: city)
        if let postal, code == nil || postal.region == code { shop.city = postal.town }
        let alias = street.isEmpty || city.isEmpty ? nil : aliasInCaption(caption, for: name)
        shop.tag = Self(street: street, district: "", alternateName: alias, regionCode: code ?? postal?.region)
        shop.requiresLocationConfirmation = true
        return (shop, needsCheck)
    }

    /// The pin and its address must be adjacent. Never borrow a street from
    /// another stop, a hashtag, the creator's profile or the viewer's GPS.
    private static func pinnedCafe(in caption: String, city: String) -> SocialCafe? {
        guard caption.utf8.count <= 8192, caption.contains("📍"), SocialVenueTimeline.publicAddressContext(caption),
              caption.asciiCafe.recipeContains(#"\b(cafes?|coffee|espresso|latte|matcha|cappuccino)\b"#),
              caption.filter({ $0 == "📍" }).count == 1 else { return nil }
        let lines = caption.components(separatedBy: .newlines).map(\.recipeTrim)
        guard let i = lines.firstIndex(where: { $0.hasPrefix("📍") }), i + 1 < lines.count,
              let label = businessLabel(String(lines[i].dropFirst()), corroborated: true),
              label.placeWords != city.placeWords, !label.recipeContains(#"\b(?:private|home|my|personal|family|address)\b"#)
        else { return nil }
        var parts = lines[i + 1].components(separatedBy: ",").map(\.recipeTrim)
        guard (1...5).contains(parts.count),
              let street = takeStreet(from: &parts), parts.allSatisfy({ printedTown($0) != nil })
        else { return nil }
        let area = parts.first.flatMap { $0.townKey == city.townKey ? nil : printedTown($0) } ?? ""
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

    /// Keep a comma-separated house number with the street, never with
    /// the district. An address in free text needs an explicit road type
    /// or a proper street title and a separate, well-formed locality.
    static func takeStreet(from parts: inout [String], explicit: Bool = false) -> String? {
        guard let first = parts.first else { return nil }
        var street = first
        var count = 1
        if parts.count >= 2, parts[1].recipeContains(#"^\d{1,5}[a-z]?$"#) {
            street += " " + parts[1]
            count += 1
        }
        let locality = !explicit && parts.count > count && printedTown(parts[count]) != nil
        guard let street = printedStreet(street, locality: locality) else { return nil }
        parts.removeFirst(count)
        return street
    }

    private static let streetLine: NSRegularExpression? = {
        let number = #"\d{1,5}[a-z]?"#
        let word = #"(?:[\p{L}][\p{L}\p{M}’'.-]*|\d{1,3}(?:st|nd|rd|th))"#
        let title = word + "(?: " + word + "){0,5}"
        let suffix = #"(?:street|st|road|rd|ave|avenue|blvd|boulevard|drive|dr|lane|ln|way|court|ct|place|pl|highway|hwy)\.?(?: (?:n|s|e|w|nw|ne|sw|se))?"#
        let prefix = #"(?:calle|avenida|rue|via)"#
        let street = "(?:" + title + " " + suffix + "|" + prefix + " " + title + ")"
        return try? NSRegularExpression(pattern: "^(?:" + number + " " + street + "|" + street + " " + number + ")$",
                                        options: [.caseInsensitive])
    }()

    private static func printedStreet(_ text: String, locality: Bool) -> String? {
        guard let line = field(text, limit: 76),
              !line.recipeContains(#"[.]\p{L}{2,}\b|\b(?:private|house|household|apartment|apt|home|residence|milk|sugar|cups?|tsp|tbsp|ml|oz|menu|follow|sponsor|contact|call|text|phone|dm|mobile|order|work|hotel|school)\b"#)
        else { return nil }
        if streetLine?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil { return line }
        guard locality else { return nil }
        let title = line.replacingOccurrences(of: #"(?i)^\d{1,5}[a-z]?\s+|\s+\d{1,5}[a-z]?$"#,
                                               with: "", options: .regularExpression)
        guard title != line, !line.recipeContains(#"^\d{1,5}[a-z]?\s+.+\s+\d{1,5}[a-z]?$"#),
              !title.contains(where: \.isNumber), businessLabel(title) != nil,
              !hasCoffeeContext(title), !title.hasRecipeAction,
              !title.recipeContains(#"\b(?:my|me|us|you|stop|try|open|daily|free|now|download|address|family|friend|lobby|message|first|next)\b"#),
              title.split(separator: " ").allSatisfy({
                $0.first?.isUppercase == true || ["de", "del", "la", "los", "las", "du", "des", "do", "da", "dos", "das", "di", "dei", "della", "van", "der"].contains($0)
              })
        else { return nil }
        return line
    }

    /// A missing category or a broad hospitality category is not evidence
    /// that the venue sells coffee. This route only proposes a Maps check.
    static func venueToCheck(_ poi: [String: Any]?, caption: String) -> SocialCafe? {
        guard let poi, let name = taggedName(poi["name"]), suitableForLookup(name) else { return nil }
        let type = field(poi["ttTypeNameTiny"] ?? poi["category"] ?? "", limit: 50)?.placeWords ?? ""
        guard canRepresentShop(type, name: name),
              coffeeTypes.contains(type) || isShopName(name) || hasCoffeeContext(caption) else { return nil }
        let city = localityLabel(poi["city"]) ?? ""
        guard name.placeWords != city.placeWords else { return nil }
        return business(poi, name: name, city: city, caption: caption)
    }

    private static func suitableForLookup(_ name: String) -> Bool {
        numberedStreet(name) == nil && !coffeeTypes.contains(name.placeWords) && !SocialReader.isCafeCommentary(name) &&
            !name.placeWords.recipeContains(#"\b(home|residence|apartment|airport|hotel|park|school|hospital|country|region|district)\b"#)
    }

    static func read(_ poi: [String: Any]?, caption: String) -> SocialCafe? {
        guard let poi, let name = taggedName(poi["name"]),
              let city = field(poi["city"], limit: 60),
              name.placeWords != city.placeWords, !SocialReader.isCafeCommentary(name), !coffeeTypes.contains(name.placeWords),
              let type = field(poi["ttTypeNameTiny"], limit: 50)?.placeWords,
              coffeeTypes.contains(type)
        else { return nil }
        return business(poi, name: name, city: city, caption: caption)
    }

    /// A platform field can name a neighboring municipality. Only a complete
    /// numbered storefront with its own town, region and postcode can supply
    /// a postal town. Never take one from an unrelated caption or viewer.
    private static func postalAddress(_ raw: Any?, street: String) -> (town: String, region: String)? {
        guard !street.isEmpty, let line = raw as? String, line.utf8.count <= 512,
              !line.recipeContains(#"[\p{C}]|://|www\.|[<>@#]"#) else { return nil }
        let fields = line.components(separatedBy: ",").map(\.recipeTrim)
        guard (3...4).contains(fields.count), streetKey(fields[0]) == streetKey(street),
              let town = localityLabel(fields[1]),
              fields[2].recipeContains(#"^[A-Z]{2}\h+(?:\d{5}(?:-\d{4})?|[A-Z]\d[A-Z]\h?\d[A-Z]\d)$"#),
              let code = region(in: line, city: town),
              SocialCafe.isPostalRegion(code) else { return nil }
        return (town, code)
    }

    private static func business(_ poi: [String: Any], name: String, city: String, caption: String) -> SocialCafe {
        var street = "", area = "", district = ""
        var code: String?
        if let address = poi["address"] as? String, address.utf8.count <= 512,
           !address.recipeContains(#"[\p{C}]|://|www\.|[<>@#]"#) {
            let fields = address.split(separator: ",", omittingEmptySubsequences: false)
                .prefix(3).map { String($0).recipeTrim }
            if let first = numberedStreet(field(fields.first, limit: 76)) {
                street = first
                code = Self.region(in: address, city: city)
                if fields.count > 1, let neighborhood = locality(fields[1], city: city) {
                    area = neighborhood
                }
                if fields.count > 2, fields[2] != code, let borough = locality(fields[2], city: city) {
                    district = borough
                }
            }
        }
        let alias = street.isEmpty || city.isEmpty ? nil : aliasInCaption(caption, for: name)
        let postal = postalAddress(poi["address"], street: street)
        if let postal {
            code = postal.region
            // The second field already supplies the postal town.
            area = ""
            district = ""
        }
        var shop = SocialCafe(name: name.asciiCafe, city: postal?.town ?? city, area: area)
        shop.tag = Self(street: street, district: district, alternateName: alias, regionCode: code)
        // A tagged business can share its building with another tenant.
        // The user must confirm the actual Maps listing.
        shop.requiresLocationConfirmation = true
        return shop
    }

    private static func taggedName(_ value: Any?) -> String? {
        guard let raw = value as? String, raw.utf8.count <= 288, raw.count <= 72,
              !raw.recipeContains(#"\d(?:[- .]?\d){5,}|[\p{C}]|[.]\p{L}{2,}\b"#) else { return nil }
        let words = raw.components(separatedBy: ",")
        guard words.count <= 3, words.allSatisfy({ field($0, limit: 72) != nil }) else { return nil }
        return raw.recipeTrim.asciiCafe
    }

    /// Public POIs sometimes put a phone number or a web address in the
    /// street field. Reject the affected field before a clue can be kept
    /// or searched. Keep short house numbers and numbered street names.
    private static let contact = try? NSRegularExpression(
        pattern: #"[\p{C}@＠]|://|\bwww\.|\b[\p{L}\d_-]+\.\p{L}{2,}\b|\b(?:tel|phone|fax|mobile|call|text|contact|whatsapp)\b[\h:().+\p{Pd}]*\d|(?<!\d)\d(?:[\h()./·+\p{Pd}]*\d){6}(?!\d{0,2}(?:st|nd|rd|th)\b)"#,
        options: [.caseInsensitive])

    /// Older tickets can also contain a street in the name or alias.
    /// Keep genuine shop numbers while rejecting address-shaped fields.
    static func containsStreet(_ name: String) -> Bool {
        guard name.contains(where: \.isNumber) else { return false }
        guard let streetLine else { return true }
        return name.split(whereSeparator: { ",|·•–—".contains($0) }).contains { part in
            let value = String(part).recipeTrim
            return streetLine.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil ||
                value.recipeContains(#"\b\d{1,5}[a-z]?\h+[^,]{1,60}\b(?:street|st|road|rd|ave|avenue|drive|dr|lane|ln|blvd|boulevard|court|ct|way|place|pl|highway|hwy)\b"#)
        }
    }

    static func safeDirectoryText(_ text: String) -> Bool {
        guard let contact, !text.isEmpty, text.utf8.count <= 1000 else { return false }
        return contact.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) == nil
    }

    // A creator may explain an address in another part of the post.
    // Do not treat an ordinary at-home recipe or the speaker's city as
    // a warning. Require explicit ownership, privacy or a direct refusal.
    private static let privateAddress = try? NSRegularExpression(
        pattern: #"\b(?:(?:private|personal|home|residential|mailing|shipping|billing|my)\s+(?:street\s+|home\s+)?address|(?:address|location)\s+is\s+(?:private|personal)|(?:do\s+not|don['’]t|never)\s+(?:post|publish|share|save|show)\s+(?:(?:the|that|this|my|our|home)\s+){0,2}(?:address|location))\b"#,
        options: [.caseInsensitive])
    private static let withheldPlace: NSRegularExpression? = {
        // A guide can withhold a whole list. Read across line breaks in
        // subtitles and cards, without treating a reminder to save a post
        // or a mention of private seating as a request to hide it.
        let article = #"(?:(?:all|any|either|both|each|one|some)(?:\s+of)?\s+)?(?:(?:this|that|these|those|the|its|our|my|their|your)\s+)?(?:(?:exact|actual|precise|specific|street)\s+)?"#
        let detail = #"(?:addresses|address|locations?|names?|coordinates?|geotags?)"#
        let place = #"(?:places?|addresses|address|locations?|spots?|stops?|venues?|stores?|shops?|coffee\s+(?:shops?|stops?|spots?)|coffeehouses?|caf(?:e\u0301?|\u00e9)s?)"#
        let subject = article + place + #"(?:['’]s?)?(?:\s+"# + detail + ")?"
        let status = #"(?:private|confidential|(?:a\s+)?secrets?|off\s+the\s+map|undisclosed)"#
        let verb = #"(?:post|publish|share|save|show|tag|geotag|name|disclose|reveal|list|add|pin|map|locate|identify)"#
        let request = #"(?:(?:do\s+not|don['’]?t|never)\s+(?:publicly\s+)?"# + verb +
            #"(?:\s+(?:or|and)\s+"# + verb + #")?|omit|hide|withhold)"#
        let target = "(?:" + subject + "|" + article + detail + #"(?:\s+of\s+"# + subject + ")?)"
        let alternatives = [
            #"(?:keep|leave)\s+"# + target + #"\s+"# + status,
            subject + #"\s+(?:(?:is|are|stays?|remains?)\s+"# + status +
                #"|(?:(?:was|were|is|are|has\s+been|have\s+been)\s+)?(?:intentionally\s+)?(?:withheld|omitted|redacted|removed))"#,
            #"(?:(?:this|that|it)\s+is|(?:these|those|they)\s+are)\s+(?:a\s+)?(?:private|confidential)\s+"# + place,
            request + #"\s+"# + target,
            #"no\s+(?:compartas?|publiques?|reveles?)\s+(?:(?:las?|los?|estas?|estos?)\s+)?(?:ubicaci[oó]n|ubicaciones|direcci[oó]n|direcciones|lugares?|nombres?)"#,
            #"n[aã]o\s+(?:divulgue|publique|compartilhe)\s+(?:(?:os?|as?)\s+)?(?:endere[cç]os?|localiza[cç](?:[aã]o|[oõ]es)|nomes?)"#,
            #"ne\s+(?:partagez?|publiez?|r[eé]v[eé]lez?)\s+pas\s+(?:(?:les?|la|ces|cette)\s+|l['’])?(?:adresses?|lieux?|emplacements?|noms?)"#,
            #"non\s+(?:pubblicare|condividere|rivelare)\s+(?:(?:gli|la|le|i)\s+|l['’])?(?:indirizz[oi]|posizion[ei]|nom[ei])"#
        ]
        return try? NSRegularExpression(pattern: #"\b(?:"# + alternatives.joined(separator: "|") + #")\b"#, options: .caseInsensitive)
    }()
    private static let privateBuilding = try? NSRegularExpression(
        pattern: #"\b(?:private|personal)\s+(?:residence|house|apartment|home)(?!\s+(?:coffee|cafe|espresso))\b"#,
        options: [.caseInsensitive])
    private static let residence = try? NSRegularExpression(
        pattern: #"(?:^|[.!?]\s+)\h*(?:[🏠🏡]|(?:(?:this|that|it|here)(?:['’]s|\s+is)\s+)?(?:where\s+(?:i|we)\s+live|(?:my|our|his|her|their)\s+(?:(?:new|old|own|actual)\s+)?(?:home|house|apartment|residence|address)))\h*(?=$|[.:,!?]|\d)"#,
        options: [.caseInsensitive, .anchorsMatchLines])

    enum AddressNotice { case none, possibleReference, withheld }

    static func hasPrivateAddress(_ caption: String, evidence: [SocialEvidence]) -> Bool {
        addressNotice(caption, evidence: evidence) != .none
    }

    static func addressNotice(_ caption: String, evidence: [SocialEvidence]) -> AddressNotice {
        guard let privateAddress, let withheldPlace, let privateBuilding, let residence,
              SocialEvidence.withinNoticeLimit(caption, evidence) else { return .withheld }
        let text = ([caption] + evidence.map(\.text)).joined(separator: "\n")
        let range = NSRange(text.startIndex..., in: text)
        if privateAddress.firstMatch(in: text, range: range) != nil ||
            withheldPlace.firstMatch(in: text, range: range) != nil { return .withheld }
        let building = privateBuilding.firstMatch(in: text, range: range) != nil
        guard building || residence.firstMatch(in: text, range: range) != nil else { return .none }
        // A residence label in an image cannot qualify as a street. A
        // separate spoken visit can still identify a public shop when the
        // post has neither an address nor a written or spoken warning.
        if building {
            let authored = ([caption] + evidence.filter { $0.kind == .speech }.map(\.text))
                .joined(separator: "\n")
            if privateBuilding.firstMatch(in: authored, range: NSRange(authored.startIndex..., in: authored)) != nil {
                return .withheld
            }
        }
        // Use the address parser itself so a separated house number or
        // international street title cannot bypass a residence warning.
        let fields = text.split { $0.isNewline || ",|·•—–:📍📌".contains($0) }.map { String($0).recipeTrim }
        var firstStreet: String?
        for i in fields.indices where fields[i].contains(where: \.isNumber) {
            // A separate number may belong to the residence even if
            // public street syntax cannot be established for it.
            if building, privateBuilding.firstMatch(in: fields[i], range: NSRange(fields[i].startIndex..., in: fields[i])) == nil {
                return .withheld
            }
            for start in max(0, i - 1)...i {
                var parts = Array(fields[start...].prefix(3))
                var printed = takeStreet(from: &parts)
                // A sign may introduce a street with prose. Check that
                // numbered part as well before dismissing a reference to
                // a residence. Never use this substring as a search.
                if printed == nil, start == i, let number = fields[i].firstIndex(where: \.isNumber),
                   fields[i][..<number].last?.isWhitespace == true {
                    parts[0] = String(fields[i][number...])
                    // A numbered phrase in prose is weak evidence.
                    // Require street syntax here, never a guessed
                    // locality borrowed from another OCR line.
                    printed = takeStreet(from: &parts, explicit: true)
                }
                guard let street = printed else { continue }
                let key = streetKey(street)
                guard !building, firstStreet == nil || firstStreet == key else { return .withheld }
                firstStreet = key
            }
        }
        // A spoken pointer to a number may accompany an abbreviated
        // street or an unreadable town. Even when the address parser
        // abstains, require a timed, matching sign before a suggestion.
        let pointer = text.recipeContains(#"\btheir\h+address\b"#) &&
            text.recipeContains(#"(?:^|\s)\d{1,5}[a-z]?\h+\p{L}[\p{L}\p{M} .’'-]{0,64},\h*\p{L}"#)
        guard firstStreet != nil || pointer else { return .none }
        // A speaker pointing at a sign is different from giving out a
        // second address. A neutral pointer still blocks discovery until
        // the full movie independently corroborates the business tag.
        guard !text.recipeContains(
            #"\b(?:home|house|live[sd]?\s+at|apartment|residence|residential|roommate|personal|private|mailing|shipping|billing)\b|\baddress\h*[.:,–—-]?\h*\d"#)
        else { return .withheld }
        // A spoken line can also appear in a published subtitle.
        // Every reference must qualify, including the last one.
        var rest = range
        for _ in 0..<12 {
            guard let hit = residence.firstMatch(in: text, options: .withoutAnchoringBounds, range: rest)
            else { return .possibleReference }
            guard let span = Range(hit.range, in: text),
                  String(text[span]).placeWords.hasSuffix("their address") else { return .withheld }
            rest = NSRange(location: NSMaxRange(hit.range), length: range.length - NSMaxRange(hit.range))
        }
        return .withheld
    }

    private static func field(_ value: Any?, limit: Int) -> String? {
        guard let raw = value as? String, raw.utf8.count <= limit * 4,
              safeDirectoryText(raw) else { return nil }
        let text = raw.recipeTrim
        guard (2...limit).contains(text.count),
              text.recipeContains(#"^[\p{L}\d][\p{L}\p{M}\d ’'&.()-]+$"#),
              text.contains(where: \.isLetter) else { return nil }
        return text
    }

    /// In a guide the creator can put a short order where a district
    /// would normally appear. It can be kept as a tip, never a search term.
    static func guideOrder(_ value: String) -> Bool {
        guard value.utf8.count <= 64 else { return false }
        let size = #"(?:(?:iced|hot|large|small|double|single|oat|milk|vanilla|almond|coconut|decaf|honey|caramel|dirty|matcha|chai)\h+){0,3}"#
        let drink = #"(?:latte|cappuccino|americano|espresso(?:\h+tonic)?|cortado|flat\h+white|cold\h+brew|mocha|macchiato|matcha|chai|pour[- ]over|drip\h+coffee)"#
        return value.recipeContains(#"^(?:(?:try|order|my order|we got)\h*:?\h+)?"# + size + drink + #"[.!]?\z"#)
    }

    static func guideProduct(_ value: String) -> Bool {
        // Preserve proper business titles ending in a word like “Beans”.
        // A product description following the name is a different claim.
        guideOrder(value) || value.range(of: #"\h(?:beans?|blend|grounds|roast profile|roasted beans|coffee pods?|coffee capsules?|syrup)\z"#,
                                         options: .regularExpression) != nil
    }

    static func hasCoffeeContext(_ text: String) -> Bool {
        text.utf8.count <= RecipeReader.limit && text.asciiCafe.recipeContains(
            #"\b(?:cafes?|coffee(?:house|shop)?s?|roaster(?:s|y)?|(?:cappuccino|capuchino|espresso|cold brew|latte|matcha|cortado|flat white)s?|kaffee|cafeter[ií]as?)\b"#)
    }

    static func isShopName(_ name: String) -> Bool {
        if name.asciiCafe.recipeContains(#"^(?:(?:cafe|coffeehouse|cafeter[ií]a|kaffee) .+|.+ (?:cafe|coffee(?: shop| house| bar| room| co(?:mpany|\.)?| & tea)?|coffeeshop|coffeehouse|roasters|roastery|espresso bar))$"#) {
            return true
        }
        // Espresso is also a menu item. Only a distinctive printed
        // trade name can qualify. A category alone or a drink cannot.
        guard name.recipeContains(#"^.+ espresso$"#), displayName(name),
              !name.hasRecipeAction, !name.contains(where: \.isNumber),
              !name.recipeContains(#"\b(?:an?|the|my|our|your|new|iced|hot|cold|best|fresh|single|double|triple|one|two|three|shot|shots|oat|milk|vanilla|caramel|brown|sugar|honey|almond|hazelnut|mocha|chocolate|decaf|shaken|roast|coffee|how|making|brewing|perfect|order|try)\b"#)
        else { return false }
        return true
    }

    static func displayName(_ text: String) -> Bool {
        let words = text.split(separator: " ")
        guard (1...7).contains(words.count), text.first?.isUppercase == true else { return false }
        return words.allSatisfy {
            $0.first?.isUppercase == true || ["&", "the", "of", "and", "de", "del", "la", "le", "y"].contains($0)
        }
    }

    static func localityLabel(_ value: Any?) -> String? {
        guard let label = field(value, limit: 60), !coffeeTypes.contains(label.placeWords),
              label.split(separator: " ").count <= 6, !label.recipeContains(#"\d|[.]\p{L}{2,}\b"#),
              !label.recipeContains(#"^town$|\b(?:(?<!['’])an?|my|our|your|i|they|we|you|it|this|that|there|like|could|would|for|with|at|in|and then|home|kitchen|glass|cup|mug|recipe|morning|today|coffee|is|was|also|went)\b"#)
        else { return nil }
        return label.asciiCafe
    }

    private static func splitStores(_ label: String) -> (String, String)? {
        guard let join = label.range(of: " and ", options: .caseInsensitive) else { return nil }
        let left = String(label[..<join.lowerBound]), right = String(label[join.upperBound...])
        return isShopName(left) && isShopName(right) ? (left, right) : nil
    }

    /// Household, menu and schedule words do not distinguish a storefront
    /// on their own. A separately heard and printed title can contain one
    /// if it includes a distinctive name as well. Maps still has to agree.
    private static let routineWords: Set<String> = [
        "today", "morning", "breakfast", "brew", "routine", "business", "their", "his", "her", "my", "our", "other",
        "opening", "operation", "open", "hours", "daily", "shop", "coffee", "cafe"
    ]

    // A pin or a heading on a room tour can describe the owner's setup.
    // Only a wholly generic label needs more evidence. Distinctive trade
    // names can contain the same words.
    private static let setupCues: Set<String> = [
        "my", "our", "his", "her", "their", "home", "kitchen", "office", "dorm",
        "diy", "setup", "makeover", "renovation", "remodel", "restock", "decor"
    ]
    private static let setupObjects: Set<String> = [
        "coffee", "espresso", "cafe", "station", "corner", "counter", "nook", "cart", "setup"
    ]
    private static let setupWords = setupCues.union(setupObjects).union([
        "the", "new", "little", "tiny", "mini", "compact", "cozy", "cosy", "own",
        "dining", "room", "morning", "breakfast", "bar", "barista"
    ])

    static func isSetupLabel(_ name: String) -> Bool {
        let words = Set(name.placeWords.split(separator: " ").map(String.init))
        return words.count > 1 && words.isSubset(of: setupWords) &&
            !words.isDisjoint(with: setupCues) && !words.isDisjoint(with: setupObjects)
    }

    private static let genericLabels: [Set<String>] = [
        ["one", "two", "three", "single", "double", "big", "small", "large", "shop", "coffee", "cafe", "milk",
         "tea", "latte", "iced", "hot", "fresh", "freshly", "ground", "homemade", "fancy", "beautiful", "perfect",
         "cup", "oat", "drip", "takeaway", "to", "go"],
        ["home", "house", "sweet", "kitchen", "coffee", "cafe", "cup", "go", "going", "back", "counter"]
    ]

    /// A label must already be isolated from the post. Reject contacts,
    /// promotions, prices, directions and generic orders even on a pin.
    static func businessLabel(_ raw: String, corroborated: Bool = false, labeledStop: Bool = false) -> String? {
        guard let name = field(raw, limit: 72)?.asciiCafe,
              !coffeeTypes.contains(name.placeWords), name.split(separator: " ").count <= 7,
              !name.recipeContains(#"^\(?\d{1,2}[.)]\h+"#),
              !SocialReader.isCafeCommentary(name), !name.hasRecipeAction || displayName(name),
              !name.recipeContains(#"^\d+\s|\s+\d{1,5}[a-z]?$|\d[.]\d|[.]\p{L}{2,}\b|\d(?:[- .]?\d){5,}"#),
              !name.recipeContains(#"^(?:number |(?:one|two|three|four|five|six|seven|eight|nine|ten) ).*\b(?:street|lane|drive|road|avenue|place|boulevard)$"#),
              !name.recipeContains(#"\b(?:located|location|presented|sponsored|review|near|inside|outside|featured|recommended|available)\b"#),
              !name.recipeContains(#"\b(?:cocktails?|hotel|restaurant|nightclub|pub|residence|airport|school|apartment|private|download|coupon|discount|link|tap|click|follow|subscribe|comment|code|order|menu|price|recipe|open (?:daily|now)|closed|video|vlog|contact|call|phone|directions|delivery)\b"#),
              !name.recipeContains(#"\b(?:on|at|in|en|try|your|is|was|has|had|we|you|our new|best|worth|cute|great|not|iced|hot|fresh|brewed|roasted|latte|oz|ml|tsp|tbsp)\b"#),
              !name.recipeContains(#"^(?:(?:the|my|our|a|an|this|new|local|good|specialty|delicious|nice|more) )*(?:coffee(?: shop)?|cafe|espresso|roasters|matcha|tea|spot|drink|place|stop|shop)$"#),
              !name.recipeContains(#"^(?:an?|every|each|stop|to|visit(?:ed|ing)?|welcome|went|save|first|next|watch|please|today|come|love this|(?:my|our|your) go-to)\b"#),
              splitStores(name) == nil,
              !name.recipeContains(#"\bbar\b"#) || name.recipeContains(#"\b(?:espresso|coffee) bar$"#),
              !name.recipeContains(#"^(?:it|this|there|here|that|he|she|who|what|where|coffee bar|espresso bar)$"#)
        else { return nil }
        // Stronger filters protect inferred searches. A capitalized shop
        // title on its own labeled stop can contain ordinary schedule or
        // household words. Keep the menu and address filters in both paths.
        let explicitTitle = labeledStop && !corroborated && displayName(name) && isShopName(name)
        if corroborated || hasCoffeeContext(name) {
            let components = Set(name.placeWords.split(separator: " ").map(String.init))
                .subtracting(["the", "of", "and", "a", "an"])
            guard !corroborated || !name.hasRecipeAction,
                  explicitTitle || !name.recipeContains(#"(?:['’]s|\b(?:my|our|family|private)) (?:home|house|kitchen)\b"#),
                  explicitTitle || !components.isSubset(of: routineWords),
                  !genericLabels.contains(where: { components.isSubset(of: $0) })
            else { return nil }
        }
        if !corroborated, name.recipeContains(#"\b(?:gallery|museum|workshop|gifts?|gift shop|boutique|theat(?:er|re)|art cent(?:er|re)|university|college)$"#),
                  !isShopName(name) {
            // A coffee break at an institution doesn't identify a cafe.
            // Independently verified brands can contain these words.
            return nil
        }
        if name.recipeContains(#"\b(?:home|hours|drip|milk|cup)\b"#) {
            guard corroborated, name.contains(" "), displayName(name) else { return nil }
        }
        return name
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

    /// Permit house number first or last and expand the final street
    /// type. A directional, suite or other number remains significant.
    static func streetKey(_ value: String) -> String {
        let types = ["st": "street", "rd": "road", "ave": "avenue", "blvd": "boulevard",
                     "ln": "lane", "dr": "drive", "ct": "court", "pl": "place", "hwy": "highway"]
        var parts = value.placeWords.split(separator: " ").map(String.init)
        if parts.count >= 2, let last = parts.last, last.first?.isNumber == true,
           last.recipeContains(#"^\d{1,5}[a-z]?$"#),
           !value.recipeContains(#"\b(?:apt|suite|unit|floor|room|building|block)\b"#),
           !parts.dropLast().contains(where: { $0.contains(where: \.isNumber) }) {
            parts.removeLast()
            parts.insert(last, at: 0)
        }
        if parts.count >= 2, let last = parts.last, let full = types[last] { parts[parts.count - 1] = full }
        return parts.joined(separator: " ")
    }

    func matches(_ place: SocialMapPlace, for cafe: SocialCafe, forReview: Bool = true) -> Bool {
        guard permitsRegion(of: place.address, city: cafe.city, forReview: forReview) else { return false }
        let exact = place.name.placeWords == cafe.name.placeWords
        if !cafe.area.isEmpty, cityOnly == true || street.isEmpty || district.isEmpty,
           let neighborhood = place.district, neighborhood.townKey != cafe.area.townKey { return false }
        if cityOnly == true, street.isEmpty {
            // A town on its own is weaker than a tagged storefront. Do not
            // accept the town as part of a street or a neighboring town.
            if regionCode != nil, let town = place.locality, town.townKey != cafe.city.townKey { return false }
            return exact && place.coffeeCategory && place.hasLocality(cafe.city.placeWords) &&
                (cafe.area.isEmpty || place.hasLocality(cafe.area.placeWords))
        }
        let inTown = place.hasLocality(cafe.city.placeWords)
        if street.isEmpty {
            return exact && (cafe.city.isEmpty ? place.coffeeCategory : inTown) &&
                (cafe.area.isEmpty || place.hasLocality(cafe.area))
        }
        let streetLine = Self.streetKey(String(place.address.prefix { $0 != "," }))
        let expected = Self.streetKey(street)
        // Maps sometimes expands the street type. Arbitrary prefixes (West,
        // Old, a different building number) can denote a different address.
        let types = ["calle", "calle de", "avenida", "avenida de", "rue", "rue de", "via"]
        guard streetLine == expected || types.contains(where: { streetLine == Self.streetKey($0 + " " + street) })
        else { return false }
        if cityOnly == true {
            // A street inferred from the post is weaker than a tagged
            // storefront. A matching district cannot override another city.
            let local = cafe.area.placeWords
            return exact && place.coffeeCategory && inTown &&
                (place.locality == nil || place.locality?.townKey == cafe.city.townKey) &&
                (local.isEmpty || place.hasLocality(local))
        }
        if !exact && place.name.placeWords != alternateName?.placeWords {
            // A provider may append its own category to a storefront name.
            // This is safe only at that numbered street in that same town.
            guard inTown, place.coffeeCategory, streetLine == expected, expected.contains(where: \.isNumber)
            else { return false }
            let short = place.name.placeWords
            return short.count >= 4 && !Self.coffeeTypes.contains(short) &&
                ["coffee shop", "cafe", "coffee"].contains { cafe.name.placeWords == short + " " + $0 }
        }
        return inTown || (cafe.city.isEmpty && place.coffeeCategory && exact) ||
            place.hasLocality(district.placeWords)
    }
}

extension SocialCafe {
    /// A later card can narrow an existing result even when it has no
    /// street to add. Recheck cached choices without disturbing an edit.
    mutating func includeRegion(from other: SocialCafe) {
        guard !confirmedManually, selectedID == nil, tag != nil, tag?.regionCode == nil,
              !city.isEmpty, city.townKey == other.city.townKey,
              let code = other.tag?.regionCode else { return }
        tag?.regionCode = code
        if hasAddressToReview { resolve(choices + [differentDistrict].compactMap { $0 }) }
    }

    var taggedMatch: SocialMapPlace? {
        guard let tag, !tag.street.isEmpty || tag.cityOnly == true, !city.isEmpty,
              chosen == nil, !confirmedManually, choices.count == 1,
              let place = choices.first, place.valid, tag.matches(place, for: self, forReview: false) else { return nil }
        return place
    }

    /// Keep the original business label visible until the person
    /// confirms the differently named listing at that address.
    var distinctTaggedName: String? {
        guard let tag, tag.cityOnly != true, let match = taggedMatch,
              name.placeWords != match.name.placeWords else { return nil }
        return name
    }
}

extension SocialCafeTag {
    static func cityClue(_ city: String, caption: String, evidence: [SocialEvidence], introductionOnly: Bool = false) -> SocialCafe? {
        locationClue(city, caption: caption, evidence: evidence, introductionOnly: introductionOnly)
    }

    private static let introduction: NSRegularExpression? = {
        // General introductions may lead to a product or a person. They
        // need an explicitly named shop, unlike a direct venue visit.
        let attribution = #"(?:recipe|order|ordered|drink|latte|coffee|espresso) from|(?:team|barista|staff) at"#
        let visit = #"(?<trial>(?:we|i) (?:(?:also|recently|just|finally) )?tried)(?= (?-i:\p{Lu}))"#
        let setting = #"(?<setting>this is|stop by|go to|inside|outside|sent (?:us|me) to|(?:took|brought) (?:\p{L}{1,20} ){1,4}to|(?:made it|sent|walked|headed) to|make it|told (?:us|me) about|look for|tour|sign (?:says|reads)|turned (?:us|me) on to|"# + attribution + "|" + visit + ")"
        let described = #"(?<described>(?:(?:at|from|en) )?(?:the|a|el|la|un|una) (?:coffee shop|coffee bar|coffeehouse|cafe|cafeter[ií]a))"#
        let lead = #"(?:\b(?:"# + described + #"|at(?! (?:is|was) (?:called|named))|visit(?:ed|ing| to)?|went to|stopped by|welcome to|called|named|stop(?: (?:is|was)|\s*[:—–-])|checking out|"# + setting + #"|(?<discovery>found|discovered|came across|stumbled (?:upon|across)))\s+|^(?=cafe |coffeehouse ))"#
        let label = #"@?(?!(?:(?:an?|the) (?:cafe|coffee shop) )?(?:(?:is|was) )?(?:called|named) )(?<business>[\p{L}\d][\p{L}\p{M}\d ’'&-]{1,71}?)"#
        let street = #"(?:\s+on\s+[\p{L}\d ’'-]{1,48}?\s+(?:street|st|avenue|ave|road|rd|lane|ln|boulevard|blvd)\.?)?"#
        // Permit an attached locative clause, never an arbitrary stretch
        // of intervening narration or the next sentence in a tour.
        let join = #"(?:(?:,\s*|\s+)(?:(?:which |that )?(?:is |was ))?(?:(?:right |over )?here |over |located |situated )?|\.\h+(?:it|the (?:cafe|shop)) is (?:located )?)in\s+"#
        let town = #"(?:"# + join + #"(?<town>(?:(?:st|mt|ft)\.\s+)?[\p{L}\p{M} ’'-]{2,60}?))?"#
        let time = #"(?:one|last|this|every) (?:day|week|weekend|month|year|spring|summer|fall|autumn|winter)"#
        let schedule = #"(?:[—–-]\h*|\(\h*)?(?:open(?:s)?\h+(?=at\b|on\b|daily\b|week|[0-9])|at\h+(?=\d{1,2}(?::\d{2}|\h*[ap]m\b)))"#
        let end = #"(?=\s+(?:"# + schedule + #"|(?:for|where|to|with|just before|instead of|and (?:i|we|the|it|ordered|had|got|tried|ask|sat|ate)|then|which|is|was|has|had|opens|serves|i|we|they|showed|taught|"# + time + #")\b)|\.(?:\s|$)|[,!?;]|\s*\p{S}|$)"#
        return try? NSRegularExpression(pattern: lead + label + street + town + end, options: [.caseInsensitive])
    }()

    // A second line on a receipt, order, staff list or photo credit
    // doesn't identify either a municipality or a storefront.
    private static let documentRole = #"(?:customer|visitor|staff|employee|user|cardholder|recipient|guest|contact|account|member|cashier|barista|chef|order|payment|e-?mail|paid|credit|edited|photos?|video|filmed|made|deliver(?:ed)?|billed|sold|produced|music|author|attribution|written|photograph|image|characters|employed|manager|business contact|store manager|thanks|name|by)(?:\s+(?:name|holder|id|no|number|by|to|for|from|credit|courtesy)){0,3}"#

    /// A list of names can have its own heading inside a post about a
    /// trip. Stop borrowing the trip's town and business category there.
    static func anotherList(_ line: String) -> Bool {
        guard line.utf8.count <= 160 else { return false }
        if movesToAnotherTown(line) || line.recipeContains(#"^(?:\p{L}+\h+){0,3}credits?\h*[:–—-]?$"#) { return true }
        let subject = #"(?:cinematography|cast(?: and crew)?|crew|credits?|music|soundtrack|sponsors?|suppliers?|hotels?|lodging|restaurants?|bars?|museums?|places to stay|(?:tea |coffee |seasonal )?drinks?|cocktails?|desserts?|ingredients?|menu)"#
        return line.recipeContains(#"^(?:(?:the|our|my|favou?rite)\h+){0,2}(?:"# + documentRole + "s?|" + subject +
                                  #")(?:\h+(?:names?|list|details|information|credits?|members?|contacts?))?\h*[:–—-]?\z"#)
    }

    static func movesToAnotherTown(_ text: String) -> Bool {
        text.recipeContains(#"\b(?:(?:next|other|last|another) (?:stops?|places?|city|town) (?:was |is )?in|(?:moved|drove|traveled|travelled|flew|crossed) (?:on )?to|back in)\b"#)
    }

    /// A place inferred from prose or a title needs a much stronger shape
    /// than a typed city field. Never treat an order, schedule or call to
    /// action below a name as a locality.
    static func printedTown(_ raw: String) -> String? {
        guard let town = localityLabel(raw), displayName(town), !hasCoffeeContext(town),
              !SocialReader.isCafeCommentary(town), !town.hasRecipeAction,
              !town.recipeContains("^" + documentRole + "$"),
              !town.recipeContains(#"\b(?:do not|don['’]t|unknown|unnamed|undisclosed|redacted|unlisted|unavailable|confidential|omitted|anonymous|unconfirmed|withheld|tbd|tba|hidden|secret|rather not say|off the map|not disclosed|not specified|unidentified|somewhere|nowhere|elsewhere)\b"#),
              !town.recipeContains(#"\b(?:street|avenue|road|lane|boulevard|drive|service|patio|ceilings?|seating|office|house|car|shop|station|airport|museum|theater|specials?|tips?|wi-?fi|friends?|followers?|collection|iced|vanilla|(?:mon|tues|wednes|thurs|fri|satur|sun)day)\b"#),
              !town.recipeContains(#"\b(?:and|or|instagram|tiktok|stories|arrivals|photos?|prices?|business|cakes?|cookies?|pastries|drinks?|counter|extras|playlist|available|sponsor|advertisement|website|tickets?|online|personal|private|call|phone|text|contact|dm|us|me|shipping|vibes?|discount|tap|promo|subscribe|merch)\b"#),
              !town.recipeContains(#"^(?:st|mt|ft)\.?$|\b(?:coming|soon|next|after|before|then|later|tonight|stay tuned|last week|this week|today|tomorrow|yesterday)\b"#),
              !town.recipeContains(#"\b(?:open|daily|closed|hours|order|delivery|sponsored|follow|click|save|sold|out|menu|today|tomorrow|weekends?|review|guide|casa|playa|taza|gracias|ahora|abierto|cerrado|gratis)\b"#),
              !town.recipeContains(#"\b(?:food|chocolate|mocha|rolls?|foam|specials?|desserts?|discounts?|pickup|breakfast|brunch|lunch|deals?|limited edition)\b"#)
        else { return nil }
        return town
    }

    /// A single image or a pin can be a compact address card. The same
    /// name and locality must appear together. A numbered ingredient, a
    /// menu and the start of the following stop cannot supply its street.
    static func addressCard(_ rows: [String], city: String?, coffeeContext: Bool,
                            storefront: Bool = false) -> SocialCafe? {
        guard (2...3).contains(rows.count), rows.allSatisfy({ $0.utf8.count <= 180 }) else { return nil }
        var lines = rows
        if lines.last == "📍" { lines.removeLast() }
        guard lines.count >= 2 else { return nil }
        let pinned = lines[0].hasPrefix("📍")
        if pinned { lines[0] = String(lines[0].dropFirst()).recipeTrim }
        if !pinned, lines.count == 2, isShopName(lines[1]), printedTown(lines[0]) != nil {
            lines.swapAt(0, 1)
        }
        let title = lines.removeFirst()
        var fields = lines.flatMap { $0.components(separatedBy: ",").map(\.recipeTrim) }
        guard (1...4).contains(fields.count) else { return nil }
        // A town tag cannot turn a menu count into a house number.
        let street = takeStreet(from: &fields, explicit: !pinned && !storefront) ?? ""
        guard street.isEmpty || SocialVenueTimeline.publicAddressContext(rows.joined(separator: "\n")),
              let name = businessLabel(title, corroborated: pinned && !street.isEmpty),
              displayName(name), !name.recipeContains(#"\b(?:our|my|family|home|household|sponsor|promo|presented|ad|private|friend|photos?|daily)\b"#)
        else { return nil }
        // A two-letter region after the town is not a neighborhood.
        var code: String?
        if fields.count >= 2, let region = fields.last, region.count == 2,
           region.allSatisfy(\.isUppercase) { code = Self.region(fields.removeLast()) }
        guard fields.count <= 2, fields.allSatisfy({ printedTown($0) != nil }) else { return nil }
        let town = fields.popLast() ?? city ?? ""
        let area = fields.first ?? ""
        guard !town.isEmpty, town.townKey != name.townKey, area.townKey != town.townKey,
              city == nil || city?.townKey == town.townKey,
              isShopName(name) || (pinned && coffeeContext && !street.isEmpty) ||
                (coffeeContext && area.isEmpty && street.isEmpty && !pinned)
        else { return nil }
        var shop = SocialCafe(name: name, city: town, area: area)
        shop.tag = Self(street: street, district: "", alternateName: nil, cityOnly: true, regionCode: code)
        shop.requiresLocationConfirmation = true
        return shop.query.utf8.count <= 250 ? shop : nil
    }

    private static let storefrontLabel = #"(?:sign(?:age)?|storefront|awning|window)"#

    /// A description or a line of signage can put all three address
    /// fields on one line. Never lend a number from a different card.
    static func inlineAddress(_ lines: [String]) -> SocialCafe? {
        guard lines.count == 1, let row = lines.first, row.utf8.count <= 320,
              row.contains(","), row.contains(where: \.isNumber),
              let cut = row.firstIndex(of: ","), SocialVenueTimeline.publicAddressContext(row) else { return nil }
        let first = String(row[..<cut]).recipeTrim
        let label = first.replacingOccurrences(
            of: #"(?i)^(?:(?:a|the) )?"# + storefrontLabel + #" (?:says|reads|showing|shows|for)\s*:?\s+"#,
            with: "", options: .regularExpression)
        var address = String(row[row.index(after: cut)...]).recipeTrim
        if address.last == "." { address.removeLast() }
        guard isShopName(label), !label.recipeContains(#"\b(?:work|office|text|mailbox|address|household)\b"#),
              let card = addressCard([label, address], city: nil, coffeeContext: true, storefront: label != first),
              card.tag?.street.isEmpty == false else { return nil }
        return card
    }

    /// Only strip emoji bordering a title. Currency, handles, digits and
    /// words inside the label must still meet the normal business rules.
    private static func decoratedTitle(_ line: String) -> String? {
        func decoration(_ character: Character) -> Bool {
            character.isWhitespace || (!character.isNumber && character.unicodeScalars.contains {
                $0.properties.isEmojiPresentation || $0.value == 0xFE0F
            })
        }
        let text = line.drop(while: decoration)
        guard let end = text.lastIndex(where: { !decoration($0) }) else { return nil }
        let label = String(text[...end])
        guard label != line, displayName(label), isShopName(label), !label.hasRecipeAction,
              !SocialRecipeDrafts.isInstruction(label),
              !label.recipeContains(#"\b(?:make|making|how|this|my|our|today|morning|daily|routine|easy|homemade|perfect|quick)\b"#)
        else { return nil }
        return label
    }

    /// Only a contiguous, explicitly pinned caption with a street and
    /// locality may fill an unlocated pin without a platform city tag.
    static func captionAddress(_ caption: String) -> SocialCafe? {
        guard caption.utf8.count <= 8192, caption.contains("📍"), SocialVenueTimeline.publicAddressContext(caption),
              caption.filter({ $0 == "📍" }).count == 1, hasCoffeeContext(caption)
        else { return nil }
        let lines = caption.components(separatedBy: .newlines).map(\.recipeTrim)
        guard let index = lines.firstIndex(where: { $0.hasPrefix("📍") }) else { return nil }
        // A pin and its numbered address may share one line. Split only
        // the trade name, then use the same checks as a multiline card.
        let line = lines[index]
        if line.utf8.count <= 360, let cut = line.firstIndex(where: { ",|｜·•".contains($0) }) {
            let rows = [String(line[..<cut]).recipeTrim, String(line[line.index(after: cut)...]).recipeTrim]
            if let card = addressCard(rows, city: nil, coffeeContext: true), card.tag?.street.isEmpty == false {
                return card
            }
        }
        for count in 2...3 where lines.count - index >= count {
            let rows = Array(lines[index..<(index + count)])
            if let card = addressCard(rows, city: nil, coffeeContext: true), card.tag?.street.isEmpty == false {
                return card
            }
        }
        return nil
    }

    /// Ignore an unrelated choice only when it has its own object and
    /// a clear boundary. Leave the rest of the sentence intact so a
    /// second, negated visit can still veto the suggestion.
    private static let otherAction: NSRegularExpression? = {
        let meal = #"(?:breakfast|lunch|dinner|brunch)"#
        let separateVisit = #"\b(?:skip(?:ped)?|after skipping) (?:our |my )?"# + meal +
            #"(?=,?\h+(?:(?:and|but|then|so) (?:then )?(?:(?:we|i) )?|(?:we|i) )(?:went|visited|headed|stopped|walked)\b)"#
        let recommendation = #"\b(?:do not|don['’]t) skip (?:the |their )?(?:pastries|desserts?|baked goods|food|"# + meal + #")(?= at\b)"#
        let atHome = #"\binstead of (?:cooking|eating in|(?:eating|(?:making|brewing) (?:my |our )?coffee) at home)(?=[,.!;?]|$)"#
        return try? NSRegularExpression(pattern: [separateVisit, recommendation, atHome].joined(separator: "|"),
                                       options: [.caseInsensitive])
    }()

    /// A negated visit and an introduction to a person are not stops,
    /// including when a sign is visible in that same scene.
    private static let nonVenueSubject = #"(?:someone|cousin|person|friend|sister|brother|dog|cat|drink|recipe|latte|syrup|blend|workshop|product|mug|cup|tumbler|bottle|bag|grinder|machine|kettle|brewer)"#

    static func rejectsVisit(_ text: String) -> Bool {
        let context = otherAction?.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                           withTemplate: " ") ?? text
        return context.recipeContains(#"\b(?:skip(?:ped|ping)?|instead of|(?:never|not|(?:did|do|does|was|were|is|are)n[’']t) (?:at|in|go|went|been|going|visit(?:ed|ing)?|stop(?:ped)?|try|tried)|home cafe|contact (?:our|the|me|us)|"# + nonVenueSubject + #" (?:is |was )?(?:called|named))\b"#)
    }

    /// "At" also introduces times, settings and advertisers. Check the
    /// surrounding clause so an unrelated promotion later in the post
    /// cannot disqualify a real stop.
    static func describesVisit(_ text: String, name: String, span: Range<String.Index>) -> Bool {
        let boundaries: Set<Character> = [".", "!", "?", ";", "\n"]
        let before = text[..<span.lowerBound].suffix(120).split(whereSeparator: boundaries.contains).last ?? ""
        let after = text[span.upperBound...].prefix(120).prefix { !boundaries.contains($0) }
        let context = String(before) + " " + String(after)
        guard !rejectsVisit(context),
              !context.recipeContains(#"\b(?:never|not|avoid(?:ed)?|(?:do|does|did|would)n['’]t) (?:(?:want|plan) to )?(?:check(?:ed|ing)? out|take|bring|go|try|s(?:wung|wing(?:ing)?) by|drop(?:ped|ping)? by)\b"#),
              !context.recipeContains(#"\b(?:movie|show|commercial|video|film) (?:was |is )?(?:filmed|shot|recorded) at\b|\b(?:filmed|recorded|shot) (?:an? |the )?(?:film|movie|commercial|show|ad) at\b"#),
              !context.recipeContains(#"\b(?:download|call me|my client|our client|gift cards?|job listings?|for a deal|coupon)\b"#),
              !context.recipeContains(#"\b(?:sponsor\w*|paid (?:partnership|for)|brought to you|promo|discount|gifted|online|percent off|shop at|buy|(?:use|with) (?:my |the )?code|work(?:ed|s|ing)? (?:at|for)|for (?:my|our) job|friends?(?: of mine)? (?:named|called)|family (?:named|called)|coming (?:soon|up)|stay tuned)\b"#) else { return false }
        // A name printed on an object, a work's title or a product
        // attribution can have the same form as a business and town.
        let lead = String(before).recipeTrim
        guard !lead.recipeContains(#"\b"# + nonVenueSubject + #" (?:says|reads|shows|is printed with)$"#),
              !lead.recipeContains(#"\b(?:song|track|album|novel|book|movie|film) (?:in|from) [\p{L} ’'-]{2,60} (?:is|was)$"#),
              !lead.recipeContains(#"\b(?:merch|product|perfume|fragrance|accessories|apparel|shirts?|mugs?|stickers?|totes?|candles?) from$"#),
              !lead.recipeContains(#"\b(?:job|employment|internship) (?:opening|posting|listing|offer) at$"#),
              !lead.recipeContains(#"\b(?:film|movie|show|advert|ad|commercial)(?: campaign)? (?:is |was )?(?:set|shot|filmed) at$"#),
              !lead.recipeContains(#"\b(?:my|our) (?:tenant|landlord|relative|friends?|client) (?:is |was |works? )?at$"#)
        else { return false }
        if isShopName(name) { return true }
        guard !context.recipeContains(#"\b(?:picnic|at (?:work|school)|make (?:my|your|the) coffee|wake up)\b"#) else { return false }
        return !name.recipeContains(#"\b(?:speed|volume|temperature|clock|work|camp|park|beach|stadium|tower|school)$"#)
    }

    /// A speaker may give a locality before the stop, e.g. "in ... we
    /// visited ...". A journey mentioned in an earlier sentence does not
    /// establish the town of the next stop.
    private static func precedingTown(in text: String, before start: String.Index) -> String? {
        let lead = String(text[..<start].suffix(96)).recipeTrim
        guard SocialVenueTimeline.publicAddressContext(lead) else { return nil }
        let area = lead.recipeGroups(#"\b(?:in|got to|reached)\s+([\p{L}\p{M} ’'-]{2,60}?)(?:,?\s+(?:i|we|you))?(?:\s+(?:first|then|stopped|(?:had|drinking) (?:coffee|espresso)))?,?$"#)
        return area.first.flatMap { printedTown($0.recipeTrim) }
    }

    /// Keep an explicitly paired district and town together. Never
    /// invent a district merely because the post and the tag disagree.
    private static func placePair(_ location: String, suffix: Substring, known: String?) -> (city: String, area: String)? {
        if let split = location.range(of: #"['’]s "#, options: .regularExpression),
           let town = printedTown(String(location[..<split.lowerBound])),
           let area = printedTown(String(location[split.upperBound...])),
           // A two-word possessive can itself be a complete locality.
           // Without a tagged parent, keep the short title intact.
           known != nil || town.contains(" ") || area.contains(" "),
           town.townKey != area.townKey, known == nil || known?.townKey == town.townKey {
            return (town, area)
        }
        if suffix.hasPrefix(",") {
            let tail = String(suffix.dropFirst().prefix(76)).recipeTrim
            if let span = tail.range(of: #"^\p{Lu}[\p{L}\p{M}’'-]+(?: (?:\p{Lu}[\p{L}\p{M}’'-]+|de|del|of)){0,4}(?=\s|[.!?,;]|$)"#,
                                     options: .regularExpression),
               let town = printedTown(String(tail[span])), town.count > 2,
               town.townKey != location.townKey, known == nil || known?.townKey == town.townKey {
                return (town, location)
            }
        }
        guard let known, let suffix = location.range(of: " " + known, options: [.anchored, .backwards, .caseInsensitive]),
              let district = printedTown(String(location[..<suffix.lowerBound])) else { return nil }
        return (known, district)
    }

    private static let localityPhrase: NSRegularExpression? = {
        let word = #"\p{Lu}[\p{L}\p{M}’'-]{1,30}"#
        let place = "(?:the )?(" + word + "(?: " + word + "){0,3})"
        return try? NSRegularExpression(pattern: #"\b[Ii]n "# + place + "(?: in " + place + ")?")
    }()

    /// The city tag disambiguates a spoken pair, in either order. Limit
    /// the neighborhood to the introduction or its immediately preceding
    /// setup. The directory must still confirm both geographic fields.
    private static func spokenDistrict(in evidence: [SocialEvidence], city: String, name: String) -> String? {
        guard let localityPhrase else { return nil }
        let token = " " + name.placeWords + " "
        var districts = [String: String]()
        for (index, part) in evidence.enumerated() where part.kind == .speech {
            guard (" " + part.text.placeWords + " ").contains(token) else { continue }
            var context = [part.text]
            if index > 0 {
                let previous = evidence[index - 1]
                if previous.kind == part.kind, previous.channel == part.channel,
                   (0...Int(SocialPublicPost.maxSeconds)).contains(previous.position),
                   (previous.position...(previous.position + 8)).contains(part.position),
                   !hasCoffeeContext(previous.text) {
                    context.append(previous.text)
                }
            }
            for text in context {
                guard !text.recipeContains(#"[@＠#＃_]|://|\b(?:sponsored|worked|live|lived|moved|family|home|school|contact|visit me|from)\b"#)
                else { continue }
                for hit in localityPhrase.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    guard let first = Range(hit.range(at: 1), in: text),
                          let left = printedTown(String(text[first])) else { continue }
                    let district: String?
                    if let second = Range(hit.range(at: 2), in: text),
                       let right = printedTown(String(text[second])) {
                        if left.townKey == city.townKey { district = right }
                        else if right.townKey == city.townKey { district = left }
                        else { district = nil }
                    } else {
                        district = placePair(left, suffix: "", known: city)?.area
                    }
                    if let district, district.townKey != city.townKey, district.townKey != name.townKey,
                       !district.recipeContains(#"^(?:new|old|north|east|west|south)$"#) {
                        districts[district.townKey] = district
                    }
                }
            }
        }
        return districts.count == 1 ? districts.values.first : nil
    }

    private static let reverseVisit = try? NSRegularExpression(
        pattern: #"\b(?:in|around)\s+([\p{L}\p{M} ’'-]{2,60}?)\s+(?:(?:is|was)\s+(?:(?:still|now|called|named)\s+)?|(?:called|named)\s+)([\p{L}\p{M} ’'&-]{2,72}?)(?=[.,!?;]|\s+(?:and|before|where|because|when)\b|$)"#,
        options: [.caseInsensitive]
    )

    /// A caption can put the venue type outside its trade name. Bind
    /// the name, town and explicit cafe description on one complete line.
    /// Coffee mentioned elsewhere in the post is insufficient.
    private static let venueTitles: [NSRegularExpression] = {
        let name = #"(?<name>[\p{L}][\p{L}\p{M} ’'&-]{1,71}?)"#
        let town = #"(?<town>[\p{L}][\p{L}\p{M} ’'-]{1,59}?)"#
        let pair = name + #"(?: in |,\h+)"# + town
        let kind = #"(?:(?:(?:my|our|the) )?(?:favou?rite|go-to|best|new) )?(?:cafe|coffee shop|coffeehouse|coffee bar|espresso bar)"#
        let label = kind + #"(?: review)?"#
        let divider = #"\h*[:—–]\h*"#
        let forms = [label + divider + pair, pair + divider + label,
                     label + " in " + town + divider + name,
                     name + " in " + town + " (?:is|was) (?:a |the )?" + kind]
        return forms.compactMap { try? NSRegularExpression(pattern: "^" + $0 + "$", options: [.caseInsensitive]) }
    }()

    private static func captionVenue(_ line: String, caption: String) -> (name: String, town: String)? {
        guard line.utf8.count <= 320, hasCoffeeContext(line) else { return nil }
        for form in venueTitles {
            guard let found = form.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let title = Range(found.range(withName: "name"), in: line),
                  let city = Range(found.range(withName: "town"), in: line),
                  let name = businessLabel(String(line[title])), displayName(name),
                  !hasCoffeeContext(name), !name.hasRecipeAction, suitableForLookup(name),
                  !name.recipeContains(#"\b(?:my|our|family|personal|staff|friends?|house|work|merch|beans?|"# + nonVenueSubject + #")\b"#),
                  let town = printedTown(String(line[city])), name.townKey != town.townKey,
                  describesVisit(line, name: name, span: title),
                  SocialVenueTimeline.publicAddressContext(caption), !SocialVenueTimeline.promotional(caption),
                  !SocialVenueTimeline.merchandise(caption), !rejectsVisit(caption),
                  !caption.recipeContains(#"(?:#|^)\h*(?:ads?|spon|gifted)\b"#) else { continue }
            return (name, town)
        }
        return nil
    }

    /// The descriptor may follow the trade name. Require a complete
    /// clause with an explicit venue type and one or two geographic fields.
    private static let describedShop: NSRegularExpression? = {
        let title = #"(\p{Lu}[\p{L}\p{M}’'-]{1,30}(?: (?:(?:&|and|of|the|de|del|la|du) )?\p{Lu}[\p{L}\p{M}’'-]{1,30}){0,4})"#
        let visit = #"(?:\b(?i:at|visited|visiting|found|came across|been to|tried|meet|en|chez|em|visitamos) |^)"#
        let descriptor = #",\s+(?i:(?:(?:a|the|un|une|le|la|una|um|uma) )?(?:(?:local|new|small|lovely) )?(?:cafe|coffee shop|coffeehouse|cafeter[ií]a) (?:in|de|del|du|en|em|à)) "#
        let join = #"(?:,\s+| (?i:in|en|em|à) )"#
        return try? NSRegularExpression(pattern: visit + title + descriptor + title + "(?:" + join + title + ")?" + #"(?=[.!?,;]|\s*\p{S}|$)"#)
    }()

    /// Spanish visit introductions can place the town on either side of
    /// the name. Capture both from a single clause. A bare "en" is never
    /// enough to turn a city or an opinion into a business.
    private static let spanishIntroductions: [NSRegularExpression] = {
        let visit = #"(?:\b(?:visitamos|visit[eé]|visitando|visita|conocimos|conoce|(?:fui|fuimos|vamos|llegamos|vine|venimos|bienvenid[oa]s?) a|estamos en|se llama|(?:tomamos|tomar|probamos) (?:un )?cafe en|(?:cafe|cafeter[ií]a) favorit[ao] es)\s+|^(?=cafe |cafeter[ií]a ))"#
        let name = #"([\p{L}\d][\p{L}\p{M}\d ’'&-]{1,71}?)"#
        let locality = #"([\p{L}\p{M} ’'-]{2,60}?)"#
        let end = #"(?=\s+(?:para|por|con|donde|que|y|es|fue)\b|[.,!?;]|\s*\p{S}|$)"#
        let join = #"(?:\s+(?:(?:y )?(?:est[aá]|ubicad[oa]) )?en\s+|,\s+)"#
        let reverse = #"\b(?:cafe|cafeter[ií]a) favorit[ao] en "# + locality + #" es "# + name + end
        return [visit + name + join + locality + end, reverse].compactMap {
            try? NSRegularExpression(pattern: $0, options: [.caseInsensitive])
        }
    }()

    /// An explicit visit or staff attribution can name a shop without
    /// saying where it is. Keep one unambiguous name for manual review
    /// only. Never search around the reader or assume their hometown.
    private static let namedShop: NSRegularExpression? = {
        let word = #"\p{Lu}[\p{L}\p{M}’'-]{1,30}"#
        let join = #" (?:(?:&|and|of|the|de|del|la) )?"#
        // End at the first complete business suffix so two coordinated
        // trade names stay separate. Keep compound suffixes together.
        let title = word + "(?:" + join + word + "){0,4}"
        let suffix = #"(?i:cafe|coffee(?: roasters| bar| house| shop| room| co(?:mpany|\.)?| & tea)?|coffeeshop|coffeehouse|roasters|roastery|espresso(?: bar)?)"#
        return try? NSRegularExpression(pattern:
            #"(?<![\p{L}\p{N}@＠.#＃_])(?:"# + title + "? (?<category>" + suffix + ")|(?:CAFE|Cafe) " + title + #")(?![\p{L}\p{N}@＠_])"#)
    }()

    /// A single narrated visit can use a lowercase article before a
    /// proper name, or a lowercase shop category after it. Preserve the
    /// brand verbatim and require both location readers to agree.
    static func spokenVisit(_ text: String, post: SocialPublicPost) -> SocialCafe? {
        let line = text.asciiCafe.recipeTrim
        guard let namedShop, line.utf8.count <= 240, safeDirectoryText(line),
              !line.recipeContains(#"[?？#＃]"#), SocialVenueTimeline.publicAddressContext(line),
              !SocialVenueTimeline.promotional(line), !SocialVenueTimeline.merchandise(line) else { return nil }
        let hits = namedShop.matches(in: line, range: NSRange(line.startIndex..., in: line))
        guard hits.count == 1, let hit = hits.first, let span = Range(hit.range, in: line),
              let category = Range(hit.range(withName: "category"), in: line) else { return nil }
        var lead = String(line[..<span.lowerBound]).recipeTrim
        if lead.hasSuffix(" the") { lead.removeLast(4) }
        let action = #"(?:we|i) (?:finally )?(?:visited|arrived at|stopped (?:at|by)|(?:walked|went|headed) to|checked out)"#
        let present = #"(?:we (?:are|were)|we['’]re|i (?:am|was)|i['’]m) (?:here )?(?:at|visiting|checking out)"#
        let speaker = #"(?:(?:today|yesterday|now),? )?(?:"# + action + "|" + present + ")"
        let stop = #"(?:(?:our|my|the) )?(?:first|next|last|final) (?:coffee )?stop(?: (?:is|was)|:)"#
        let type = #"(?: (?:a|the) (?:cafe|coffee shop|coffeehouse|roastery) (?:called|named))?"#
        guard lead.recipeContains("^(?:" + speaker + "|" + stop + ")" + type + "$") else { return nil }
        let brand = String(line[span.lowerBound..<category.lowerBound]).recipeTrim
        // A lone adjective followed by “coffee” can name a drink.
        // Require two distinctive words or a possessive business name.
        let modifiers: Set<String> = ["the", "and", "of", "de", "del", "la", "new", "old",
                                      "first", "second", "third", "fourth", "fifth", "next", "last", "final"]
        let words = Set(brand.placeWords.split(separator: " ").map(String.init)).subtracting(modifiers)
        guard words.count >= 2 || (!words.isEmpty && brand.recipeContains(#"['’]s$"#)) else { return nil }
        let label = brand + " " + line[category].capitalized
        let bare = label.hasPrefix("The ") ? String(label.dropFirst(4)) : label
        let tail = String(line[span.upperBound...])
        let statement = lead + " " + label + tail
        guard displayName(label), isShopName(label), businessLabel(label) != nil,
              post.permitsCafe(bare), post.permitsCafe("The " + bare),
              storefronts(in: statement).map(\.name) == [label],
              let found = locationClue(nil, caption: statement, evidence: [], introductionOnly: true),
              found.name == label, tail.placeWords == "in " + found.city.placeWords,
              streetKey(found.city) == found.city.placeWords,
              SocialVenueTimeline.sharedTown(statement)?.townKey == found.city.townKey else { return nil }
        return found
    }

    /// An introduction may not use a shop descriptor in the proper name.
    /// A visit without a venue type needs an independently printed title.
    /// An explicit naming sentence can identify the shop on its own.
    private static let shopVisit: NSRegularExpression? = {
        let beverage = #"(?:coffee|espresso|cappuccino|latte|matcha|cortado)"#
        let lead = #"\b(?i:(?:cafe|coffee (?:shop|stop|spot|bar)) (?:(?:is|was) )?(?:named|called)|(?:(?:we|i) (?:are|am)|we['’]re|i['’]m|stopped|arrived|(?:had|got) (?:an? )?"#
            + beverage + #"|(?:the )?(?:barista|staff|team|owner|person)) at) "#
        let title = #"(\p{Lu}[\p{L}\p{M}’'-]{1,30}(?: (?:(?:&|and|of|the|de|del|la) )?\p{Lu}[\p{L}\p{M}’'-]{1,30}){0,4})"#
        return try? NSRegularExpression(pattern: lead + title + #"(?=\s+(?:for|and|where|to|on|gave|made|showed)\b|[.,!?;]|$)"#)
    }()

    /// A public address can follow a named visit in the next spoken
    /// sentence. The speaker has to attribute the number to the shop.
    /// Never combine separate tracks, unrelated remarks or distant cuts.
    private static let storefront = try? NSRegularExpression(
        pattern: #"(?:^|[.?!]\s+)(?i:(?:(?:it|they|the (?:shop|cafe))(?:['’](?:re|s)| (?:is|are)) (?:(?:right|located) )?at|(?:we|i) (?:\p{L}{2,18} ){1,2}the (?:shop|cafe) at|(?:their|the|the shop['’]s) address is)) (\d{1,5}[a-zA-Z]? \p{Lu}[\p{L}\p{M}’'-]+(?: (?:(?:de|del|la|of|the) )?\p{Lu}[\p{L}\p{M}’'-]+){0,4})(?=[.,!?]| (?:and|if|where)\b|$)"#)

    static func adjoiningStreet(_ name: String, evidence: [SocialEvidence], confirmedSign: Bool = false) -> String? {
        guard let storefront, !evidence.isEmpty, confirmedSign || isShopName(name) else { return nil }
        let token = " " + name.placeWords + " "
        var previous: SocialEvidence?
        var streets = Set<String>()
        for entry in evidence where entry.kind == .speech {
            defer { previous = entry }
            guard !Task.isCancelled, entry.text.utf8.count <= 900, entry.text.contains(where: \.isNumber),
                  !entry.text.recipeContains(#"[@#]|\b(?:personal|home|apartment|residence|sponsor|phone|private|family|school|call|meet|code)\b"#),
                  let match = storefront.firstMatch(in: entry.text, range: NSRange(entry.text.startIndex..., in: entry.text)),
                  let span = Range(match.range(at: 1), in: entry.text),
                  let start = Range(match.range, in: entry.text)?.lowerBound,
                  let street = printedStreet(String(entry.text[span]), locality: true),
                  street.split(separator: " ").count > 2 || confirmedSign else { continue }
            let lead = String(entry.text[..<start]).recipeTrim
            let context: String
            if lead.isEmpty {
                guard let previous, previous.channel == entry.channel,
                      (0...Int(SocialPublicPost.maxSeconds)).contains(entry.position),
                      (0...entry.position).contains(previous.position),
                      entry.position - previous.position <= 8 else { continue }
                context = previous.text
            } else { context = lead }
            let nearest = context.split(whereSeparator: { ".?!".contains($0) }).last ?? ""
            guard (" " + String(nearest).asciiCafe.placeWords + " ").contains(token) else { continue }
            streets.insert(street)
        }
        return streets.count == 1 ? streets.first : nil
    }

    /// A proper name ending in a shop category is a useful boundary even
    /// when the sentence does not start with a visit. Keep the verb and
    /// surrounding prose local. A category, attribution or review on its own
    /// is never the subject of a directory request.
    static func storefronts(in text: String, guide: Bool = false) -> [(name: String, introduced: Bool)] {
        guard let namedShop, text.utf8.count <= 8192, hasCoffeeContext(text),
              !SocialVenueTimeline.promotional(text), !SocialVenueTimeline.merchandise(text) else { return [] }
        var titles = [(name: String, introduced: Bool)]()
        var previous: String.Index?
        for match in namedShop.matches(in: text, range: NSRange(text.startIndex..., in: text)).prefix(24) {
            guard !Task.isCancelled, var span = Range(match.range, in: text) else { continue }
            if let directive = text[span].range(of: #"^(?:Try|Visit|At|Then|Next|Finally|Review of) "#, options: .regularExpression) {
                span = directive.upperBound..<span.upperBound
            }
            let pair = splitStores(String(text[span]))
            guard let shop = businessLabel(pair?.0 ?? String(text[span]), corroborated: true),
                  isShopName(shop), displayName(shop), describesVisit(text, name: shop, span: span),
                  !shop.recipeContains(#"\b(?:friends?|family|personal|my|our|their|sponsor|advert|team|free|homemade|skip|buy|brew|make|beans?|instant|gift|mug|perfect)\b"#)
            else { continue }
            let lead = String(text[..<span.lowerBound].suffix(96)).recipeTrim
            let tail = String(text[span.upperBound...].prefix(64))
            guard !lead.recipeContains(#"\b(?:rumou?r|skip(?:ped)?|not|instead of|the bag of|ad for|heard about|thinking about)$"#),
                  !tail.recipeContains(#"^\s+(?:beans?|blend|grounds?|syrup|mugs?|bag|kettle|grinder|maker|machine|subscription|packaging|coupon|promo|recipe)\b"#)
            else { continue }
            let visit = lead.recipeContains(#"\b(?:at|visit(?:ed|ing)?|(?:stopped|dropped) by|(?:went|been|head|headed|made it|go) to|try|tried|show you|can find|review of|(?:come|go) with (?:us|me) to|this is|called|named|make it|(?:place|spot|shop|pick|stop|favou?rite|cafe)(?: (?:we|i) (?:visited|tried))? (?:is|was)|favou?rite:)$"#)
            // "Check out" and similar invitations can introduce a
            // product or account. Require the end of the business name
            // to be immediately followed by a boundary or a place cue.
            let recommendation = tail.recipeContains(#"^(?:$|[,;.!?]|\h*(?:[|·•—–(]|\b(?:in|while|when|if|for coffee|for espresso)\b))"#) &&
                lead.recipeContains(#"\b(?:(?:take|taking|bring|bringing|brought|took) (?:me|you|us|(?:a|my|your|our) friends?) to|(?:swing|swung) by|check(?:ed|ing)? out|(?:don['’]t|do not) miss)$"#)
            let subject = tail.recipeContains(#"^(?:,?\s+where\b|\s+(?:(?:has |just |recently )?(?:opened|opens|serves|roasts)|is (?:located|a cafe|(?:my|our) (?:new )?(?:go-to|favou?rite)))\b)"#)
            let attributed = hasCoffeeContext(lead) && lead.recipeContains(#"\bfrom$"#)
            let listed = guide && (text.recipeTrim == shop || (lead.last.map { ":|—–".contains($0) } == true && hasCoffeeContext(lead)) ||
                lead.recipeContains(#"\b(?:(?:first|second|third|next|last|then|finally)(?: up| stop)?(?: is| was)?|(?:one|two|three|four|five) is|stops were|we loved|are)[:,]?$"#) ||
                previous.map { String(text[$0..<span.lowerBound]).recipeTrim.recipeContains(#"^(?:,|(?:, )?and|&)$"#) } == true)
            let introduced = visit || recommendation || subject || attributed || listed
            titles.append((shop, introduced))
            if let pair, let other = businessLabel(pair.1, corroborated: true), displayName(other) {
                titles.append((other, introduced))
            }
            previous = span.upperBound
        }
        return titles
    }

    /// Compare an authored, spoken and printed storefront independently.
    /// Repeated frames and closed captions of the same speech each count
    /// once. A second business or a sponsor makes attribution ambiguous.
    private static func namedVisit(_ caption: String, _ evidence: [SocialEvidence]) -> (name: String, town: String?)? {
        var name: String?
        var introduced = false
        var towns = [String: String]()
        enum Voice { case author, spoken, printed }
        var channels = Set<Voice>()
        for (index, block) in ([caption] + evidence.map(\.text)).enumerated() {
            guard !Task.isCancelled else { return nil }
            let text = block.asciiCafe
            guard !text.recipeContains(#"[@＠＃]|://|\b(?:sponsor\w*|promo|paid|discount|ads?|private|home|advertisement|order now)\b"#) else { continue }
            for title in storefronts(in: text) {
                if let name, name.placeWords != title.name.placeWords { return nil }
                name = title.name
                // An explicit location can be parenthesized or placed
                // after a separator. Never forward the words before the
                // title, a second field, or trailing prose to Maps.
                if let town = pairedTown(text, name: title.name, introduced: title.introduced) {
                    towns[town.townKey] = town
                    introduced = true
                }
                if title.introduced {
                    introduced = true
                    if let town = SocialVenueTimeline.visitTown(text) {
                        towns[town.townKey] = town
                    }
                    if let town = invitationTown(text) { towns[town.townKey] = town }
                }
                channels.insert(index == 0 ? .author : evidence[index - 1].kind == .speech ? .spoken : .printed)
            }
        }
        guard let name, introduced || channels.count > 1, towns.count <= 1 else { return nil }
        return (name, towns.values.first)
    }

    /// A destination before a direct recommendation belongs to the
    /// named shop. It is not another candidate for the shop's name.
    private static func invitationTown(_ text: String) -> String? {
        guard text.utf8.count <= 420, !text.contains(where: \.isNewline),
              let raw = text.recipeGroups(#"^(?:(?:when|if) you(?: are|['’]re) )?visiting ([\p{L}\p{M} ’'-]{2,60})[?,]\h+(?:try|order|check out|stop by|go to|visit|head to)\b"#).first
        else { return nil }
        return printedTown(raw)
    }

    private static func pairedTown(_ text: String, name: String, introduced: Bool) -> String? {
        guard text.utf8.count <= 280, !text.contains(where: \.isNewline),
              text.contains(where: { ",|·•—–(".contains($0) }),
              SocialVenueTimeline.publicAddressContext(text), let span = text.range(of: name) else { return nil }
        let label = String(text[..<span.lowerBound]).recipeTrim
        let heading = label.recipeContains(#"^(?:(?:my|our|the) )?(?:cafe|coffee|espresso)(?: (?:pick|stop|spot|break|date|recommendation))?(?: of the day)?:$"#)
        guard introduced || label.isEmpty || heading else { return nil }
        let suffix = String(text[span.upperBound...]).recipeTrim
        let decoration = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".!☕\u{FE0F}"))
        let trimmed = suffix.trimmingCharacters(in: decoration)
        if trimmed.hasPrefix("("), trimmed.hasSuffix(")") {
            let raw = String(trimmed.dropFirst().dropLast()).recipeTrim
            return printedTown(raw.replacingOccurrences(of: #"(?i)^in "#, with: "", options: .regularExpression))
        }
        guard let first = suffix.first, ",|·•—–".contains(first) else { return nil }
        return printedTown(String(suffix.dropFirst()).trimmingCharacters(in: decoration))
    }

    /// A store without "coffee" in the name may be identifiable in two
    /// independent channels. A cover/description is not a timed frame,
    /// so this path requires one unambiguous name and a public locality.
    // Extract only the title after a signage cue. A description needs
    // an independently named stop and exact local directory agreement.
    private static let signage: NSRegularExpression? = {
        let sign = #"\b(?i:"# + storefrontLabel + #"(?: [\p{Ll}]{1,12}){0,4} (?:reads?|says?|saying|reading|named?|words)|sign(?=\s*[:‘“"']))"#
        let title = #"\p{Lu}[\p{L}\p{M}’'-]{1,30}(?: (?:(?:&|of|the|and|de|del) )?\p{Lu}[\p{L}\p{M}’'-]{1,30}){0,4}"#
        return try? NSRegularExpression(pattern: sign + #"\s*:?\s*["“‘']?("# + title + #")(?=[.,!?"”’']|\s+\p{Ll}|$)"#)
    }()

    private static func identifiedSign(_ city: String?, caption: String, evidence: [SocialEvidence]) -> SocialCafe? {
        guard evidence.contains(where: { $0.kind == .speech }),
              evidence.contains(where: { $0.kind != .speech }) else { return nil }
        let context = SocialVenueTimeline.sharedTown(caption)
        guard let town = city ?? context, !caption.recipeContains(#"\b(?:sponsor\w*|promo|affiliate|discount|private)\b"#)
        else { return nil }
        var printed = [String: (label: String, sign: Bool)]()
        var spoken = [String]()
        for block in evidence {
            if Task.isCancelled { return nil }
            guard block.text.utf8.count <= 900, !block.text.recipeContains(#"[@＠#＃]|://|\b(?:sponsor\w*|personal|home|school|friends?|sister|family|private|contact|phone|discount|promo|affiliate|promotion|code|paid|order now)\b"#)
            else { continue }
            if block.kind == .speech {
                if spoken.count < 32 { spoken.append(" " + block.text.asciiCafe.placeWords + " ") }
                continue
            }
            guard printed.count < 24, let heading = block.text.split(whereSeparator: \.isNewline).first else { continue }
            let row = String(heading).asciiCafe.recipeTrim
            let sign = signage?.firstMatch(in: row, range: NSRange(row.startIndex..., in: row))
                .flatMap { Range($0.range(at: 1), in: row) }.map { String(row[$0]).trimmingCharacters(in: CharacterSet(charactersIn: "'’")) }
            let quoted = sign == nil ? row.recipeGroups(#"\bwords\s+["“‘']([\p{L}\p{M} ’'&-]{3,72})["”’']"#).first : nil
            guard let label = businessLabel(sign ?? quoted ?? row, corroborated: true), displayName(label),
                  !label.hasRecipeAction, label.townKey != town.townKey, label.townKey != context?.townKey,
                  !label.recipeContains(#"\b(?:my|their|our|home|household|campus|staff|school|road|street|family|team|online)\b"#)
            else { continue }
            printed[label.placeWords] = (label, sign != nil || printed[label.placeWords]?.sign == true)
        }
        var match: String?
        for (key, title) in printed {
            let token = " " + key + " "
            let linked = spoken.contains { passage in
                guard let span = passage.range(of: token) else { return false }
                let lead = String(passage[..<span.lowerBound].suffix(38))
                let tail = String(passage[span.upperBound...].prefix(64))
                return title.sign || lead.recipeContains(#"\b(?:at|chez|visit(?:ed)?|went to|arrived at|de|en|em)$"#) ||
                    tail.recipeContains(#"^(?:is|was|has) .{0,36}\b(?:shop|cafe|coffee|counter|bakery)\b"#)
            }
            guard linked else { continue }
            if match != nil { return nil }
            match = title.label
        }
        guard let match else { return nil }
        let area = context?.townKey != town.townKey ? context ?? "" : ""
        var cafe = SocialCafe(name: match, city: town, area: area)
        cafe.tag = Self(street: adjoiningStreet(match, evidence: evidence, confirmedSign: true) ?? "",
                        district: "", alternateName: nil, cityOnly: true)
        cafe.requiresLocationConfirmation = true
        return cafe
    }

    static func unlocatedShop(caption: String, evidence: [SocialEvidence]) -> SocialCafe? {
        guard let namedShop, caption.utf8.count <= 8192, evidence.count <= SocialEvidence.blockLimit else { return nil }
        let blocks = [caption] + evidence.map(\.text)
        var bytes = 0
        for block in blocks {
            guard block.utf8.count <= 8192 else { return nil }
            bytes += block.utf8.count
            if bytes > RecipeReader.limit { return nil }
        }
        guard !SocialReader.describesFiction(caption, evidence) else { return nil }
        var name: String?
        var supported = false
        let context = hasCoffeeContext(caption)
        let otherCoffee = evidence.contains {
            hasCoffeeContext($0.text) && !isShopName($0.text.recipeTrim) &&
                ($0.kind == .speech || $0.text.recipeContains(#"\b(?:latte|cappuccino|cortado|espresso|coffee shop)\b"#))
        }
        var labels = Set<String>()
        var explicitlyNamed = Set<String>()
        var introductions = [String: String]()
        let measured = blocks.contains { SocialVenueTimeline.merchandise($0) || $0.recipeContains(#"\b\d+\s*(?:g|ml|oz|cups?|tsp|tbsp|shots?)\b"#) }
        for (index, value) in blocks.enumerated() {
            let text = value.asciiCafe
            if Task.isCancelled || rejectsVisit(text) || text.recipeContains(#"\b(?:sponsor\w*|ads?|promotion|affiliate|partnership|presented by|brought to you by|promo|discount|shipping|coupon|online|phone|contact|private|residence|gifted|marketing|adverts?|advertisement|order now|tap to shop|use code)\b|\d(?:[- .]?\d){5,}"#) { return nil }
            let visual = index > 0 && evidence[index - 1].kind != .speech
            let lines = text.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
            if !measured, visual, let first = lines.first, first.count <= 72, displayName(first) {
                labels.insert(first.placeWords)
            }
            guard hasCoffeeContext(text) else { continue }
            if !measured, let shopVisit {
                for match in shopVisit.matches(in: text, range: NSRange(text.startIndex..., in: text)).prefix(8) {
                    guard let span = Range(match.range(at: 1), in: text),
                          let label = businessLabel(String(text[span]), corroborated: true),
                          !label.recipeContains(#"\b(?:my|our|family|personal|staff|friend)\b"#),
                          describesVisit(text, name: label, span: span) else { continue }
                    let lead = String(text[..<span.lowerBound].suffix(90))
                    let explicit = lead.recipeContains(
                        #"(?:^|[.!?;\n])\s*(?:(?:the|this|that|our|their) )?(?:cafe|coffee (?:shop|stop|spot|bar)) (?:is|was) (?:named|called) $"#)
                    guard !visual || explicit else { continue }
                    if explicit { explicitlyNamed.insert(label.placeWords) }
                    introductions[label.placeWords] = label
                }
            }
            if visual, addressCard(lines, city: nil, coffeeContext: context) != nil { return nil }
            for row in lines where row.utf8.count <= 900 {
                let mentions = namedShop.matches(in: row, range: NSRange(row.startIndex..., in: row))
                // This fallback can keep only one name. A second shop in
                // the same credit remains ambiguous even if its role rules
                // it out as a visit. Never choose the first by elimination.
                if mentions.count > 1 {
                    let names = Set(mentions.compactMap { match -> String? in
                        guard let span = Range(match.range, in: row),
                              let label = businessLabel(String(row[span]), corroborated: true),
                              displayName(label), isShopName(label) else { return nil }
                        return label.placeWords
                    })
                    if names.count > 1 { return nil }
                }
                for match in mentions {
                    guard let span = Range(match.range, in: row),
                          let label = businessLabel(String(row[span]), corroborated: true),
                          displayName(label), isShopName(label), describesVisit(row, name: label, span: span),
                          !label.recipeContains(#"\b(?:buy|brew|brewed|make|drink|homemade|ground|decaf|beans|sale|bundle|daily|free|specialty|sponsor|next|try|secret|instant|pour|school|syrup|iced|morning|hot)\b"#)
                    else { continue }
                    let lead = String(row[..<span.lowerBound].suffix(84)).recipeTrim
                    let tail = String(row[span.upperBound...].prefix(84))
                    if visual, lines.count == 1, label == row, isSetupLabel(label) { continue }
                    let review = index == 0 && lead.isEmpty && tail.recipeContains(#"^,\s+(?:I|we|you)\b"#)
                    guard review || !tail.recipeContains(#"^\s*(?:[,|·•—–@:/]|(?:in|at|near|on|located|from)\b)|^\.[\p{L}]{2,}\b"#),
                          name == nil || name?.placeWords == label.placeWords else { return nil }
                    name = label
                    let visit = lead.recipeContains(#"\b(?:visit(?:ed|ing)?|stopped (?:at|by)|went to|go back to|(?:first |next )?stop (?:is|was)|(?:barista|staff|team|owner) at|(?:recipe|order) from)$"#)
                    let branches = row.recipeContains(#"\b(?:locations|branches|shops)\b"#)
                    // A logo surrounded by other text is often an ad.
                    // Keep a lone title in coffee context, or a sign
                    // with a secondary storefront cue such as its hours.
                    let sign = visual && !measured && label == row && row == lines.first &&
                        ((lines.count == 1 && (context || otherCoffee)) || (lines.count == 2 && lines[1].recipeContains(
                            #"\b(?:open|hours|seating|on site|counter|bakery|pastries|coffee and)\b"#)))
                    supported = supported || visit || sign || branches
                }
            }
        }
        if introductions.count == 1, let pair = introductions.first,
           labels.contains(pair.key) || explicitlyNamed.contains(pair.key) {
            guard name == nil || name?.placeWords == pair.key else { return nil }
            name = pair.value
            supported = true
        }
        guard let name, supported else { return nil }
        var cafe = SocialCafe(name: name)
        cafe.directoryChecked = true
        cafe.requiresLocationConfirmation = true
        return cafe
    }

    /// The score measures the kind of evidence, never the number of times
    /// an overlay was sampled. A tie is ambiguous even when one name was
    /// visible much longer. A result is still only a candidate for Maps.
    private enum Clue: Int { case sign, corroborated, introduction, localized }

    /// A location slate or an arrival followed immediately by the first
    /// named stop. Neither an arbitrary capitalized title nor a change of
    /// channel, scene, or city may fill the missing locality.
    private static func adjacentVisit(_ evidence: [SocialEvidence]) -> (name: String, city: String)? {
        guard evidence.count > 1 else { return nil }
        var location: String?
        var business: String?
        for (index, source) in evidence.enumerated() {
            let intro = source.text.recipeTrim
            guard intro.count <= 160, !intro.contains("\n") else { continue }
            let speech = source.kind == .speech
            let local: String?
            if speech {
                let place = intro.recipeGroups(#"\b(?:arrived|landed|touched down|(?:got|hopped) off (?:the |a )?(?:bus|train|plane)) in ([\p{L}\p{M} ’'-]{2,60})[.!]?$"#).first
                let heading = intro.recipeGroups(#"^(?:(?:my|our|the) )?([\p{L}\p{M} ’'-]{2,60}?) coffee (?:pick|recommendation|stop|spot)(?: this (?:week|month|year))?[.!:]?$"#).first
                local = (place ?? heading).flatMap(printedTown)
            } else {
                let parts = intro.components(separatedBy: ",").map(\.recipeTrim)
                guard parts.count == 2, parts[1].count == 2, parts[1].allSatisfy(\.isUppercase) else { continue }
                local = printedTown(parts[0])
            }
            guard let town = local else { continue }
            guard location == nil || location?.townKey == town.townKey else { return nil }
            location = town
            guard evidence.indices.contains(index + 1) else { continue }
            let stop = evidence[index + 1]
            guard stop.kind == source.kind, stop.channel == source.channel,
                  (0...Int(SocialPublicPost.maxSeconds)).contains(source.position),
                  (source.position...(source.position + 8)).contains(stop.position),
                  !stop.text.recipeContains(#"\b(?:sponsor\w*|advertisement|promo|paid partnership|online|subscribe|link|discount)\b"#)
            else { continue }
            let label: String?
            if speech {
                label = stop.text.recipeGroups(#"^(?:(?:our |my |the )?(?:(?:first |next )?stop|pick) )?(?:is|was)\s+([\p{L}\p{M} ’'&-]{2,72}?)[.!]?$"#).first
            } else {
                label = stop.text.split(whereSeparator: \.isNewline).first.map { String($0).recipeTrim }
            }
            guard let label, let shop = businessLabel(label), displayName(shop), isShopName(shop),
                  town.townKey != shop.townKey else { continue }
            guard business == nil || shop.placeWords == business?.placeWords else { return nil }
            business = shop
        }
        guard let business, let location else { return nil }
        return (business, location)
    }

    static func locationClue(_ city: String?, caption: String, evidence: [SocialEvidence],
                             introductionOnly: Bool = false) -> SocialCafe? {
        guard caption.utf8.count <= 8192, evidence.count <= SocialEvidence.blockLimit, let introduction else { return nil }
        let known = localityLabel(city)
        guard city == nil || known != nil else { return nil }
        let blocks = [caption] + evidence.map(\.text)
        var remaining = RecipeReader.limit
        for block in blocks {
            guard block.utf8.count <= min(8192, remaining) else { return nil }
            remaining -= block.utf8.count
        }
        guard !hasPrivateAddress(caption, evidence: evidence), !SocialReader.describesFiction(caption, evidence) else { return nil }
        let coffee = blocks.contains(where: hasCoffeeContext)
        let coffeeElsewhere = hasCoffeeContext(caption) ||
            evidence.contains { $0.kind == .speech && hasCoffeeContext($0.text) }
        // A general discovery verb can also refer to a person or product.
        // A name without a shop descriptor needs independent visible text.
        lazy var printed = Set(evidence.filter { $0.kind != .speech }.flatMap {
            $0.text.split(whereSeparator: \.isNewline).prefix(80).compactMap { row -> String? in
                let label = String(row).recipeTrim
                guard label.count <= 72, displayName(label) else { return nil }
                return label.placeWords
            }
        })
        var areas = [String: String]()
        var cards = [String: SocialCafe]()
        var conflicts = Set<String>()
        var candidates = [String: (name: String, clue: Clue)]()
        func record(_ raw: String, clue: Clue) {
            guard let name = businessLabel(raw, corroborated: cards[raw.placeWords]?.tag?.street.isEmpty == false), name.placeWords != known?.placeWords,
                  isShopName(name) || coffee else { return }
            let key = name.placeWords
            if let previous = candidates[key], previous.clue.rawValue >= clue.rawValue { return }
            candidates[key] = (name, clue)
        }

        // Use a handle as a local spelling comparison only. Neither a
        // handle nor a name guessed by segmenting one is sent to Maps.
        let mentions = Set(caption.split(separator: "@", omittingEmptySubsequences: false).dropFirst().prefix(24).compactMap {
            part -> String? in
            let token = part.prefix { $0.isLetter || $0.isNumber || "._".contains($0) }
            let key = String(token).placeWords.replacingOccurrences(of: " ", with: "")
            return (4...40).contains(key.count) ? key : nil
        })

        for (index, block) in blocks.enumerated() where !block.isEmpty {
            let lines = block.asciiCafe.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
                .prefix(80).map { String($0).recipeTrim }
            let visual = index > 0 && evidence[index - 1].kind != .speech
            // A named shop is coffee evidence in its own right. A title
            // without a shop descriptor still needs independent context.
            if visual, let card = inlineAddress(lines) ?? addressCard(lines, city: nil, coffeeContext: coffeeElsewhere) ??
                known.flatMap({ addressCard(lines, city: $0, coffeeContext: coffeeElsewhere) }),
               !introductionOnly || isShopName(card.name) || card.tag?.street.isEmpty == false {
                areas[card.city.townKey] = card.city
                let key = card.name.placeWords
                if let prior = cards[key], prior.query.placeWords != card.query.placeWords {
                    conflicts.insert(key)
                }
                cards[key] = card
                record(card.name, clue: .localized)
            }
            for (lineIndex, line) in lines.enumerated() where line.count <= 900 {
                let clean = String(line.prefix { $0 != "#" }).recipeTrim
                let label = clean.trimmingCharacters(in: CharacterSet(charactersIn: ".!?…")).recipeTrim
                if index == 0, let heading = SocialVenueTimeline.headline(label) ??
                    captionVenue(label, caption: caption) {
                    areas[heading.town.townKey] = heading.town
                    record(heading.name, clue: .localized)
                }
                if coffee, clean.contains(","), let describedShop,
                   let match = describedShop.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
                   let title = Range(match.range(at: 1), in: clean),
                   let first = Range(match.range(at: 2), in: clean),
                   let name = businessLabel(String(clean[title])), displayName(name),
                   describesVisit(clean, name: name, span: title),
                   let location = printedTown(String(clean[first])) {
                    let second = Range(match.range(at: 3), in: clean)
                    guard let town = printedTown(String(clean[second ?? first])),
                          second == nil || location.townKey != town.townKey,
                          known == nil || known?.townKey == town.townKey else { continue }
                    var shop = SocialCafe(name: name, city: town, area: second == nil ? "" : location)
                    shop.requiresLocationConfirmation = true
                    shop.tag = Self(street: "", district: "", alternateName: nil, cityOnly: true)
                    if let prior = cards[name.placeWords], prior.query.placeWords != shop.query.placeWords {
                        conflicts.insert(name.placeWords)
                    }
                    cards[name.placeWords] = shop
                    areas[town.townKey] = town
                    record(name, clue: .localized)
                    continue
                }
                if coffee, clean.recipeContains(#"\b(?:en|visitamos|fuimos|bienvenidos)\b"#) {
                    for (order, pattern) in spanishIntroductions.enumerated() {
                        for match in pattern.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)) {
                            guard let business = Range(match.range(at: order == 0 ? 1 : 2), in: clean),
                                  let locality = Range(match.range(at: order == 0 ? 2 : 1), in: clean),
                                  let name = businessLabel(String(clean[business])), displayName(name),
                                  let town = printedTown(String(clean[locality])) else { continue }
                            areas[town.townKey] = town
                            record(name, clue: .localized)
                        }
                    }
                }
                if !introductionOnly && isShopName(label) { record(label, clue: .sign) }
                if !introductionOnly, index == 0, let title = decoratedTitle(label), !SocialVenueTimeline.promotional(caption) {
                    record(title, clue: .sign)
                }
                if visual, !introductionOnly, let signage,
                   let hit = signage.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let span = Range(hit.range(at: 1), in: line), isShopName(String(line[span])),
                   describesVisit(line, name: String(line[span]), span: span) {
                    record(String(line[span]), clue: .sign)
                }
                if visual && !introductionOnly && lineIndex + 1 < lines.count {
                    let next = lines[lineIndex + 1]
                    if let known, next.townKey == known.townKey, displayName(label) {
                        record(label, clue: .corroborated)
                    } else if ["cafe", "coffeehouse"].contains(label.placeWords) ||
                                coffeeTypes.contains(next.placeWords) {
                        let joined = label + " " + next
                        if isShopName(joined) { record(joined, clue: .sign) }
                    }
                }
                if visual && !introductionOnly && coffee && !mentions.isEmpty {
                    for length in 1...min(2, lines.count - lineIndex) {
                        let printed = lines[lineIndex..<(lineIndex + length)].joined(separator: " ")
                        guard printed.count <= 72,
                              mentions.contains(printed.placeWords.replacingOccurrences(of: " ", with: "")) else { continue }
                        record(printed, clue: .corroborated)
                    }
                }
                if hasCoffeeContext(clean) {
                    let area = clean.recipeGroups(#"\b(?:cafes?|coffee(?: shops?| spots?| stops?| crawl)?|roasters)(?: to try)? in ((?:(?:st|mt|ft)\.\s+)?[\p{L}\p{M} ’'-]{2,60}?)(?:[.!?,:;]|\s+for\b|$)"#).first.flatMap(printedTown)
                    if let area { areas[area.townKey] = area }
                    if let name = clean.recipeGroups(#"^([\p{L}][\p{L}\p{M}\d ’'&-]{1,71})\s+(?:is|was|has)\s+"#).first,
                       displayName(name) || isShopName(name) {
                        record(name, clue: area == nil ? .introduction : .localized)
                    }
                }
            }

            // Wrapped text can continue across rows in one image. A cut
            // or slide transition always ends that introduction.
            let text = visual ? lines.joined(separator: " ") : lines.joined(separator: "\n")
            let range = NSRange(text.startIndex..., in: text)
            if coffee, let reverseVisit {
                for match in reverseVisit.matches(in: text, range: range) {
                    guard let townRange = Range(match.range(at: 1), in: text),
                          let town = printedTown(String(text[townRange])),
                          let span = Range(match.range(at: 2), in: text),
                          let name = businessLabel(String(text[span])), displayName(name),
                          describesVisit(text, name: name, span: span) else { continue }
                    if !isShopName(name) {
                        // "The cafe in town is lovely" is a review. A bare
                        // trade name needs explicit naming or a selection.
                        let lead = String(text[..<townRange.lowerBound].suffix(48))
                        let link = String(text[townRange.upperBound..<span.lowerBound])
                        guard lead.recipeContains(#"\b(?:cafe|coffee shop|coffee bar) (?:in|around) $"#),
                              link.recipeContains(#"\b(?:called|named)\b"#) ||
                                lead.recipeContains(#"\b(?:favou?rite|go-to|pick|best)\b"#) || name.contains(" & ")
                        else { continue }
                    }
                    areas[town.townKey] = town
                    record(name, clue: .localized)
                }
            }
            let invitation = invitationTown(text)
            for match in introduction.matches(in: text, range: range) {
                let business = match.range(withName: "business")
                guard let label = Range(business, in: text),
                      let name = businessLabel(String(text[label])), isShopName(name) || coffee,
                      describesVisit(text, name: name, span: label) else { continue }
                let locality = Range(match.range(withName: "town"), in: text)
                // An unqualified stop in a list is not evidence for a
                // single venue. Evaluate it with its heading and peers.
                if locality == nil, !isShopName(name),
                   text[..<label.lowerBound].suffix(40).range(of: #"(?i)\b(?:first|next|last|final) stop\h*[:—–-]\h*$"#,
                                                              options: .regularExpression) != nil { continue }
                if locality == nil, let invitation, name.townKey == invitation.townKey { continue }
                // A literal, multiword display title after a visit can be
                // followed by the same town as the post's city tag. Never
                // search a username, split a token or use just its suffix.
                if text[..<label.lowerBound].last == "@" {
                    guard let known, let locality, known.townKey == String(text[locality]).townKey,
                          name.contains(" "), displayName(name), !name.contains(where: \.isNumber) else { continue }
                }
                let setting = match.range(withName: "setting").location != NSNotFound
                if match.range(withName: "trial").location != NSNotFound, locality == nil { continue }
                if match.range(withName: "described").location != NSNotFound {
                    guard locality != nil, displayName(name), text[..<label.lowerBound].last != "@" else { continue }
                }
                if setting {
                    guard displayName(name), isShopName(name), text[..<label.lowerBound].last != "@" else { continue }
                }
                if match.range(withName: "discovery").location != NSNotFound {
                    guard locality != nil, (displayName(name) && isShopName(name)) ||
                        (!visual && printed.contains(name.placeWords)) else { continue }
                }
                if let town = locality {
                    // A location preposition also introduces everyday
                    // surroundings. A bare noun phrase needs independent
                    // signage or a distinctive name before a Maps lookup.
                    guard displayName(name) || (known != nil && isShopName(name)) || printed.contains(name.placeWords) else { continue }
                    let textTown = String(text[town])
                    guard textTown.range(of: #" (?:and|or|to) \p{Lu}\p{L}"#, options: .regularExpression) == nil else { continue }
                    // A review often continues directly after the town.
                    // Trim only on a proper-name to lowercase transition
                    // for a named store. Never forward that prose to Maps.
                    var place = known?.townKey == textTown.townKey ? known : printedTown(textTown)
                    let visit = String(text[..<label.lowerBound].suffix(64))
                    if place == nil, displayName(name), isShopName(name) ||
                        visit.recipeContains(#"\b(?:we|i) (?:ordered|tried|drank|bought|had) at\s+$"#),
                       let end = textTown.range(of: #"^\p{Lu}[\p{L}\p{M}’'-]{1,30}(?: (?:(?:of|the|de|del|la) )?\p{Lu}[\p{L}\p{M}’'-]{1,30}){0,3}(?= \p{Ll})"#, options: .regularExpression) {
                        place = printedTown(String(textTown[end]))
                    }
                    guard let area = place else { continue }
                    if let pair = placePair(area, suffix: text[town.upperBound...], known: known) {
                        areas[area.townKey] = nil
                        areas[pair.city.townKey] = pair.city
                        var shop = SocialCafe(name: name, city: pair.city, area: pair.area)
                        shop.tag = Self(street: "", district: "", alternateName: nil, cityOnly: true)
                        shop.requiresLocationConfirmation = true
                        if let prior = cards[name.placeWords], prior.query.placeWords != shop.query.placeWords {
                            conflicts.insert(name.placeWords)
                        }
                        cards[name.placeWords] = shop
                    } else {
                        areas[area.townKey] = area
                    }
                    record(name, clue: .localized)
                } else if displayName(name), isShopName(name),
                          let lead = Range(match.range, in: text),
                          let place = precedingTown(in: text, before: lead.lowerBound) {
                    areas[place.townKey] = place
                    record(name, clue: .localized)
                } else if displayName(name), isShopName(name), text[label.upperBound...].first == "," {
                    let places = text[label.upperBound...].dropFirst().prefix { !"!?.;".contains($0) }
                        .components(separatedBy: ",").map(\.recipeTrim)
                    if places.count == 2, let area = printedTown(places[0]), let town = printedTown(places[1]),
                       area.townKey != town.townKey {
                        var shop = SocialCafe(name: name, city: town, area: area)
                        shop.requiresLocationConfirmation = true
                        shop.tag = Self(street: "", district: "", alternateName: nil, cityOnly: true)
                        cards[name.placeWords] = shop
                        areas[town.townKey] = town
                        record(name, clue: .localized)
                    } else if setting, let town = printedTown(places[0]) {
                        areas[town.townKey] = town
                        record(name, clue: .localized)
                    } else { record(name, clue: .introduction) }
                } else if match.range.location != business.location,
                          displayName(name) || isShopName(name) {
                    record(name, clue: .introduction)
                }
            }
        }
        if known == nil, areas.isEmpty, candidates.count <= 1, let stop = adjacentVisit(evidence),
           candidates.isEmpty || candidates[stop.name.placeWords] != nil {
            areas[stop.city.townKey] = stop.city
            record(stop.name, clue: .localized)
        }
        if known == nil, areas.count <= 1, candidates.count <= 1, coffee,
           let visit = namedVisit(caption, evidence),
           let town = visit.town ?? SocialVenueTimeline.visitTown(caption),
           areas.isEmpty || areas[town.townKey] != nil,
           candidates.isEmpty || candidates[visit.name.placeWords] != nil {
            let name = visit.name
            if let range = caption.range(of: town, options: [.caseInsensitive, .diacriticInsensitive]),
               let pair = placePair(town, suffix: caption[range.upperBound...], known: nil) {
                var shop = SocialCafe(name: name, city: pair.city, area: pair.area)
                shop.requiresLocationConfirmation = true
                shop.tag = Self(street: "", district: "", alternateName: nil, cityOnly: true)
                areas[town.townKey] = nil
                areas[pair.city.townKey] = pair.city
                cards[name.placeWords] = shop
            } else { areas[town.townKey] = town }
            record(name, clue: .localized)
        }
        if coffee, cards.isEmpty, candidates.count <= 1, areas.count <= 1,
           candidates.values.first?.clue != .localized,
           let sign = identifiedSign(known, caption: caption, evidence: evidence),
           candidates.isEmpty || candidates[sign.name.placeWords] != nil,
           areas.isEmpty || areas[sign.city.townKey] != nil || areas[sign.area.townKey] != nil { return sign }
        if introductionOnly, candidates.isEmpty, areas.isEmpty, let known, coffee {
            return SocialVenueTimeline.signDuringVisit(in: known, caption: caption, evidence: evidence)
        }
        guard areas.count <= 1, let town = known ?? areas.values.first,
              areas.isEmpty || areas[town.townKey] != nil,
              let highest = candidates.values.map(\.clue.rawValue).max(),
              !introductionOnly || highest == Clue.localized.rawValue else { return nil }
        if known == nil, highest < Clue.localized.rawValue {
            guard SocialVenueTimeline.sharedTown(caption, evidence: evidence)?.townKey == town.townKey,
                  !blocks.contains(where: { SocialVenueTimeline.promotional($0) || SocialVenueTimeline.merchandise($0) || rejectsVisit($0) })
            else { return nil }
        }
        let strongest = candidates.values.filter { $0.clue.rawValue == highest }
        guard strongest.count == 1, let name = strongest.first?.name, name.placeWords != town.placeWords,
              !conflicts.contains(name.placeWords) else { return nil }
        if let card = cards[name.placeWords] { return card }
        var cafe = SocialCafe(name: name, city: town)
        if known != nil, strongest.first?.clue != .sign, isShopName(name),
           let area = spokenDistrict(in: evidence, city: town, name: name) {
            cafe.area = area
        }
        cafe.tag = Self(street: adjoiningStreet(name, evidence: evidence) ?? "", district: "", alternateName: nil, cityOnly: true)
        if cafe.area.isEmpty, cafe.tag?.street.isEmpty == true {
            // Require the complete visit within a single observation. Never
            // attach a code on its own, or mix places across scenes.
            let visits = blocks.compactMap { SocialVenueTimeline.regionalVisit($0, name: name, town: town) }
            if let one = visits.first, visits.allSatisfy({ $0.tag?.regionCode == one.tag?.regionCode }) {
                cafe.includeRegion(from: one)
            }
        }
        cafe.requiresLocationConfirmation = true
        return cafe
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
        // The same business can have more than one address. A printed
        // card for one branch cannot change a platform pin for another.
        // Require review and do not carry over the conflicting district.
        if cafes.count == 1, let printed = cafes.first, tag.cityOnly != true,
           let card = printed.tag, card.cityOnly == true, !card.street.isEmpty,
           printed.name.placeWords == shop.name.placeWords, !printed.confirmedManually,
           !printed.hasAddressToReview, printed.selectedID == nil {
            let otherTown = !shop.city.isEmpty && !printed.city.isEmpty && printed.city.townKey != shop.city.townKey
            let otherStreet = !tag.street.isEmpty &&
                SocialCafeTag.streetKey(card.street) != SocialCafeTag.streetKey(tag.street)
            if otherTown || otherStreet {
                var verified = shop
                verified.tip = printed.tip
                verified.requiresLocationConfirmation = true
                verified.selectedID = nil
                cafes = [verified]
                incomplete = true
                return
            }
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
        merged.includeRegion(from: previous)
        if shop.area.hasSuffix("."), shop.area.agreesWithArea(previous.city.placeWords) {
            merged.area = previous.city
        }
        merged.tip = previous.tip
        cafes[index] = merged
    }
}

extension String {
    var townKey: String {
        var words = placeWords.split(separator: " ").map { $0 == "harbour" ? "harbor" : String($0) }
        if words.count > 1, let prefix = ["st": "saint", "mt": "mount", "ft": "fort"][words[0]] {
            words[0] = prefix
        }
        return words.joined(separator: " ")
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

extension SocialCafeTag {
    private static let storeIntroduction: String = {
        let shop = #"(?:stop|place|spot|cafe|shop|pick|favou?rite|roastery)"#
        let drink = #"(?:coffee|espresso|cold brew|matcha|latte|cappuccino)"#
        let selection = shop + "(?: for " + drink + #"| (?:we|i) (?:visited|tried))? (?:is|was)"#
        let visit = #"(?:visit(?:ed|ing)?|(?:stopped|arrived|we are|i am|"# + drink + #") at|(?:stopped|swung) by|(?:went|head(?:ed|ing)?|welcome|back|go|going) to)"#
        return "(?:" + visit + "|" + selection + "|" + shop + #" (?:(?:is|was) )?(?:called|named)|this is|stop:|check(?:ed|ing)? out|review of|recommend)"#
    }()

    /// Keep original indices. Folding case, accents or OCR spacing first
    /// can move a subsequent label away from its actual location cue.
    private static let storeLabel: NSRegularExpression? = {
        let cafe = #"(?i:caf(?:e\u0301?|\u00e9)|cafeter[ií]a|kaffee|coffeehouse)"#
        let category = cafe + #"|(?i:coffee(?:\h+(?:roasters|bar|house|shop|room|co(?:mpany|\.)?|&\h+tea))?|coffeeshop|roasters|roastery|espresso(?:\h+bar)?)"#
        func labels(_ word: String, wrapped: Bool) -> String {
            let join = #"\h+(?:(?:&|of|the|de|del|la|le|y)\h+)?"#
            let title = word + "(?:" + join + word + "){0,3}"
            let suffix = word + "(?:(?:" + join + #"|\h+and\h+)"# + word + "){0,3}?"
            let type = "(?:" + category + ")"
            let inline = cafe + #"\h+"# + title + "|" + suffix + #"\h+"# + type
            guard wrapped else { return inline }
            let line = #"\h*\R\h*"#, end = #"(?=\h*(?:$|\R|[,|·•–—]))"#
            return inline + "|" + cafe + line + title + end + "|" + suffix + line + type + end
        }
        // Spoken transcriptions drop capitalization. Only accept lower
        // case after a visit or direct introduction, on the same line.
        let lead = #"(?i:\b"# + storeIntroduction + #"\h+)"#
        let boundary = #"(?!(?i:and|then|in|on|at|by|for|to|is|has|was|near|where|with|serves|opens|just|before|after|makes|next|stop|renamed|moved|closed|try(?:ing)?|check(?:ed|ing)?|out|recommend|visit(?:ed|ing)?|finally|review of|instead of)\b)"#
        let spoken = labels(boundary + #"\p{Ll}[\p{L}\p{M}’'-]{1,30}"#, wrapped: false)
        let printed = labels(boundary + #"(?:[dl]['’])?\p{Lu}[\p{L}\p{M}’'-]{1,30}"#, wrapped: true)
        return try? NSRegularExpression(pattern: #"(?<![\p{L}\p{N}@＠.#＃_/’'-])(?:"# +
            lead + "(" + spoken + #")|(?:\d{1,2}\.)?("# + printed + #"))(?![\p{L}\p{N}@＠_’'-])"#)
    }()

    /// Category, guide or menu vocabulary alone is not distinctive.
    private static let commonTerms = routineWords.union(genericLabels.flatMap { $0 }).union([
        "the", "and", "of", "guide", "hop", "hopping", "recommendations", "tour", "visits", "drink",
        "regular", "organic", "fair", "trade", "french", "press", "espresso", "cool", "black", "top",
        "find", "everyday", "whipped", "cinnamon", "coconut", "vanilla", "caramel", "chocolate", "decaf",
        "shot", "brown", "sugar", "cream", "syrup", "roasters", "roastery", "bar", "new", "local",
        "quality", "friendly", "spots", "favorites", "favourites", "tasting", "travel", "good", "day",
        "life", "crawl", "weekend", "weekly", "atmosphere", "vibes", "cold", "creamy", "powdered",
        "frozen", "salted", "spice", "pumpkin", "bean", "blend", "grounds", "single", "origin"
    ])

    private static func storefrontContext(_ name: String, before: String, after: String) -> Bool {
        let lead = before.recipeTrim
        // A receipt, credit or contact field can contain a person's name
        // ending with a business word. A colon alone is not a venue label.
        let marker = #"[\h📌📍☕\uFE0F•·|–—-]*$"#
        if lead.recipeContains("[:：]" + marker),
           !lead.recipeContains(#"\b(?:caf(?:e\u0301?|\u00e9)s?|coffee (?:shops?|stops?|spots?|tour|guide)|places?|stores?|locations?|venues?|stops?|shops?|spots?)(?: \d{1,2})?[:：]"# + marker) {
            return false
        }
        guard !lead.recipeContains(#"\b"# + documentRole + #"[\s:#：.·|–—-]*$"#)
        else { return false }
        let detail = String(after.drop(while: { $0.isWhitespace || ",:|·•–—-".contains($0) }))
        guard !SocialRecipeDrafts.beginsMeasurement(detail), !detail.recipeContains(#"^\p{Sc}\h*\d"#),
              name.placeWords.split(separator: " ").contains(where: { !commonTerms.contains(String($0)) }),
              !name.recipeContains(#"\b(?:friends?|family|personal|my|our|their|sponsor|advert|team|free|homemade|skip|buy|brew|make|beans?|instant|gift|mug|perfect|syrup|sugar|milk|mocha|shots?|tasting|photo of|picture of)\b"#),
              !lead.recipeContains(#"(?:[@＠]|[#＃](?!\d)|://|\bwww\.)\S+$|\b(?:rumou?r|instead of|bags? of|beans from|heard about|thinking about|mailto:|ad|deal|recipe|product|order|at home)[: |]*$"#),
              !lead.recipeContains(#"(?:n['’]t|\b(?:plan to|almost|never|not|avoid\w*|wish|passed on|office|trained|manager|lives?|available|brand|coupon|gifted|products?|someone|tell us))\b[^.!?;\n]{0,50}$"#),
              !after.recipeContains(#"^(?:['’]s)?\s+(?:beans?|blend|grounds?|syrup|mugs?|bag|kettle|grinder|maker|machine|subscription|packaging|coupon|promo|recipe|menu|sale|kit|home kit|powder|with (?:oat|milk|ice)|at home|in (?:a|the) (?:cup|mug|bowl|oven|pan|jar|glass))\b|^\.[\p{L}]{2,}\b"#)
        else { return false }

        // A business can be a stop, the subject of an action, the name
        // attached to a place or a standalone label on a list or card.
        let invitation = #"(?:took|brought|bring) (?:us|me|you|(?:my|our) \p{L}+) to"#
        let stop = lead.recipeContains(#"\b(?:"# + storeIntroduction + "|" + invitation + #"|at|tr(?:y|ied|ying)|show you|finally|next|loved|found|see is)$"#)
        let subject = after.recipeContains(#"^\h+(?:in|near|located|has|opened|opens|serves|roasts|makes|just opened|is located|where)\b"#)
        let pinned = lead.last.map { ["📍", "📌", "☕", "☕️"].contains($0) } == true
        let rowStart = before.last(where: { !$0.isWhitespace || $0.isNewline })?.isNewline ?? true
        let label = (pinned || rowStart || before.recipeContains(#"(?:[.?!:;,|·•–—(]|\b(?:and|then)|\b\d{1,2}[.)-]?)\h*$"#)) &&
            after.recipeContains(#"^\h*(?:$|[^\p{L}\p{N}\h]|\d{1,2}[.)-]|\b(?:and|then|at|by)\b)"#)
        return stop || subject || label
    }

    /// Search candidates only. Establish locality and directory identity
    /// independently before offering a location.
    static func explicitStores(in text: String) -> [(name: String, span: Range<String.Index>)] {
        guard let storeLabel, !Task.isCancelled, text.utf8.count <= 8192, hasCoffeeContext(text),
              !SocialReader.rejections(text, []).cafes,
              !SocialVenueTimeline.promotional(text), !SocialVenueTimeline.merchandise(text),
              !text.recipeContains(#"\b(?:ads?|gifted|paid|advert|partnership|collab(?:oration)?|deals?|giveaway|gift guide|shop now|link in bio|use code)\b|\d+\h*%"#)
        else { return [] }
        // A tight numbered list (1.Name) resembles a domain. Only
        // separate its marker for the context check, never for the span.
        let context = text.replacingOccurrences(of: #"(?<!\S)(\d{1,2})\.(?=\p{Lu})"#, with: "$1. ", options: .regularExpression)
        guard SocialVenueTimeline.publicAddressContext(context) else { return [] }
        var shops = [(name: String, span: Range<String.Index>)]()
        for match in storeLabel.matches(in: text, range: NSRange(text.startIndex..., in: text)).prefix(97) {
            let range = match.range(at: match.range(at: 1).location == NSNotFound ? 2 : 1)
            guard !Task.isCancelled, let span = Range(range, in: text) else { continue }
            let raw = text[span].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let before = text[..<span.lowerBound].suffix(96)
            let after = String(text[span.upperBound...].prefix(64))
            guard let name = businessLabel(raw, corroborated: true), isShopName(name), suitableForLookup(name),
                  describesVisit(text, name: name, span: span),
                  storefrontContext(name, before: String(before), after: after) else { continue }
            if text[span].contains(where: \.isNewline) {
                // Only join two whole rows of one wrapped sign.
                let row = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
                guard String(row).recipeContains(#"^[\h📌📍☕#•·]*(?:\d{1,2}[.):\-]?\h*)?$"#) else { continue }
            }
            shops.append((name, span))
        }
        return shops
    }
}
#endif
