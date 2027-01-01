#if DEBUG
import Foundation
import ImageIO
import UniformTypeIdentifiers
import UIKit

/// An identifier for a post, never permission to resolve the link. Keep short
/// URLs distinct until a permitted source has verified the destination.
struct SocialPostLink: Hashable, Sendable {
    enum Platform: String, Codable, CaseIterable, Sendable {
        case tiktok = "TikTok"
        case instagram = "Instagram"
    }

    let platform: Platform
    let url: URL
    let isShort: Bool

    /// Apple's preview can redirect /reels/<id> to /<creator>/reel/<id>.
    /// Compare normalized identities while keeping the original saved link.
    var identity: String {
        guard platform == .instagram, url.path.hasPrefix("/reels/") else { return url.absoluteString }
        return url.absoluteString.replacingOccurrences(of: "/reels/", with: "/reel/")
    }

    func acceptsPreview(original: String, resolved: String) -> Bool {
        guard SocialPostLink(original) == self, let final = SocialPostLink(resolved),
              final.platform == platform else { return false }
        return identity == final.identity || (isShort && !final.isShort)
    }

    init?(_ raw: String) {
        guard raw.utf8.count <= 4096, let parts = URLComponents(string: raw),
              parts.scheme?.lowercased() == "https", parts.user == nil, parts.password == nil,
              parts.port == nil, let host = parts.host?.lowercased(),
              parts.percentEncodedHost?.lowercased() == host else { return nil }
        var path = parts.percentEncodedPath
        if path.last == "/" { path.removeLast() }
        func matches(_ expression: String) -> Bool {
            path.range(of: expression, options: .regularExpression) != nil
        }
        let canonicalHost: String
        switch host {
        case "www.instagram.com", "instagram.com", "m.instagram.com":
            platform = .instagram
            isShort = matches(#"^/share/(?:reel/|p/)?[-_A-Za-z0-9]{1,128}$"#)
            // Instagram adds the account name to some shortcodes in Apple's
            // preview. Only normalize a well-formed, non-routing prefix. Keep
            // the exact case-sensitive post ID and the post type.
            if !isShort, matches(#"^/[A-Za-z0-9_][A-Za-z0-9_.]{0,29}/(?:reel|p)/[-_A-Za-z0-9]{1,128}$"#) {
                let components = path.split(separator: "/")
                let username = components[0].lowercased()
                guard !username.contains(".."), !username.hasSuffix("."),
                      !["accounts", "direct", "explore", "stories", "share", "login", "reel", "reels", "p", "tv"].contains(username)
                else { return nil }
                path = "/" + components.dropFirst().joined(separator: "/")
            }
            guard isShort || matches(#"^/(?:reel|reels|tv|p)/[-_A-Za-z0-9]{1,128}$"#) else { return nil }
            canonicalHost = "www.instagram.com"
        case "vm.tiktok.com", "vt.tiktok.com":
            guard matches(#"^/[-_A-Za-z0-9]{1,128}$"#) else { return nil }
            platform = .tiktok
            isShort = true
            canonicalHost = host
        case "www.tiktok.com", "m.tiktok.com", "tiktok.com":
            platform = .tiktok
            isShort = matches(#"^/t/[A-Za-z0-9_-]{1,128}$"#)
            guard isShort || matches(#"^/@[A-Za-z0-9._-]{1,64}/(?:video|photo)/[0-9]{1,32}$"#) else { return nil }
            canonicalHost = "www.tiktok.com"
        default: return nil
        }
        guard let clean = URL(string: "https://" + canonicalHost + path) else { return nil }
        url = clean
    }
}

/// An address from a requested preview can distinguish otherwise identical
/// bookmarks. It is never evidence of the subject, recipe or location.
struct SocialPreviewCredit: Codable, Equatable, Sendable {
    let canonical: String
    let handle: String

    init?(request: SocialPostLink, original: String, resolved: String) {
        guard request.acceptsPreview(original: original, resolved: resolved),
              let target = SocialPostLink(resolved), !target.isShort,
              let path = URLComponents(string: resolved)?.percentEncodedPath else { return nil }
        let parts = path.split(separator: "/")
        guard parts.count == 3 else { return nil }
        canonical = target.url.absoluteString
        handle = target.platform == .tiktok ? String(parts[0]) : "@" + parts[0]
        guard valid(for: request.url.absoluteString) else { return nil }
    }

    func valid(for source: String) -> Bool {
        guard let request = SocialPostLink(source), let target = SocialPostLink(canonical),
              !target.isShort, target.url.absoluteString == canonical,
              request.acceptsPreview(original: source, resolved: canonical) else { return false }
        if target.platform == .tiktok { return target.url.pathComponents.dropFirst().first == handle }
        guard handle.utf8.count <= 31, handle.range(of: #"^@[A-Za-z0-9_.]{1,30}$"#, options: .regularExpression) != nil else { return false }
        let path = "https://www.instagram.com/" + handle.dropFirst() + target.url.path
        return SocialPostLink(path) == target
    }
}

/// Only this fixed vocabulary can be encoded for the optional device check.
/// An offered media representation may be a preview. It is not evidence of
/// access to the underlying movie, audio track, caption or full carousel.
struct SocialShareObservation: Codable, Equatable, Sendable {
    enum Size: String, Codable {
        case none, short, medium, long
        init(_ length: Int) {
            switch length {
            case 0: self = .none
            case 1...120: self = .short
            case 121...1000: self = .medium
            default: self = .long
            }
        }
    }
    var platform: SocialPostLink.Platform?
    var shortLink = false
    var url = false
    var plainText = false
    var attributed = false
    var title = false
    var imageCount = 0
    var movieCount = 0
    var audioCount = 0
    var textSize = Size.none
    var multipleLinks = false
    var incomplete = false
    var urlOffered = false
    var textOffered = false
}

/// A sheet may undo only the request it created. Persist the same ticket through
/// every stage, so dismissing the extension never requires a second write.
struct SocialShareHandoff: Sendable {
    let ticket: SocialTicket
    let ownsRequest: Bool

    init(_ accepted: SocialTicket, originated id: UUID?) {
        ticket = accepted
        ownsRequest = accepted.id == id && accepted.completed.isEmpty
    }

    /// A verified repeat may finish an outstanding review, but may never
    /// acquire the right to delete it, including after an alias is resolved.
    func updating(_ accepted: SocialTicket) -> Self {
        Self(accepted, originated: ownsRequest ? ticket.id : nil)
    }

    var canContinue: Bool {
        guard !ticket.isFinished, ticket.confirmed.isEmpty else { return false }
        if ticket.awaitingAssist { return true }
        if ticket.media == .preview { return ticket.readOnDevice == true }
        return ticket.media == nil && !ticket.pendingIDs.isEmpty &&
            (ticket.action == .review || ticket.action == .whenReady || ticket.action == .selection)
    }

    func pendingRead(in inbox: RecipeInbox) -> SocialPostRequest? {
        guard !ownsRequest, canContinue, ticket.media == .preview, ticket.readOnDevice == true,
              let request = SocialPostRequest(ticket, inbox: inbox), request.onDevice else { return nil }
        return request
    }

    static func begin(_ link: SocialPostLink, host: SocialHostEvidence?, owner: String,
                      inbox: RecipeInbox) throws -> Self {
        try Task.checkCancellation()
        guard SocialPublicPost.supports(link) else { throw RecipeImportError.unsupported }
        var proposal = SocialTicket(owner: owner, source: link.url.absoluteString, findings: .init())
        proposal.requestPreview()
        proposal.readOnDevice = true
        if let host {
            proposal.retainSenderChecks(SocialReader.rejections(host.caption, host.evidence, fragment: true),
                                        incomplete: host.incomplete)
        }
        let accepted = try inbox.submitSocial(proposal, onlyIfNew: true)
        return Self(accepted, originated: proposal.id)
    }

    func undo(in inbox: RecipeInbox) throws {
        guard ownsRequest, ticket.completed.isEmpty, try inbox.activeOwner() == ticket.owner else {
            throw RecipeImportError.changedAccount
        }
        // Discard checks the revision and owner under the inbox lock. An
        // outdated sheet cannot delete an edit or a newer delivery receipt.
        try inbox.discardSocial(ticket)
    }

    func record(_ reading: SocialPostReader.Reading, in inbox: RecipeInbox) throws -> Self {
        try Task.checkCancellation()
        guard canContinue, ticket.media == .preview, ticket.readOnDevice == true,
              ownsRequest || reading.stage != .caption,
              ticket.findings.credit == nil || ticket.findings.credit == reading.findings.credit,
              reading.findings.credit?.valid(for: ticket.source) != false,
              reading.findings.recipes.allSatisfy({ $0.source == ticket.source }) else {
            throw RecipeImportError.unreadable
        }
        var next = ticket
        var result = reading.findings
        result.incomplete = result.incomplete || ticket.findings.incomplete ||
            (result.isEmpty && !reading.stage.checkedMedia)
        if reading.stage != .caption {
            if result.credit == nil {
                // Sender-only text can help review but cannot prove a location.
                reading.rejected.apply(to: &result)
                next.finishPreview(result)
            } else {
                next.finishPost(result, rejected: reading.rejected)
            }
            next.importEvidence = SocialImportEvidence(reading)
            if ticket.assistVersion == nil {
                let accepted = try inbox.replaceSocial(next, rejected: reading.rejected)
                return updating(accepted)
            }
            do {
                let accepted = try inbox.finishAssistedSheet(next, rejected: reading.rejected)
                return updating(accepted)
            } catch RecipeImportError.unavailable {
                // No eligible packet reached disk. Let the app resume
                // without erasing the privately queued early findings.
                result = next.findings
                next = ticket
            }
        }
        next.findings = result
        next.retainSenderChecks(reading.rejected, incomplete: result.incomplete)
        next.needsLookup = false
        next.minimize()
        if !next.valid {
            // An unmeasured draft cannot become an actionable caption.
            // Keep the identity and vetoes for the full read instead.
            next.findings = .init(incomplete: true, credit: result.credit)
        }
        next.importEvidence = SocialImportEvidence(reading)
        let accepted = try inbox.replaceSocial(next, rejected: reading.rejected)
        return updating(accepted)
    }
}

/// In-memory evidence. Deliberately not Codable. Reading the share does not
/// follow links, request images or movies, or persist any part of the post.
@MainActor
struct SocialShareInput {
    private(set) var link: SocialPostLink?
    private(set) var observation = SocialShareObservation()
    private(set) var needsURLRetry = false
    private(set) var firstURL: URL?
    private(set) var texts: [String] = []
    private(set) var title = ""
    private(set) var suggestedName: String?
    private(set) var images: [NSItemProvider] = []
    private(set) var movies: [NSItemProvider] = []
    private var linkedProvider: NSItemProvider?
    private(set) var caption = ""
    /// Only an actual, unambiguous share may supplement the public reader.
    /// A pasted string, diagnostic report or unresolved attachment cannot.
    private var unambiguousShare = false
    private var exactPostPath = true

    var titleEvidence: SocialEvidence? {
        let text = SocialReader.labelledTitle(title)
        guard !text.isEmpty, !caption.contains(text) else { return nil }
        return .init(kind: .slide, position: 0, text: title)
    }

    func freshPost(evidence: [SocialEvidence] = [], incomplete: Bool = false, forRepeat: Bool = false)
        -> (link: SocialPostLink, host: SocialHostEvidence?)? {
        guard !Task.isCancelled, unambiguousShare, !observation.multipleLinks, let link,
              !forRepeat || exactPostPath,
              SocialPublicPost.supports(link), movies.isEmpty, observation.audioCount == 0,
              caption.utf8.count <= 8192, !caption.contains("://"), evidence.count <= 2
        else { return nil }
        var evidence = evidence
        if forRepeat, !evidence.contains(where: { $0.position == 0 }), let label = titleEvidence {
            evidence.append(label)
        }
        guard evidence.allSatisfy({ $0.kind == .slide && $0.text.utf8.count <= 3200 && !$0.text.recipeTrim.isEmpty })
        else { return nil }
        let labels = evidence.filter { $0.position != 1 }
        guard labels.isEmpty || (labels.count == 1 && labels.first?.position == 0 &&
            labels.first?.text == titleEvidence?.text && !title.contains("://")) else { return nil }
        // A thumbnail on the URL provider can be unreadable or contain no
        // text. Never require OCR to establish the URL's identity. A separate
        // image, a second image or a fabricated observation is still invalid.
        let thumbnails = evidence.count - labels.count
        guard thumbnails <= images.count else { return nil }
        if !images.isEmpty {
            guard images.count == 1, images.first === linkedProvider else { return nil }
        }
        if caption.isEmpty && evidence.isEmpty { return (link, nil) }
        let partial = incomplete || observation.incomplete || !labels.isEmpty || thumbnails < images.count
        let host = SocialHostEvidence(caption: caption, evidence: evidence, incomplete: partial)
        return (link, host)
    }

    /// Reuse only this share's labelled title and the verified URL provider's
    /// own image. No link preview, cover or second public read is needed.
    func repeatCorrection(for prior: SocialTicket, owner: String, inbox: RecipeInbox,
                          recognize: @escaping @MainActor (Data) async throws -> String = {
                              try await RecipeSourceLoader.text(in: $0)
                          }) async throws -> SocialTicket? {
        guard let offered = freshPost(forRepeat: true),
              SocialPostRequest.canCorrectPending(prior, owner: owner, link: offered.link) else { return nil }
        try await Self.verifyPending(prior, in: inbox)
        var host = offered.host
        if let provider = images.first {
            let deadline = ProcessInfo.processInfo.systemUptime + 2.5
            if let bytes = await Self.image(provider, until: deadline) {
                try await Self.verifyPending(prior, in: inbox)
                // Bound the whole operation, including recognition. A slow,
                // unreadable or oversized slide cannot erase a known warning.
                let text = await ShareItemRead<String>().load(until: deadline) { complete in
                    let work = Task { @MainActor in
                        guard !Task.isCancelled else { return }
                        complete(try? await recognize(bytes))
                    }
                    let progress = Progress(totalUnitCount: 1)
                    progress.cancellationHandler = { work.cancel() }
                    return progress
                }
                if let text {
                    let slide = SocialEvidence(kind: .slide, position: 1, text: text)
                    host = freshPost(evidence: [slide], forRepeat: true)?.host ?? host
                }
            }
            try await Self.verifyPending(prior, in: inbox)
        }
        return SocialPostRequest.pendingCorrection(prior, owner: owner, link: offered.link, host: host)
    }

    /// Read one ticket under the active owner's lock without running queue
    /// maintenance. A change during either asynchronous step ends the offer.
    private nonisolated static func verifyPending(_ prior: SocialTicket, in inbox: RecipeInbox) async throws {
        try Task.checkCancellation()
        try inbox.socialDirectory(owner: prior.owner, fromShare: true) { directory in
            guard try SocialFiles.read(prior.id, in: directory, owner: prior.owner) == prior,
                  prior.expires > Date() else { throw RecipeImportError.unavailable }
        }
        try Task.checkCancellation()
    }

    static func pasted(_ text: String) -> Self {
        var input = Self()
        input.append(text)
        input.finish()
        return input
    }

    static func read(_ items: [NSExtensionItem], timeout: TimeInterval = 2.5, quickReceipt: Bool = false) async -> Self {
        guard !Task.isCancelled else { return Self() }
        var result = Self()
        result.unambiguousShare = items.count == 1
        var connectedText = Set<String>()
        var connectedMedia = Set<ObjectIdentifier>()
        var missingURL = false
        let deadline = ProcessInfo.processInfo.systemUptime + min(5, max(0.01, timeout))
        var attachmentCount = 0
        if items.count > 12 { result.observation.incomplete = true }
        for item in items.prefix(12) {
            if let value = item.attributedContentText?.string, !value.isEmpty {
                result.observation.attributed = true
                if let text = result.append(value), items.count == 1 { connectedText.insert(text) }
            }
            if let value = item.attributedTitle?.string, !value.isEmpty {
                result.observation.title = true
                // Never submit a clipped label as the entire observation.
                // A warning or a final instruction can follow the first row.
                if value.utf8.count > 8192 || (value.count > 200 && value.contains("://")) {
                    result.missingAttachment()
                } else if result.title.isEmpty {
                    if value.utf8.count <= 1024 {
                        result.title = value
                    } else if !SocialReader.labelledTitle(String(value.prefix(200))).isEmpty {
                        result.missingAttachment()
                    }
                }
            }
            for provider in item.attachments ?? [] {
                guard attachmentCount < 24, !Task.isCancelled else {
                    result.missingAttachment()
                    break
                }
                attachmentCount += 1
                if result.suggestedName == nil { result.suggestedName = provider.suggestedName.map { String($0.prefix(256)) } }
                func offers(_ type: UTType) -> Bool { provider.hasItemConformingToTypeIdentifier(type.identifier) }
                if offers(.image) { result.images.append(provider) }
                if offers(.movie) || offers(.video) { result.movies.append(provider) }
                if offers(.audio) { result.observation.audioCount += 1 }
                if offers(.fileURL) || (!offers(.url) && !offers(.plainText)) { result.unambiguousShare = false }
                var verifiedURL = false
                if offers(.url), !offers(.fileURL) {
                    result.observation.urlOffered = true
                    if let value = await ShareItemRead<String>().load(provider, type: .url, deadline: deadline),
                       value.utf8.count <= 4096, let url = URL(string: value),
                       !url.isFileURL, url.scheme != nil {
                        result.observation.url = true
                        if result.firstURL == nil { result.firstURL = url }
                        verifiedURL = result.identify(value)
                        if verifiedURL && result.linkedProvider == nil { result.linkedProvider = provider }
                        if verifiedURL { connectedMedia.insert(ObjectIdentifier(provider)) }
                    } else {
                        missingURL = true
                        result.missingAttachment()
                    }
                }
                if offers(.plainText) {
                    result.observation.textOffered = true
                    // A single verified URL can be offered twice by the host.
                    // Bound the optional alternate representation. Never skip
                    // checking a sibling, media attachment or diagnostic share.
                    let optional = quickReceipt && verifiedURL && items.count == 1 &&
                        item.attachments?.count == 1 && result.movies.isEmpty && result.observation.audioCount == 0 &&
                        result.link.map(SocialPublicPost.supports) == true
                    let until = optional ? min(deadline, ProcessInfo.processInfo.systemUptime + 0.25) : deadline
                    if let value = await ShareItemRead<String>().load(provider, type: .plainText, deadline: until) {
                        result.observation.plainText = true
                        if let text = result.append(value) {
                            if verifiedURL { connectedText.insert(text) }
                            // A text representation which embeds the exact
                            // post can bind that provider's own media too.
                            if offers(.image) || offers(.movie) || offers(.video) {
                                let embedded = pasted(text)
                                if embedded.link != nil && !embedded.observation.multipleLinks {
                                    connectedMedia.insert(ObjectIdentifier(provider))
                                }
                            }
                        }
                    } else if verifiedURL {
                        // Some hosts offer a second representation of the
                        // same URL but fail to vend it. Keep the diagnostic.
                        result.observation.incomplete = true
                    } else { result.missingAttachment() }
                }
            }
        }
        guard !Task.isCancelled else { return Self() }
        result.observation.imageCount = result.images.count
        result.observation.movieCount = result.movies.count
        if result.images.count > 10 || result.movies.count > 1 ||
            result.images.contains(where: { picture in !result.movies.isEmpty && !result.movies.contains { $0 === picture } }) {
            result.missingAttachment()
        }
        result.finish(connectedText: connectedText)
        if missingURL && result.link == nil {
            // A failed URL can leave behind a note, a suggested name or
            // an unrelated picture. Keep diagnostic counts only. None of
            // these may become a standalone place search or screenshot.
            var retry = Self()
            retry.observation = result.observation
            retry.needsURLRetry = true
            return retry
        }
        if result.link != nil {
            // Also protect the local-only route, which runs even when
            // ambiguous attachments have already disabled network access.
            // Preserve diagnostic counts but never OCR, store, look up or
            // credit an independent attachment as if it came from the URL.
            let droppedTitle = items.count != 1 && !result.title.isEmpty
            if droppedTitle { result.title = "" }
            result.images.removeAll { !connectedMedia.contains(ObjectIdentifier($0)) }
            result.movies.removeAll { !connectedMedia.contains(ObjectIdentifier($0)) }
            if droppedTitle || result.images.count != result.observation.imageCount ||
                result.movies.count != result.observation.movieCount {
                result.missingAttachment()
            }
        }
        return result
    }

    private mutating func missingAttachment() {
        unambiguousShare = false
        observation.incomplete = true
    }

    @discardableResult private mutating func append(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        let remaining = RecipeReader.limit - texts.reduce(0) { $0 + $1.utf8.count + 1 }
        guard texts.count < 8, remaining > 0 else { missingAttachment(); return nil }
        let chunk = String(decoding: text.utf8.prefix(remaining), as: UTF8.self).recipeTrim
        if text.utf8.count > remaining { missingAttachment() }
        guard !chunk.isEmpty else { return nil }
        if !texts.contains(chunk) { texts.append(chunk) }
        return chunk
    }

    // A fresh read can verify an Instagram creator prefix. Updating an
    // existing check does no network work, so reject aliases in any field.
    private mutating func checkPath(_ raw: String, against link: SocialPostLink) {
        let path = URLComponents(string: raw)?.percentEncodedPath
        if path != link.url.path && path != link.url.path + "/" { exactPostPath = false }
    }

    private mutating func identify(_ string: String) -> Bool {
        guard let candidate = SocialPostLink(string), !observation.multipleLinks else {
            unambiguousShare = false
            return false
        }
        if link == nil { link = candidate }
        else if link?.identity != candidate.identity { observation.multipleLinks = true; link = nil }
        if let link { checkPath(string, against: link) }
        return link != nil
    }

    private mutating func finish(connectedText: Set<String> = []) {
        let pattern = #"(?i)https?://[^\s<>]+"#
        let punctuation = CharacterSet(charactersIn: ".,!);]")
        var bodies: [(text: String, connected: Bool)] = []
        for value in texts {
            var remainder = value
            var connected = connectedText.contains(value)
            while let range = remainder.range(of: pattern, options: .regularExpression) {
                let token = String(remainder[range]).trimmingCharacters(in: punctuation)
                if identify(token) { connected = true }
                remainder.removeSubrange(range)
            }
            let body = remainder.recipeTrim
            if !body.isEmpty { bodies.append((body, connected)) }
        }
        // Resolve all URLs first. A sibling note can arrive before the link.
        // Keep standalone text shares intact, but never attach an unrelated
        // note to the creator or use it as a location search for that post.
        var clean: [String] = []
        for body in bodies where link == nil || body.connected {
            if !clean.contains(body.text) { clean.append(body.text) }
        }
        var label = title
        while let range = label.range(of: pattern, options: .regularExpression) {
            let token = String(label[range]).trimmingCharacters(in: punctuation)
            guard let link, SocialPostLink(token)?.identity == link.identity else {
                unambiguousShare = false
                label = ""
                break
            }
            checkPath(token, against: link)
            label.removeSubrange(range)
        }
        // Preserve the original character offsets of longer titles so
        // trimming cannot move a place inside the search boundary.
        title = label.count > 200 ? label : label.recipeTrim
        caption = clean.joined(separator: "\n")
        observation.platform = link?.platform
        observation.shortLink = link?.isShort == true
        observation.textSize = .init(caption.count)
    }
}

/// A host may never call a provider completion or deliver a second result
/// after the deadline. Run one request per reader and finish it only once.
@MainActor
private final class ShareItemRead<Value: Sendable> {
    private var pending: CheckedContinuation<Value?, Never>?
    private var timer: Task<Void, Never>?
    private var progress: Progress?

    func load(until deadline: TimeInterval,
              start: (@escaping @Sendable (Value?) -> Void) -> Progress?) async -> Value? {
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        guard remaining > 0, !Task.isCancelled else { return nil }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                pending = continuation
                timer = Task {
                    do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                    finish(nil, cancel: true)
                }
                progress = start { [weak self] value in
                    Task { @MainActor in self?.finish(value) }
                }
            }
        } onCancel: {
            Task { @MainActor in self.finish(nil, cancel: true) }
        }
    }

    private func finish(_ value: Value?, cancel: Bool = false) {
        guard let continuation = pending else { return }
        pending = nil
        timer?.cancel()
        timer = nil
        if cancel { progress?.cancel() }
        progress = nil
        continuation.resume(returning: value)
    }
}

private extension ShareItemRead where Value == String {
    func load(_ provider: NSItemProvider, type: UTType, deadline: TimeInterval) async -> String? {
        await load(until: deadline) { complete in
            if type == .url, provider.canLoadObject(ofClass: NSURL.self) {
                return provider.loadObject(ofClass: NSURL.self) { object, _ in
                    complete((object as? URL)?.absoluteString)
                }
            }
            provider.loadItem(forTypeIdentifier: type.identifier) { object, _ in
                switch object {
                case let url as URL: complete(url.absoluteString)
                case let value as String: complete(value)
                case let value as NSAttributedString: complete(value.string)
                case let data as Data where data.count <= 131_072: complete(String(data: data, encoding: .utf8))
                default: complete(nil)
                }
            }
            return nil
        }
    }
}

extension SocialShareInput {
    private enum ImageFile: Sendable { case bytes(Data), rejected }

    /// The host can vend a link thumbnail separately from its attachments.
    /// Only ask after routing a single post, outside the opt-in device check.
    func hostPreview() async -> Data? {
        guard link != nil, !observation.multipleLinks, images.isEmpty, movies.isEmpty,
              let provider = linkedProvider else { return nil }
        let deadline = ProcessInfo.processInfo.systemUptime + 1.2
        return await ShareItemRead<Data>().load(until: deadline) { complete in
            provider.loadPreviewImage(options: nil) { value, _ in
                if let bytes = value as? Data, !bytes.isEmpty, bytes.count <= RecipeSourceLoader.imageLimit {
                    complete(bytes)
                } else if let image = value as? UIImage, let cg = image.cgImage,
                          cg.width <= 2048, cg.height <= 2048, let bytes = image.jpegData(compressionQuality: 0.9),
                          bytes.count <= RecipeSourceLoader.imageLimit {
                    complete(bytes)
                } else { complete(nil) }
            }
            return nil
        }
    }

    /// One deadline is shared by all representations and slides. An oversized
    /// original must not be requested a second time as an unbounded UIImage.
    static func image(_ provider: NSItemProvider, until deadline: TimeInterval) async -> Data? {
        let concrete = provider.registeredTypeIdentifiers.filter {
            $0 != UTType.image.identifier && UTType($0)?.conforms(to: .image) == true
        }
        let limit = RecipeSourceLoader.imageLimit
        for type in Array(concrete.prefix(3)) + [UTType.image.identifier] {
            let file = await ShareItemRead<ImageFile>().load(until: deadline) { complete in
                provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                    guard let url else { complete(nil); return }
                    do {
                        try SocialFiles.validateFile(url, limit: limit)
                        let handle = try FileHandle(forReadingFrom: url)
                        defer { try? handle.close() }
                        guard let bytes = try handle.read(upToCount: limit + 1), bytes.count <= limit else {
                            complete(.rejected)
                            return
                        }
                        complete(.bytes(bytes))
                    } catch { complete(.rejected) }
                }
            }
            switch file {
            case .rejected: return nil
            case .bytes(let data):
                if let source = CGImageSourceCreateWithData(data as CFData, nil),
                   CGImageSourceGetCount(source) > 0, CGImageSourceGetType(source) != nil { return data }
            case nil: continue
            }
        }
        return await ShareItemRead<Data>().load(until: deadline) { complete in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier) { value, _ in
                guard let image = value as? UIImage, let cg = image.cgImage,
                      cg.width <= 8192, cg.height <= 8192, cg.width * cg.height <= 16_000_000 else {
                    complete(nil)
                    return
                }
                Task {
                    let scaled = await image.byPreparingThumbnail(ofSize: CGSize(width: 2048, height: 2048))
                    guard let bytes = scaled?.jpegData(compressionQuality: 0.92), bytes.count <= limit else {
                        complete(nil)
                        return
                    }
                    complete(bytes)
                }
            }
            return nil
        }
    }
}

extension SocialTicket {
    /// Only the displayed single-item card can combine inspection and approval
    /// into one tap. Mixed posts keep their individual choices and warnings.
    func sheetSelection(offering address: Bool) -> Self? {
        guard media == nil, findings.awaitingMedia != true, confirmed.isEmpty,
              action == .whenReady || action == .review || action == .selection else { return nil }
        var next = self
        next.combineCafeMatches()
        if next.findings.recipes.isEmpty, next.findings.cafes.count == 1, address,
           let place = next.findings.cafes[0].addressForConfirmation {
            next.findings.cafes[0].choose(place)
        }
        if findings.cafes.isEmpty, findings.recipes.count == 1, let recipe = findings.recipes.first,
           recipe.canSave { next.reviewed.insert(recipe.id) }
        guard !next.selectedIDs.isEmpty else { return nil }
        // No recipe can file without an included, usable required batch.
        for recipe in next.findings.recipes where next.selectedIDs.contains(recipe.id) {
            let required = Set(recipe.drink.items.compactMap(\.componentID))
            guard required.isSubset(of: recipe.selected.filter { $0.hasDetails && !$0.name.recipeTrim.isEmpty }.map(\.id))
            else { return nil }
        }
        next.confirm(.selection)
        next.needsLookup = next.findings.cafes.contains(where: { $0.awaitsLookup && !next.confirmed.contains($0.id) })
        return next
    }

    private var savingRecipes: [RecipeImport] { findings.recipes.filter { confirmed.contains($0.id) } }
    var sheetSaveLabel: String {
        if savingRecipes.isEmpty { return "Save to Want to Try" }
        if savingRecipes.count == confirmed.count { return "Save to Recipes" }
        return "Save \(confirmed.count) items"
    }
    var sheetDestination: String {
        if savingRecipes.isEmpty { return "Private · Want to Try" }
        if savingRecipes.count < confirmed.count { return "Private · Want to Try and Recipes" }
        return savingRecipes.allSatisfy(\.asComponent) ? "Private · Recipes · Components" : "Private · Recipes"
    }
}

extension SocialShareHandoff {
    func commit(_ choice: SocialTicket, in inbox: RecipeInbox) throws -> Self {
        guard canContinue, ticket.media == nil, choice.id == ticket.id, choice.owner == ticket.owner,
              choice.source == ticket.source, choice.created == ticket.created,
              choice.completed == ticket.completed, choice.pendingIDs.isSubset(of: ticket.pendingIDs),
              choice.revision == ticket.revision, choice.media == nil,
              choice.assistState == ticket.assistState,
              choice.action == .review || (choice.action == .selection && !choice.confirmed.isEmpty &&
                choice.confirmed == choice.selectedIDs && choice.confirmed.isSubset(of: ticket.pendingIDs))
        else { throw RecipeImportError.changedAccount }
        return try updating(inbox.replaceSocial(choice))
    }
}
#endif
