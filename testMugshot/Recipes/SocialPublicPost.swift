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
    static let pageLimit = 3 * 1024 * 1024
    static let maxSeconds: Double = 120

    static func supports(_ link: SocialPostLink) -> Bool {
        switch link.platform {
        case .instagram:
            if link.isShort { return !link.url.path.hasPrefix("/share/p/") }
            return link.identity.hasPrefix("https://www.instagram.com/reel/") && link.url.lastPathComponent.count <= 28
        case .tiktok:
            return link.isShort || link.url.path.contains("/video/")
        }
    }

    /// Only follow a short link to a concrete video on the same service.
    /// SocialPostLink drops all tracking parameters before the next request.
    static func destination(_ location: String, for short: SocialPostLink) throws -> SocialPostLink {
        guard short.isShort, supports(short), let target = SocialPostLink(location),
              !target.isShort, target.platform == short.platform, supports(target) else {
            throw RecipeImportError.unsupported
        }
        return target
    }

    static func movieURL(_ raw: String, for platform: SocialPostLink.Platform) -> URL? {
        guard raw.utf8.count <= 8192, raw.hasPrefix("https://"),
              raw.utf8.allSatisfy({ $0 > 32 && $0 < 127 && $0 != 92 }),
              let parts = URLComponents(string: raw), parts.scheme == "https",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil,
              let host = parts.host, parts.percentEncodedHost == host, host.count <= 253,
              parts.path.count > 1, let url = parts.url, url.host == host else { return nil }
        // The destination must be a playback host. Never dereference a link in
        // a description, a media proxy, a user-selected host or a manifest.
        let pattern: String
        switch platform {
        case .tiktok:
            pattern = #"^v[0-9]{1,4}[a-z0-9-]{0,54}(?:\.[a-z0-9-]{1,40}){0,2}\.(?:tiktok\.com|tiktokcdn(?:-us|-eu)?\.com|tiktokv\.(?:us|com))$"#
        case .instagram:
            pattern = #"^(?:scontent|video)[a-z0-9-]{0,50}(?:\.[a-z0-9-]{1,40}){0,2}\.(?:cdninstagram\.com|fbcdn\.net)$"#
        }
        guard host.range(of: pattern, options: .regularExpression) != nil else { return nil }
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
            guard attributes.utf8.count <= 2048, attributes.contains("application/json"),
                  body.utf8.count <= 1_572_864 else { continue }
            switch page.platform {
            case .tiktok:
                guard attributes.contains(#"id="__UNIVERSAL_DATA_FOR_REHYDRATION__""#),
                      let root = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? Object else { continue }
                return try tikTok(root, page: page, requested: requested)
            case .instagram:
                guard body.contains(#""xig_polaris_media""#),
                      let root = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? Object,
                      let media = instagramMedia(in: root) else { continue }
                return try instagram(media, page: page, requested: requested)
            }
        }
        throw RecipeImportError.unreadable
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

    private static func tikTok(_ root: Object, page: SocialPostLink, requested: SocialPostLink) throws -> Self {
        guard let scope = root["__DEFAULT_SCOPE__"] as? Object,
              let detail = scope["webapp.video-detail"] as? Object,
              detail["statusCode"] as? Int == 0, boolean(detail["statusCode"]) == nil,
              let info = detail["itemInfo"] as? Object, let post = info["itemStruct"] as? Object,
              let id = post["id"] as? String, id == page.url.lastPathComponent,
              let author = post["author"] as? Object, let creator = author["uniqueId"] as? String,
              "@" + creator == page.url.pathComponents[1],
              boolean(author["privateAccount"]) == false, boolean(post["privateItem"]) == false,
              ["secret", "forFriend", "isReviewing", "isContentClassified"].allSatisfy({
                  post[$0] == nil || boolean(post[$0]) == false
              }), post["imagePost"] == nil, let video = post["video"] as? Object,
              let credit = SocialPreviewCredit(request: requested, original: requested.url.absoluteString, resolved: page.identity)
        else { throw RecipeImportError.unsupported }
        let seconds = video["duration"] as? Double ?? 0
        let candidates = (video["bitrateInfo"] as? [Object] ?? []).prefix(24)
        let files: [URL] = candidates.compactMap { option in
            guard option["CodecType"] as? String == "h264", let address = option["PlayAddr"] as? Object,
                  let list = address["UrlList"] as? [String] else { return nil }
            if let bytes = address["DataSize"], !(1...SocialFiles.movieLimit).contains(Int(String(describing: bytes)) ?? 0) {
                return nil
            }
            return list.prefix(4).compactMap { movieURL($0, for: .tiktok) }.first
        }
        let selected = candidates.isEmpty
            ? (video["playAddr"] as? String).flatMap { movieURL($0, for: .tiktok) }
            : files.first
        return Self(page: page, credit: credit, caption: try caption(post["desc"]),
                    movie: seconds > 0 && seconds <= maxSeconds ? selected : nil)
    }

    private static func instagramMedia(in root: Object) -> Object? {
        func entries(_ value: Object) -> [[Any]] { value["require"] as? [[Any]] ?? [] }
        for top in entries(root).prefix(100) {
            guard let fields = top.last as? [Any], let container = fields.first as? Object,
                  let box = container["__bbox"] as? Object else { continue }
            for entry in entries(box).prefix(300) where entry.first as? String == "RelayPrefetchedStreamCache" {
                guard let payload = entry.last as? [Any] else { continue }
                for part in payload.prefix(8) {
                    guard let chunk = part as? Object, let section = chunk["__bbox"] as? Object,
                          let result = section["result"] as? Object, let data = result["data"] as? Object else { continue }
                    if let media = data["xig_polaris_media"] as? Object { return media }
                }
            }
        }
        return nil
    }

    private static func instagram(_ media: Object, page: SocialPostLink, requested: SocialPostLink) throws -> Self {
        guard let code = media["code"] as? String, code == page.url.lastPathComponent,
              media["gating_ruling"] == nil || media["gating_ruling"] is NSNull,
              let post = media["if_not_gated_logged_out"] as? Object, post["code"] as? String == code,
              post["media_type"] as? Int == 2, post["product_type"] as? String == "clips",
              let user = post["user"] as? Object, boolean(user["is_private"]) == false,
              user["is_unpublished"] == nil || boolean(user["is_unpublished"]) == false,
              let creator = user["username"] as? String,
              creator.range(of: #"^[a-zA-Z0-9_][a-zA-Z0-9_.]{0,29}$"#, options: .regularExpression) != nil,
              let credit = SocialPreviewCredit(request: requested, original: requested.url.absoluteString,
                                                resolved: "https://www.instagram.com/\(creator)/reel/\(code)") else {
            throw RecipeImportError.unsupported
        }
        let versions = post["video_versions"] as? [Object] ?? []
        let movie = versions.prefix(8).compactMap { version -> URL? in
            guard let address = version["url"] as? String else { return nil }
            return movieURL(address, for: .instagram)
        }.first
        let description = (post["caption"] as? Object)?["text"]
        return Self(page: page, credit: credit, caption: try caption(description), movie: movie)
    }
}
#endif
