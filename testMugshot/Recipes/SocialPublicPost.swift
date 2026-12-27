#if DEBUG
import Foundation
import CoreFoundation

/// The page and its signed playback address live only for this import.
/// A link, image, thumbnail, embed or player is never evidence of a movie.
struct SocialPublicPost: Sendable {
    let page: SocialPostLink
    let credit: SocialPreviewCredit
    let caption: String
    let movie: URL?
    struct Album: Sendable {
        // Preserve gaps. A missing card cannot join a method to a different recipe.
        let pages: [URL?]
        let truncated: Bool
        /// Text on a specific public slide is independent of its image
        /// transfer. Older callers can supply just the ordered page URLs.
        var altTexts: [String?] = []

        func altText(at index: Int) -> String? {
            guard pages.indices.contains(index), altTexts.indices.contains(index) else { return nil }
            return altTexts[index]
        }
    }
    var album: Album?
    var subtitles: URL?
    var subtitleAlternate: URL?
    var movieAlternate: URL?
    var duration: Double?
    var languageHint: String?
    /// These belong to the validated post. They are never evidence that
    /// the movie was opened, or a replacement for a creator's caption.
    var cover: URL?
    var accessibilityText: String?
    var additionalDescription: String?
    var missingDescription = false
    /// A warning on this post survives even when its description cannot
    /// safely contribute a name or an ingredient. Keep no discarded text.
    var secondaryRejections = SocialReader.Rejections()
    /// Conflicts are scoped to a named preparation on this post. They do
    /// not invalidate a place tag or promote a second recipe.
    var captionDoseConflicts = Set<String>()
    var taggedCafe: SocialCafe?
    var venueToCheck: SocialCafe?
    /// A town can qualify a name in this post. It is never a venue itself.
    var taggedCity: String?
    /// The platform may identify the tagged entity as a different kind
    /// of venue. A repeated pin with the same name is not a second place.
    /// Scope this counterevidence to the current read and that name only.
    var nonCafeTag: String?

    func permitsCafe(_ name: String) -> Bool {
        guard !secondaryRejections.excludes(name) else { return false }
        guard let nonCafeTag else { return true }
        return name.placeWords != nonCafeTag.placeWords
    }

    /// Filter the pin before it can replace a different shop read from
    /// the movie. Keep unrelated location and privacy checks intact.
    func checkingTitles(_ notices: SocialReader.Rejections) -> Self {
        var copy = self
        copy.secondaryRejections.useTitles(from: notices)
        if let tag = taggedCafe, !copy.permitsCafe(tag.name) { copy.taggedCafe = nil }
        if let venue = venueToCheck, !copy.permitsCafe(venue.name) { copy.venueToCheck = nil }
        return copy
    }

    static let pageLimit = 3 * 1024 * 1024
    static let maxSeconds: Double = 600

    static func supports(_ link: SocialPostLink) -> Bool {
        switch link.platform {
        case .instagram:
            // A short share can only issue a HEAD. Even /share/p/ must
            // resolve directly to a Reel before we request a page body.
            if link.isShort { return true }
            return link.identity.hasPrefix("https://www.instagram.com/reel/") && link.url.lastPathComponent.count <= 28
        case .tiktok:
            return link.isShort || link.url.path.contains("/video/") || link.url.path.contains("/photo/")
        }
    }

    /// TikTok's photo page is a shell. The same public post's detail page
    /// includes its ordered images. Only change the type segment of a
    /// validated URL. Verify the original ID, author and photo payload below.
    static func detailURL(_ page: SocialPostLink) -> URL? {
        guard !page.isShort, supports(page) else { return nil }
        switch page.platform {
        case .tiktok:
            return URL(string: page.identity.replacingOccurrences(of: "/photo/", with: "/video/"))
        case .instagram:
            return URL(string: page.identity + "/")
        }
    }

    /// Only follow a short link to a concrete post on the same service.
    /// SocialPostLink drops all tracking parameters before the next request.
    static func destination(_ location: String, for short: SocialPostLink) throws -> SocialPostLink {
        guard short.isShort, supports(short), let host = short.url.host,
              location.utf8.count <= 4096, !location.hasPrefix("//"),
              !location.contains("\\"), location.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw RecipeImportError.unsupported }
        // A rooted Location inherits the vetted origin. Never resolve a
        // network-path reference, path traversal or a second short link.
        let address = location.hasPrefix("/") ? "https://" + host + location : location
        guard let target = SocialPostLink(address),
              !target.isShort, target.platform == short.platform, supports(target) else {
            throw RecipeImportError.unsupported
        }
        return target
    }

    static func photoURL(_ raw: String) -> URL? {
        mediaURL(raw, hostPattern: #"^p[0-9]{1,4}(?:-[a-z0-9-]{1,50})?\.tiktokcdn(?:-us|-eu)?\.com$"#)
    }

    static func coverURL(_ raw: String, for platform: SocialPostLink.Platform) -> URL? {
        switch platform {
        case .tiktok: return photoURL(raw)
        case .instagram:
            return mediaURL(raw, hostPattern: #"^scontent[a-z0-9-]{0,50}(?:\.[a-z0-9-]{1,40}){0,2}\.(?:cdninstagram\.com|fbcdn\.net)$"#)
        }
    }

    static func movieURL(_ raw: String, for platform: SocialPostLink.Platform) -> URL? {
        switch platform {
        case .tiktok:
            return mediaURL(raw, hostPattern: #"^v[0-9]{1,4}[a-z0-9-]{0,54}(?:\.[a-z0-9-]{1,40}){0,2}\.(?:tiktok\.com|tiktokcdn(?:-us|-eu)?\.com|tiktokv\.(?:us|com))$"#)
        case .instagram:
            return mediaURL(raw, hostPattern: #"^(?:scontent|video)[a-z0-9-]{0,50}(?:\.[a-z0-9-]{1,40}){0,2}\.(?:cdninstagram\.com|fbcdn\.net)$"#)
        }
    }

    private static func mediaURL(_ raw: String, hostPattern: String) -> URL? {
        guard raw.utf8.count <= 8192, raw.hasPrefix("https://"),
              raw.utf8.allSatisfy({ $0 > 32 && $0 < 127 && $0 != 92 }),
              let parts = URLComponents(string: raw), parts.scheme == "https",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let host = parts.host, parts.percentEncodedHost == host, host.count <= 253,
              parts.path.count > 1, let url = parts.url, url.host == host else { return nil }
        // The destination must be a playback host. Never dereference a link in
        // a description, a media proxy, a user-selected host or a manifest.
        guard host.range(of: hostPattern, options: .regularExpression) != nil else { return nil }
        return url
    }

    private typealias Object = [String: Any]

    static func parse(_ data: Data, for page: SocialPostLink, requested: SocialPostLink) throws -> Self {
        guard !page.isShort, supports(page), supports(requested),
              requested.acceptsPreview(original: requested.url.absoluteString, resolved: page.identity),
              data.count <= pageLimit, let html = String(data: data, encoding: .utf8) else {
            throw RecipeImportError.unsupported
        }
        // Only inspect inline JSON data from the public page. Do not run scripts.
        var remaining = html[...]
        for _ in 0..<512 {
            try Task.checkCancellation()
            guard let tag = remaining.range(of: "<script", options: .literal),
                  let start = remaining[tag.upperBound...].firstIndex(of: ">"),
                  let end = remaining[start...].range(of: "</script>", options: .literal) else { break }
            let attributes = remaining[tag.upperBound..<start]
            let body = remaining[remaining.index(after: start)..<end.lowerBound]
            remaining = remaining[end.upperBound...]
            guard attributes.utf8.count <= 2048, body.utf8.count <= 1_572_864,
                  isDataScript(attributes, for: page.platform) else { continue }
            switch page.platform {
            case .tiktok:
                guard let root = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? Object else { continue }
                return try tikTok(root, page: page, requested: requested)
            case .instagram:
                guard body.contains(#""xig_polaris_media""#),
                      let root = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? Object,
                      let media = instagramMedia(in: root, code: page.url.lastPathComponent) else { continue }
                return try instagram(media, page: page, requested: requested)
            }
        }
        throw RecipeImportError.unreadable
    }

    /// Read attributes as tokens. A data-id, a quoted fragment in a
    /// different attribute or an external script cannot identify a post.
    private static func isDataScript(_ attributes: Substring, for platform: SocialPostLink.Platform) -> Bool {
        guard attributes.first?.isWhitespace == true, attributes.contains("application/json") else { return false }
        var id: Substring?, type: Substring?
        var rest = attributes.drop(while: \.isWhitespace)
        while !rest.isEmpty {
            let key = rest.prefix { !$0.isWhitespace && $0 != "=" }
            guard !key.isEmpty else { return false }
            rest = rest[key.endIndex...].drop(while: \.isWhitespace)
            var value = Substring()
            if rest.first == "=" {
                rest = rest.dropFirst().drop(while: \.isWhitespace)
                if let quote = rest.first, quote == "'" || quote == "\"" {
                    rest = rest.dropFirst()
                    guard let end = rest.firstIndex(of: quote) else { return false }
                    value = rest[..<end]
                    rest = rest[end...].dropFirst()
                    if let next = rest.first, !next.isWhitespace { return false }
                } else {
                    value = rest.prefix { !$0.isWhitespace }
                    rest = rest[value.endIndex...]
                }
                rest = rest.drop(while: \.isWhitespace)
            }
            switch key.lowercased() {
            case "type":
                guard type == nil else { return false }
                type = value
            case "id":
                guard id == nil else { return false }
                id = value
            case "src": return false
            default: break
            }
        }
        return type == "application/json" && (platform == .instagram || id == "__UNIVERSAL_DATA_FOR_REHYDRATION__")
    }

    private static func boolean(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    private static func caption(_ value: Any?) throws -> String {
        guard let text = value as? String else { return "" }
        guard text.utf8.count <= 8192 else { throw RecipeImportError.tooLarge }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private struct DescriptionChecks {
        var dropped = false
        var rejected = SocialReader.Rejections()
        var captionDoseConflicts = Set<String>()

        mutating func check(_ text: String) {
            rejected = rejected.including(SocialReader.rejections(text, [], fragment: true))
        }
    }

    private static func visibleOnTikTok(_ post: Object) -> Bool {
        (post["takeDown"] == nil || (post["takeDown"] as? Int == 0 && boolean(post["takeDown"]) == nil)) &&
        ["secret", "forFriend", "isReviewing", "isContentClassified", "isProhibited"].allSatisfy {
            post[$0] == nil || boolean(post[$0]) == false
        }
    }

    /// A plain description belongs to the enclosing post. A separately
    /// attributed record must not contradict that verified binding.
    private static func belongsToPost(_ fields: Object, post: Object) -> Bool {
        func matches(_ claim: Any?, _ known: Any?) -> Bool {
            guard let claim else { return true }
            guard let id = claim as? String, !id.isEmpty, id.utf8.count <= 128 else { return false }
            return id == known as? String
        }
        let author = post["author"] as? Object
        guard ["id", "itemId", "item_id"].allSatisfy({ matches(fields[$0], post["id"]) }),
              ["authorId", "author_id"].allSatisfy({ matches(fields[$0], author?["id"]) }),
              visibleOnTikTok(fields), fields["privateItem"] == nil || boolean(fields["privateItem"]) == false else { return false }
        guard let raw = fields["author"] else { return true }
        guard let byline = raw as? Object, byline["uniqueId"] != nil || byline["id"] != nil else { return false }
        return matches(byline["uniqueId"], author?["uniqueId"]) && matches(byline["id"], author?["id"]) &&
            (byline["privateAccount"] == nil || boolean(byline["privateAccount"]) == false)
    }

    /// Only complete a shortened caption when every distinct version on
    /// this post is a copy or an explicitly truncated prefix of one text.
    private static func writtenDescription(_ post: Object, checks: inout DescriptionChecks) throws -> String {
        let primary = try caption(post["desc"])
        if let raw = post["desc"], !(raw is NSNull || raw is String) { checks.dropped = true }
        guard let raw = post["contents"], !(raw is NSNull) else { return primary }
        // A post can split one description into runs around links, tags
        // and mentions. Limit the number of independent alternatives,
        // not the number of formatting runs in an ordinary caption.
        guard let items = raw as? [Any], items.count <= 1024 else { checks.dropped = true; return primary }
        func suffixLength(_ text: String) -> Int { text.hasSuffix("…") ? 1 : (text.hasSuffix("...") ? 3 : 0) }
        let complete = !primary.isEmpty && suffixLength(primary) == 0
        var budget = 8 * 8192
        var texts = Set<String>()
        var noticeBudget = budget
        var notices = [primary]
        for item in items {
            guard let fields = item as? Object else { checks.dropped = true; continue }
            guard let value = fields["desc"], !(value is NSNull), belongsToPost(fields, post: post) else { continue }
            guard value is String, let text = try? caption(value) else { checks.dropped = true; continue }
            guard !text.isEmpty, text != primary else { continue }
            // Retain the order of ordinary formatting runs and repeats
            // only for the veto below. Never promote joined descriptions.
            noticeBudget -= text.utf8.count
            if noticeBudget >= 0 { notices.append(text) }
            guard !texts.contains(text) else { continue }
            budget -= text.utf8.count
            guard budget >= 0 else { checks.dropped = true; break }
            if complete && primary.contains(text) { continue }
            guard texts.count < 8 else { checks.dropped = true; break }
            texts.insert(text)
        }
        if !primary.isEmpty { texts.insert(primary) }
        guard let full = texts.max(by: { $0.count < $1.count }) else { return primary }
        let compatible = texts.allSatisfy { text in
            if text == full { return true }
            let suffix = suffixLength(text)
            let prefix = text.dropLast(suffix)
            return suffix > 0 && prefix.count >= 4 && full.count > text.count && full.hasPrefix(prefix)
        }
        if compatible && !checks.dropped { return full }
        // Alternate languages and conflicting doses are never combined.
        // A valid primary remains authoritative. A missing or shortened
        // primary with no unique completion must not look complete.
        for text in texts where text != primary { checks.check(text) }
        // A residence label and its address, or a refusal and its
        // subject, may span fields. An incomplete safety scan cannot
        // authorize a directory query, even with a complete recipe.
        if noticeBudget < 0 || SocialCafeTag.hasPrivateAddress(notices.joined(separator: "\n"), evidence: []) {
            checks.rejected.cafes = true
        }
        if primary.isEmpty || suffixLength(primary) > 0 {
            checks.dropped = true
        } else if !checks.dropped {
            let others = texts.filter { $0 != primary && suffixLength($0) == 0 }
            checks.captionDoseConflicts = SocialRecipeDrafts.captionDoseConflicts(primary, variants: others)
        }
        return primary
    }

    private static func altText(_ owner: Object, keys: [String] = ["altText", "alt_text"],
                                excluding copies: [String], checks: inout DescriptionChecks) -> String? {
        var texts = Set<String>()
        var invalid = false
        for key in keys {
            guard let value = owner[key], !(value is NSNull) else { continue }
            guard let raw = value as? String, raw.utf8.count <= 2048 else { invalid = true; continue }
            let text = raw.recipeTrim
            if text.isEmpty || copies.contains(text) { continue }
            guard !raw.recipeContains(#"[<>]|:\s*//|\bwww\.|[\p{Cc}&&[^\r\n\t]]|[\u202a-\u202e\u2066-\u2069]"#)
            else {
                // A link or markup cannot supply an ingredient. An
                // accompanying warning can still rule one out.
                checks.check(text)
                invalid = true
                continue
            }
            texts.insert(text)
        }
        guard !invalid, texts.count <= 1 else {
            checks.dropped = true
            for text in texts { checks.check(text) }
            return nil
        }
        return texts.first
    }

    /// Only the directly labeled description on this image can fill this
    /// slot. Never search arbitrary fields or use another image's text.
    private static func slideDescriptions(_ images: ArraySlice<Any>, title: String, description: String,
                                          caption: String, checks: inout DescriptionChecks) -> [String?] {
        var remaining = 8192
        return images.map { image in
            guard let fields = image as? Object,
                  let text = altText(fields, excluding: [title, description, caption], checks: &checks) else { return nil }
            guard text.utf8.count <= remaining else {
                checks.dropped = true
                checks.check(text)
                return nil
            }
            remaining -= text.utf8.count
            return text
        }
    }

    /// The platform-specific category wins when present. Null and blank
    /// labels should not hide an explicit category on the same place.
    private static func locationFields(_ raw: Any?, primary: String) -> Object? {
        guard var fields = raw as? Object else { return nil }
        if fields[primary] is NSNull || (fields[primary] as? String)?.recipeTrim.isEmpty == true {
            fields[primary] = nil
        }
        return fields
    }

    private static func tikTok(_ root: Object, page: SocialPostLink, requested: SocialPostLink) throws -> Self {
        guard let scope = root["__DEFAULT_SCOPE__"] as? Object,
              let detail = scope["webapp.video-detail"] as? Object,
              detail["statusCode"] as? Int == 0, boolean(detail["statusCode"]) == nil,
              let info = detail["itemInfo"] as? Object, let post = info["itemStruct"] as? Object,
              let id = post["id"] as? String, id == page.url.lastPathComponent,
              let author = post["author"] as? Object, let creator = author["uniqueId"] as? String,
              "@" + creator == page.url.pathComponents[1],
              boolean(author["privateAccount"]) == false, boolean(post["privateItem"]) == false,
              visibleOnTikTok(post),
              let credit = SocialPreviewCredit(request: requested, original: requested.url.absoluteString, resolved: page.identity)
        else { throw RecipeImportError.unsupported }
        var checks = DescriptionChecks()
        let description = try writtenDescription(post, checks: &checks)
        let poi = locationFields(post["poi"], primary: "ttTypeNameTiny")
        let type = poi?["ttTypeNameTiny"] ?? poi?["category"]
        let cafe = SocialCafeTag.read(poi, caption: description)
        let city = SocialCafeTag.town(poi, type: type)
        let incompatible = SocialCafeTag.incompatibleName(poi, type: type)
        let venue = cafe == nil && city == nil ? SocialCafeTag.venueToCheck(poi, caption: description) : nil
        if page.url.path.contains("/photo/") {
            guard let album = post["imagePost"] as? Object, let images = album["images"] as? [Any],
                  !images.isEmpty else { throw RecipeImportError.unsupported }
            let slides = images.prefix(10)
            let pages: [URL?] = slides.map { image in
                guard let location = (image as? Object)?["imageURL"] as? Object,
                      let options = location["urlList"] as? [Any]
                else { return nil }
                return options.prefix(4).compactMap { ($0 as? String).flatMap(photoURL) }.first
            }
            let title = try caption(album["title"])
            let text = [title, description].filter { !$0.isEmpty }.joined(separator: "\n")
            guard title.count <= 240, text.utf8.count <= 8192 else { throw RecipeImportError.tooLarge }
            // Whole-album descriptions cannot be attributed to a slide.
            // Honor an explicit warning without inventing a slide number.
            for owner in [post, album] {
                if let detail = altText(owner, excluding: [title, description, text], checks: &checks) {
                    checks.check(detail)
                }
            }
            let altTexts = slideDescriptions(slides, title: title, description: description, caption: text,
                                             checks: &checks)
            return Self(page: page, credit: credit, caption: text, movie: nil,
                        album: Album(pages: pages, truncated: images.count > pages.count, altTexts: altTexts),
                        missingDescription: checks.dropped, secondaryRejections: checks.rejected,
                        captionDoseConflicts: checks.captionDoseConflicts,
                        taggedCafe: cafe, venueToCheck: venue, taggedCity: city, nonCafeTag: incompatible)
        }
        guard post["imagePost"] == nil || post["imagePost"] is NSNull,
              let video = post["video"] as? Object else {
            throw RecipeImportError.unsupported
        }
        let duration = allowedDuration(video["duration"])
        let files = duration == nil ? [] : playback(video, for: .tiktok)
        let language = localeHint(post["textLanguage"])
        // An over-budget or missing video file does not invalidate an
        // independently bounded track from the same verified public clip.
        let tracks = duration == nil ? [] : timedTracks(video, language: language)
        let cover = [video["originCover"], video["cover"]].compactMap { ($0 as? String).flatMap(photoURL) }.first
        let clipDetails = altText(video, excluding: [description], checks: &checks)
        let postDetails = altText(post, excluding: [description], checks: &checks)
        return Self(page: page, credit: credit, caption: description, movie: files.first,
                    subtitles: tracks.first?.url, subtitleAlternate: tracks.dropFirst().first?.url,
                    movieAlternate: files.dropFirst().first, duration: duration,
                    languageHint: tracks.first?.spokenLanguage ?? language, cover: cover,
                    accessibilityText: clipDetails ?? postDetails,
                    additionalDescription: clipDetails != nil && postDetails != clipDetails ? postDetails : nil,
                    missingDescription: checks.dropped, secondaryRejections: checks.rejected,
                    captionDoseConflicts: checks.captionDoseConflicts,
                    taggedCafe: cafe, venueToCheck: venue, taggedCity: city, nonCafeTag: incompatible)
    }

    private static func instagramMedia(in root: Object, code: String) -> Object? {
        // Bound the original array before skipping unrelated values. A
        // non-array neighbor must not hide an earlier gated match.
        func entries(_ value: Object) -> [Any] { value["require"] as? [Any] ?? [] }
        for case let top as [Any] in entries(root).prefix(100) {
            guard let fields = top.last as? [Any], let container = fields.first as? Object,
                  let box = container["__bbox"] as? Object else { continue }
            for case let entry as [Any] in entries(box).prefix(300)
                where entry.first as? String == "RelayPrefetchedStreamCache" {
                guard let payload = entry.last as? [Any] else { continue }
                for part in payload.prefix(8) {
                    guard let chunk = part as? Object, let section = chunk["__bbox"] as? Object,
                          let result = section["result"] as? Object, let data = result["data"] as? Object else { continue }
                    if let media = data["xig_polaris_media"] as? Object, media["code"] as? String == code { return media }
                }
            }
        }
        return nil
    }

    /// The caption has its own id. Check only claims about the enclosing
    /// media or a named author. A foreign record cannot supply a warning.
    private static func reelCaption(_ post: Object, user: Object, checks: inout DescriptionChecks) throws -> String {
        guard let raw = post["caption"], !(raw is NSNull) else { return "" }
        if raw is String { return try caption(raw) }
        guard let fields = raw as? Object else { checks.dropped = true; return "" }

        func visible(_ value: Object) -> Bool {
            ["is_private", "is_unpublished"].allSatisfy { value[$0] == nil || boolean(value[$0]) == false }
        }
        func identifier(_ value: Any?) -> String? {
            guard boolean(value) == nil, let text = value as? String ?? (value as? NSNumber)?.stringValue,
                  !text.isEmpty, text.utf8.count <= 128 else { return nil }
            return text
        }
        if let claim = fields["media_id"], !(claim is NSNull) {
            guard let media = identifier(claim) else { return "" }
            let key = identifier(post["pk"])
            let full = identifier(post["id"])
            if key != nil || full != nil {
                let short = key ?? full?.components(separatedBy: "_").first
                guard media == full || media == short else { return "" }
            }
        }
        guard visible(fields) else { return "" }
        let author = fields["user"] as? Object ?? [:]
        guard fields["user"] == nil || fields["user"] is NSNull || fields["user"] is Object,
              visible(author) else { return "" }
        func agrees(_ raw: Any?, with key: String?) -> Bool {
            guard let raw, !(raw is NSNull) else { return true }
            guard let id = identifier(raw) else { return false }
            return key == nil || id == key
        }
        guard agrees(fields["user_id"], with: identifier(author["pk"])) else { return "" }
        var handle: String?
        if let raw = author["username"], !(raw is NSNull) {
            guard let name = raw as? String, (1...30).contains(name.utf8.count), name.allSatisfy(\.isASCII) else { return "" }
            handle = name.lowercased()
        }
        func matches(_ candidate: Object, primary: Bool) -> Bool {
            let key = identifier(candidate["pk"]) ?? identifier(candidate["id"])
            guard agrees(fields["user_id"], with: key), agrees(author["pk"], with: key),
                  agrees(author["id"], with: identifier(candidate["id"]) ?? key) else { return false }
            if let handle { return handle == (candidate["username"] as? String)?.lowercased() }
            return primary || (key != nil && [fields["user_id"], author["pk"], author["id"]].contains { identifier($0) != nil })
        }
        if !matches(user, primary: true) {
            let collaborators = post["coauthor_producers"] as? [Any] ?? []
            guard collaborators.prefix(16).contains(where: { item in
                guard let person = item as? Object, boolean(person["is_private"]) == false, visible(person) else { return false }
                return matches(person, primary: false)
            }) else { return "" }
        }
        guard let text = fields["text"], !(text is NSNull) else { return "" }
        guard text is String else { checks.dropped = true; return "" }
        return try caption(text)
    }

    private static func instagram(_ media: Object, page: SocialPostLink, requested: SocialPostLink) throws -> Self {
        guard let code = media["code"] as? String, code == page.url.lastPathComponent,
              media["gating_ruling"] == nil || media["gating_ruling"] is NSNull,
              let post = media["if_not_gated_logged_out"] as? Object, post["code"] as? String == code,
              post["media_type"] as? Int == 2, post["product_type"] as? String == "clips",
              post["is_private"] == nil || boolean(post["is_private"]) == false,
              post["is_unpublished"] == nil || boolean(post["is_unpublished"]) == false,
              let user = post["user"] as? Object, boolean(user["is_private"]) == false,
              user["is_unpublished"] == nil || boolean(user["is_unpublished"]) == false,
              let creator = user["username"] as? String,
              creator.range(of: #"^[a-zA-Z0-9_][a-zA-Z0-9_.]{0,29}$"#, options: .regularExpression) != nil,
              let credit = SocialPreviewCredit(request: requested, original: requested.url.absoluteString,
                                                resolved: "https://www.instagram.com/\(creator)/reel/\(code)") else {
            throw RecipeImportError.unsupported
        }
        let duration = allowedDuration(post["video_duration"])
        let eligible = post["video_duration"] == nil || post["video_duration"] is NSNull || duration != nil
        let files = eligible ? playback(post, for: .instagram) : []
        var checks = DescriptionChecks()
        let description = try reelCaption(post, user: user, checks: &checks)
        let pictures = (post["image_versions2"] as? Object)?["candidates"] as? [Any] ?? []
        let cover = pictures.prefix(8).compactMap { option -> URL? in
            guard let address = (option as? Object)?["url"] as? String else { return nil }
            return coverURL(address, for: .instagram)
        }.first
        let details = altText(post, keys: ["accessibility_caption"], excluding: [description], checks: &checks)
        var result = Self(page: page, credit: credit, caption: description, movie: files.first,
                          movieAlternate: files.dropFirst().first, duration: duration,
                          languageHint: localeHint(post["video_subtitles_language"]), cover: cover,
                          accessibilityText: details, missingDescription: checks.dropped,
                          secondaryRejections: checks.rejected)
        if eligible, let subtitle = post["video_subtitles_uri"] as? String {
            result.subtitles = movieURL(subtitle, for: .instagram)
        }
        let location = locationFields(post["location"], primary: "category_name")
        result.taggedCity = SocialCafeTag.town(location, type: location?["category_name"] ?? location?["category"])
        result.nonCafeTag = SocialCafeTag.incompatibleName(location, type: location?["category_name"])
        if let venue = SocialCafeTag.instagram(location, caption: description) {
            if venue.needsCheck { result.venueToCheck = venue.cafe }
            else { result.taggedCafe = venue.cafe }
        }
        return result
    }
}

private extension SocialPublicPost {
    static func allowedDuration(_ value: Any?) -> Double? {
        guard boolean(value) == nil, let seconds = value as? Double, seconds > 0, seconds <= maxSeconds else { return nil }
        return seconds
    }

    static func count(_ value: Any?) -> Int? {
        guard let value, boolean(value) == nil else { return nil }
        if let number = value as? Int { return number }
        guard let text = value as? String, text.utf8.count <= 12 else { return nil }
        return Int(text)
    }

    /// Pick a readable rendition without routinely transferring the largest
    /// one. The transport enforces the real byte limit even if the metadata
    /// is inaccurate. Never fall back around a rejected declared rendition.
    private static func playback(_ media: Object, for platform: SocialPostLink.Platform) -> [URL] {
        let tiktok = platform == .tiktok
        let variants = media[tiktok ? "bitrateInfo" : "video_versions"]
        // Only an absent, null or empty list permits a direct source.
        if variants == nil || variants is NSNull || (variants as? [Any])?.isEmpty == true {
            guard let raw = media[tiktok ? "playAddr" : "video_url"] as? String,
                  let file = movieURL(raw, for: platform) else { return [] }
            return [file]
        }
        var files = [(url: URL, rank: Int)]()
        for entry in (variants as? [Any] ?? []).prefix(tiktok ? 24 : 8) {
            guard let variant = entry as? Object else { continue }
            let file: Object
            let addresses: [Any]
            if tiktok {
                guard let codec = variant["CodecType"] as? String,
                      ["h264", "avc1", "h265", "hevc", "hvc1"].contains(codec.lowercased()),
                      let address = variant["PlayAddr"] as? Object, let list = address["UrlList"] as? [Any] else { continue }
                file = address
                addresses = list
            } else {
                guard let url = variant["url"] as? String else { continue }
                file = variant
                addresses = [url]
            }
            var rank = 0
            if let declared = file[tiktok ? "DataSize" : "file_size"] {
                guard let bytes = count(declared), (1...SocialFiles.movieLimit).contains(bytes) else { continue }
                if bytes > SocialFiles.movieLimit / 2 { rank += 6 }
            } else { rank += 1 }
            let width = count(file[tiktok ? "Width" : "width"])
            let height = count(file[tiktok ? "Height" : "height"])
            switch [width, height].compactMap({ $0 }).min() ?? 0 {
            case 540...720: break
            case 360..<540, 721...1080: rank += 1
            case 0: rank += 2
            default: rank += 3
            }
            for case let raw as String in addresses.prefix(4) {
                if let url = movieURL(raw, for: platform) { files.append((url, rank)) }
            }
        }
        let sorted = files.sorted { $0.rank < $1.rank }.map(\.url)
        guard let first = sorted.first else { return [] }
        let alternate = sorted.first { $0.host != first.host } ?? sorted.first { $0 != first }
        return [first, alternate].compactMap { $0 }
    }

    /// Normalize ISO 639-2 / 639-3 and BCP 47 forms for speech locale
    /// selection. Unrecognized identifiers never become a request locale.
    static func localeHint(_ value: Any?) -> String? {
        guard let raw = value as? String, raw.utf8.count <= 16,
              raw.recipeContains(#"^[a-z]{2,3}(?:[-_][a-z]{4})?(?:[-_](?:[a-z]{2}|[0-9]{3}))?\z"#),
              let code = Locale.Language(identifier: raw).languageCode,
              let short = code.identifier(.alpha2) ?? code.identifier(.alpha3),
              !["und", "zxx", "mul"].contains(short) else { return nil }
        var pieces = raw.split { $0 == "-" || $0 == "_" }.map(String.init)
        pieces[0] = short
        return pieces.joined(separator: "-")
    }

    struct TimedTrack {
        let url: URL
        let language: String
        let spokenLanguage: String?
        let rank: Int
    }

    /// Keep the creator's time-aligned track ahead of a machine translation,
    /// even if that translation has been listed first. Never splice tracks.
    private static func timedTracks(_ video: Object, language: String?) -> [TimedTrack] {
        let tracks = (video["subtitleInfos"] as? [Any] ?? []).prefix(32)
        var candidates = [TimedTrack]()
        for case let track as Object in tracks {
            guard let format = (track["Format"] as? String)?.lowercased(),
                  ["creator_caption", "webvtt", "vtt"].contains(format),
                  let locale = localeHint(track["LanguageCodeName"]),
                  let size = count(track["Size"]), (1...SocialPostHTTP.Part.subtitles.limit).contains(size),
                  let raw = track["Url"] as? String, let url = movieURL(raw, for: .tiktok) else { continue }
            let source = (track["Source"] as? String)?.uppercased()
            let creator = format == "creator_caption" || source == "LC"
            let sameLanguage = language?.prefix { $0 != "-" } == locale.prefix { $0 != "-" }
            let rank = (source == "MT" ? 4 : (creator ? 0 : 2)) + (sameLanguage ? 0 : 1)
            // A translation can contribute evidence, but cannot tell the
            // speech recognizer which language the creator actually spoke.
            candidates.append(TimedTrack(url: url, language: locale, spokenLanguage: source == "MT" ? nil : locale, rank: rank))
        }
        let sorted = candidates.sorted { $0.rank < $1.rank }
        guard let best = sorted.first else { return [] }
        let alternate = sorted.first { $0.url != best.url && $0.language == best.language }
        return [best, alternate].compactMap { $0 }
    }
}
#endif
