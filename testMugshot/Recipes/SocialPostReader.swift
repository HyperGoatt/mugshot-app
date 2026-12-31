#if DEBUG
import Foundation
@preconcurrency import LinkPresentation
import CryptoKit

/// A time-limited development pairing supports either a fixed list of posts
/// or public videos sent from the share sheet. The operator chooses one mode.
struct SocialPostReader: Codable, Equatable, Sendable {
    let session: UUID
    let expires: TimeInterval
    let posts: [Post]
    var shared: Shared?

    /// A separate, opt-in session for links actively shared from the system sheet.
    /// The reader indexes repeat requests without putting the URL in a filename.
    struct Shared: Codable, Equatable, Sendable {
        let key: Data
        let lookupKey: Data

        func token(for link: SocialPostLink) -> String {
            let digest = HMAC<SHA256>.authenticationCode(for: Data(link.identity.utf8), using: SymmetricKey(data: lookupKey))
            return "s" + digest.map { String(format: "%02x", $0) }.joined()
        }

        private func context(_ session: UUID, _ name: String) -> Data {
            Data("MugshotReader-v2/\(session.uuidString)/\(name)".utf8)
        }

        func seal(_ bytes: Data, session: UUID, name: String) throws -> Data {
            let sealed = try AES.GCM.seal(bytes, using: SymmetricKey(data: key), authenticating: context(session, name))
            guard let result = sealed.combined else { throw RecipeImportError.unavailable }
            return result
        }

        func open(_ bytes: Data, session: UUID, name: String) throws -> Data {
            guard (29...131100).contains(bytes.count) else { throw RecipeImportError.unreadable }
            return try AES.GCM.open(AES.GCM.SealedBox(combined: bytes), using: SymmetricKey(data: key),
                                    authenticating: context(session, name))
        }

        func decode(_ bytes: Data, for link: SocialPostLink, finalOnly: Bool) throws -> Reading? {
            let response = try JSONDecoder().decode(Response.self, from: bytes)
            if response.state == .unavailable { throw RecipeImportError.unavailable }
            guard let target = SocialPostLink(response.canonical), !target.isShort, target.isVideoShare else {
                throw RecipeImportError.unsupported
            }
            let post = Post(source: link.url.absoluteString, canonical: response.canonical, key: key)
            return try post.decode(response, for: link, finalOnly: finalOnly)
        }
    }

    /// These details are transient. Neither the film text nor a transcript
    /// goes in the private bookmark, the saved cafe or the recipe.
    struct Reading: Sendable {
        enum Stage: Sendable {
            case caption, video, frames, photos, captionOnly, details, partial
            var checkedMedia: Bool { self == .video || self == .photos }
        }
        let findings: SocialFindings
        let stage: Stage
        var signs: [String: String] = [:]
        var rejected = SocialReader.Rejections()
        var packetProof: Data?
        var observedChannels: [String]?
    }

    struct Post: Codable, Equatable, Sendable {
        let source: String
        let canonical: String
        let key: Data

        var credit: SocialPreviewCredit? {
            guard let link = SocialPostLink(source), key.count == 32 else { return nil }
            return SocialPreviewCredit(request: link, original: source, resolved: canonical)
        }

        func decode(_ bytes: Data, for input: SocialPostLink, finalOnly: Bool = false) throws -> Reading? {
            guard (1...131_072).contains(bytes.count) else { throw RecipeImportError.tooLarge }
            return try decode(JSONDecoder().decode(Response.self, from: bytes), for: input, finalOnly: finalOnly)
        }

        fileprivate func decode(_ response: Response, for input: SocialPostLink, finalOnly: Bool) throws -> Reading? {
            guard response.canonical == canonical, let credit, credit.valid(for: input.url.absoluteString) else {
                throw RecipeImportError.unsupported
            }
            if response.state == .unavailable { throw RecipeImportError.unavailable }
            if response.state == .reading { return nil }
            guard let caption = response.caption, caption.utf8.count <= 8192 else { throw RecipeImportError.unreadable }
            let source = input.url.absoluteString
            var findings: SocialFindings
            var stage = Reading.Stage.partial
            var signs = [String: String]()
            var rejected = SocialReader.Rejections()
            switch response.state {
            case .caption:
                guard !finalOnly || response.partial == true else { return nil }
                findings = SocialReader.read(source: source, caption: caption)
                guard !findings.isEmpty,
                      findings.recipes.allSatisfy(\.hasMeasuredParts) else { return nil }
                if response.partial == true { findings.incomplete = true }
                else { stage = .caption }
            case .ready:
                guard let frames = response.frames, let sampled = response.sampled, (1...36).contains(sampled),
                      frames.count <= sampled, let speech = response.speech, speech.utf8.count <= 8192,
                      let seconds = response.seconds, seconds.isFinite, seconds > 0, seconds <= 120,
                      let partial = response.partial else { throw RecipeImportError.unreadable }
                var extra = try frames.map { frame -> SocialEvidence in
                    guard frame.position >= 0, Double(frame.position) < seconds, frame.text.utf8.count <= 640 else {
                        throw RecipeImportError.unreadable
                    }
                    return SocialEvidence(kind: .frame, position: frame.position, text: frame.text)
                }
                if !speech.isEmpty { extra.append(.init(kind: .speech, position: 0, text: speech)) }
                findings = SocialReader.read(source: source, caption: caption, supplemental: extra)
                rejected = SocialReader.rejections(caption, extra)
                findings.incomplete = findings.incomplete || partial
                if !partial { stage = .video }
                for cafe in findings.cafes {
                    signs[cafe.name] = Self.sign(for: cafe.name, in: extra)
                }
            default: throw RecipeImportError.unreadable
            }
            findings.credit = credit
            for index in findings.recipes.indices {
                findings.recipes[index].creator = credit.handle
            }
            return Reading(findings: findings, stage: stage, signs: signs, rejected: rejected)
        }

        // A sign can help someone spot a branch mismatch. Show at most one
        // neighboring line beside an exact name. It is never a map query.
        static func sign(for name: String, in frames: [SocialEvidence]) -> String? {
            func normalized(_ text: String) -> String {
                text.lowercased().filter { $0.isLetter || $0.isNumber }
            }
            let key = normalized(name)
            guard key.count >= 4 else { return nil }
            for frame in frames where frame.kind == .frame {
                let lines = frame.text.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
                for (title, next) in zip(lines, lines.dropFirst()) {
                    guard normalized(title) == key, title.count <= 48,
                          next.recipeContains(#"^[\p{L}][\p{L} '’.-]{3,31}$"#),
                          next.recipeContains(#"^(?:on|at|rue|calle|avenida|via)\s+\p{L}|\b(?:street|st|avenue|ave|lane|ln|road|rd|drive|dr|boulevard|blvd|way|place|pl|plaza|square)\.?$"#),
                          !SocialVisualEvidence.isInterfaceLabel(next), normalized(next) != key else { continue }
                    return String(format: "%d:%02d", frame.position / 60, frame.position % 60) + " · " + title + " / " + next
                }
            }
            return nil
        }
    }

    fileprivate struct Response: Decodable {
        enum State: String, Decodable { case reading, caption, ready, unavailable }
        struct Frame: Decodable {
            let position: Int
            let text: String
        }
        let canonical: String
        let state: State
        let caption, speech: String?
        let sampled: Int?
        let seconds: Double?
        let frames: [Frame]?
        let partial: Bool?
    }

    var valid: Bool {
        let remaining = expires - Date.now.timeIntervalSince1970
        guard remaining > 0, remaining <= 21_660 else { return false }
        if let shared {
            return posts.isEmpty && shared.key.count == 32 && shared.lookupKey.count == 32 && shared.key != shared.lookupKey
        }
        guard (1...24).contains(posts.count) else { return false }
        var keys = Set<Data>(), sources = Set<String>(), destinations = Set<String>()
        for post in posts {
            guard let credit = post.credit, let approved = SocialPostLink(post.source),
                  let target = SocialPostLink(credit.canonical),
                  sources.insert(approved.identity).inserted, destinations.insert(target.identity).inserted,
                  keys.insert(post.key).inserted else { return false }
        }
        return true
    }

    func post(for input: SocialPostLink, resolved: SocialPostLink? = nil) -> Post? {
        guard valid else { return nil }
        if let resolved, !input.acceptsPreview(original: input.url.absoluteString,
                                              resolved: resolved.url.absoluteString) { return nil }
        let direct = posts.first { SocialPostLink($0.source)?.identity == input.identity }
        guard let lookup = resolved ?? (input.isShort ? nil : input) else { return direct }
        let target = posts.first { SocialPostLink($0.canonical)?.identity == lookup.identity }
        guard direct == nil || direct == target else { return nil }
        return target
    }

    // Only the explicitly paired developer tools see these opaque requests.
    // Keep response text out of shared storage, backups and the activity log.
    func exchange(in inbox: RecipeInbox) -> URL {
        inbox.root.deletingLastPathComponent()
            .appendingPathComponent("Library/Caches/MugshotReader-" + session.uuidString, isDirectory: true)
    }

    func context(slot: Int) -> Data {
        Data(("MugshotReader-v1/" + session.uuidString + "/" + String(slot)).utf8)
    }

    func open(_ data: Data, slot: Int) throws -> Data {
        guard valid, posts.indices.contains(slot), (29...131100).contains(data.count)
        else { throw RecipeImportError.unavailable }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: data), using: SymmetricKey(data: posts[slot].key),
                                authenticating: context(slot: slot))
    }

    func prepare(in inbox: RecipeInbox) throws {
        let files = FileManager.default
        var folder = exchange(in: inbox)
        try files.createDirectory(at: folder, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        let flags = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard flags.isDirectory == true, flags.isSymbolicLink != true else { throw RecipeImportError.unavailable }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try Data([1]).write(to: folder.appendingPathComponent("ready"), options: [.atomic, .completeFileProtection])
    }

    func read(_ link: SocialPostLink, resolved: SocialPostLink? = nil,
              owner: String, inbox: RecipeInbox, wait: TimeInterval, finalOnly: Bool) async throws -> Reading? {
        guard valid else { throw RecipeImportError.unavailable }
        let post = post(for: link, resolved: resolved)
        let slot = post.flatMap { posts.firstIndex(of: $0) }
        let index: String
        if let slot { index = String(slot) }
        else if let shared, link.isVideoShare { index = shared.token(for: link) }
        else { return nil }
        let folder = exchange(in: inbox)
        let handle = "\(index)-\(UUID().uuidString)"
        let request = folder.appendingPathComponent(handle + ".ask")
        let result = folder.appendingPathComponent("\(index)-result.box")
        let early = folder.appendingPathComponent("\(index)-caption.box")
        let failed = folder.appendingPathComponent(handle + ".failed")
        let paths = finalOnly ? [result, failed] : [result, failed, early]
        let deadline = ProcessInfo.processInfo.systemUptime + wait
        var sent = false
        repeat {
            try Task.checkCancellation()
            guard inbox.reader(owner: owner) == self else { throw RecipeImportError.changedAccount }
            for url in paths where FileManager.default.fileExists(atPath: url.path) {
                // A developer copy may be mid-write. Never accept a prefix,
                // an unauthenticated file, or a reply for a different slot.
                guard (try? SocialFiles.validateFile(url, limit: 131100)) != nil,
                      let packet = try? Data(contentsOf: url) else { continue }
                let response: Reading?
                if let shared {
                    guard let data = try? shared.open(packet, session: session, name: url.lastPathComponent) else { continue }
                    response = try shared.decode(data, for: link, finalOnly: finalOnly)
                } else if let slot, let post, let data = try? open(packet, slot: slot) {
                    response = try post.decode(data, for: link, finalOnly: finalOnly)
                } else { continue }
                if let reading = response {
                    try Task.checkCancellation()
                    guard inbox.reader(owner: owner) == self else { throw RecipeImportError.changedAccount }
                    return reading
                }
            }
            if !sent {
                // Leave the marker when the share sheet exits. The foreground
                // Mac can finish, and the owning app can consume the result.
                let body = try shared?.seal(Data(link.identity.utf8), session: session, name: request.lastPathComponent) ?? Data([1])
                try body.write(to: request, options: [.atomic, .completeFileProtection])
                sent = true
            }
            try await Task.sleep(for: .milliseconds(300))
        } while ProcessInfo.processInfo.systemUptime < deadline
        throw RecipeImportError.unavailable
    }
}

extension RecipeInbox {
    /// CoreDevice can stage a development file in the app's Caches directory.
    /// Only the app can bind it to the currently active owner under the inbox
    /// lock. A unique launch argument names the handoff, never the account.
    func acceptReader(_ id: UUID, owner: String, from cache: URL = .cachesDirectory) throws -> SocialPostReader {
        let staged = cache.appendingPathComponent("MugshotReader-\(id.uuidString).pair")
        defer { try? FileManager.default.removeItem(at: staged) }
        try SocialFiles.validateFile(staged, limit: 32768)
        let data = try Data(contentsOf: staged)
        let reader = try JSONDecoder().decode(SocialPostReader.self, from: data)
        guard reader.valid else { throw RecipeImportError.unavailable }
        return try socialDirectory(owner: owner, fromShare: true) { directory in
            let folder = directory.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.complete])
            var url = folder.appendingPathComponent("SocialReader-v1.pair")
            let prior = (try? SocialFiles.validateFile(url, limit: 32768)) == nil ? nil :
                try? JSONDecoder().decode(SocialPostReader.self, from: Data(contentsOf: url))
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            var flags = URLResourceValues()
            flags.isExcludedFromBackup = true
            do {
                try url.setResourceValues(flags)
                try reader.prepare(in: self)
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
            if let prior, prior.session != reader.session {
                try? FileManager.default.removeItem(at: prior.exchange(in: self))
            }
            return reader
        }
    }

    /// Recover only a previously checked clip in this owner's current session.
    /// This lookup cannot initiate a network request or change a saved version.
    func cachedCorrection(for prior: RecipeImport, owner: String) -> RecipeImport? {
        guard !prior.asComponent, prior.components.isEmpty,
              prior.drink.items.allSatisfy({ $0.amount == nil && $0.componentID == nil }),
              prior.drink.items.contains(where: { SocialVisualEvidence.isInterfaceLabel($0.name) }),
              let link = SocialPostLink(prior.source), let session = reader(owner: owner),
              let access = session.shared else { return nil }
        let name = access.token(for: link) + "-result.box"
        let file = session.exchange(in: self).appendingPathComponent(name)
        guard (try? SocialFiles.validateFile(file, limit: 131100)) != nil,
              let bytes = try? access.open(Data(contentsOf: file), session: session.session, name: name),
              let result = try? access.decode(bytes, for: link, finalOnly: true), result.stage == .video,
              let next = SocialTicket(owner: owner, source: prior.source, findings: result.findings).captionForConfirmation,
              !next.asComponent, next.components.isEmpty, next.creator == prior.creator,
              next.drink.name.ingredientKey == prior.drink.name.ingredientKey,
              next.drink.items.filter({ $0.amount != nil }).count >= 2,
              reader(owner: owner) == session else { return nil }
        return next
    }

    func readerPath(owner: String) throws -> URL {
        try socialDirectory(owner: owner, fromShare: true) {
            $0.deletingLastPathComponent().appendingPathComponent("SocialReader-v1.pair")
        }
    }

    func reader(owner: String) -> SocialPostReader? {
        try? socialDirectory(owner: owner, fromShare: true) { directory -> SocialPostReader? in
            var url = directory.deletingLastPathComponent().appendingPathComponent("SocialReader-v1.pair")
            guard FileManager.default.fileExists(atPath: url.path) else { return nil }
            try SocialFiles.validateFile(url, limit: 32768)
            let flags = try url.resourceValues(forKeys: [.isExcludedFromBackupKey, .fileProtectionKey])
            if flags.isExcludedFromBackup != true || flags.fileProtection != .complete {
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try url.setResourceValues(values)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            }
            let session = try JSONDecoder().decode(SocialPostReader.self, from: Data(contentsOf: url))
            guard session.valid else {
                if session.expires <= Date.now.timeIntervalSince1970 {
                    try? FileManager.default.removeItem(at: url)
                    try? FileManager.default.removeItem(at: session.exchange(in: self))
                }
                return nil
            }
            return session
        }
    }
}

private extension SocialPostLink {
    var isVideoShare: Bool {
        switch platform {
        case .instagram: isShort ? !url.path.hasPrefix("/share/p/") : identity.hasPrefix("https://www.instagram.com/reel/")
        case .tiktok: isShort || url.path.contains("/video/")
        }
    }
}

/// A public video check starts on an explicit share or a retry in Saved.
/// A deferred read stays with its original owner and reader.
struct SocialPostRequest: Sendable {
    let link: SocialPostLink
    private enum Route: Sendable {
        case paired(SocialPostReader)
        case device(SocialDeviceReader)
    }
    private let route: Route
    var onDevice: Bool {
        if case .device = route { return true }
        return false
    }
    var sharedSession: UUID? {
        if case .paired(let reader) = route, reader.shared != nil { return reader.session }
        return nil
    }
    let inbox: RecipeInbox
    let owner: String
    private let senderRejections: SocialReader.Rejections
    private let senderIncomplete: Bool

    static func canCorrectPending(_ prior: SocialTicket, owner: String, link: SocialPostLink) -> Bool {
        !Task.isCancelled && prior.owner == owner && prior.source == link.url.absoluteString &&
            prior.revision > 0 && prior.expires > Date() && prior.media == .preview && prior.readOnDevice == true &&
            prior.reviewed.isEmpty && prior.excluded.isEmpty && prior.confirmed.isEmpty && prior.valid
    }

    /// A second share can contradict a pending read before any page has
    /// loaded. Offer only the new exclusions. This never starts a reader
    /// or writes to the inbox, and a stale proposal cannot replace an edit.
    static func pendingCorrection(_ prior: SocialTicket, owner: String, link: SocialPostLink,
                                  host: SocialHostEvidence?) -> SocialTicket? {
        guard let host, canCorrectPending(prior, owner: owner, link: link) else { return nil }
        let known = prior.senderRejections
        var notice = SocialReader.rejections(host.caption, host.evidence, fragment: true)
        // Unrelated song credits do not need a prompt. A title that could
        // pass for a shop, or contradicts a named stop, can affect the check.
        let matches = prior.findings.cafes.contains { notice.excludes($0.name) }
        notice.objects = notice.objects.filter {
            !notice.cafes && !known.excludes($0) && (matches || SocialCafeTag.hasCoffeeContext($0))
        }
        notice.drinkTitles = notice.drinkTitles.filter { !notice.recipes && !known.excludesDrink($0) }
        guard (notice.recipes && !known.recipes) || (notice.cafes && !known.cafes) || notice.hasTitles else { return nil }
        var proposal = prior
        proposal.retainSenderChecks(notice, incomplete: host.incomplete)
        return proposal.valid ? proposal : nil
    }

    /// A person may leave before the first page loads or from a caption
    /// containing only the surviving kind. Both carry the same checks.
    func applyingSenderChecks(to ticket: SocialTicket) -> SocialTicket {
        guard onDevice, ticket.owner == owner, ticket.source == link.url.absoluteString else { return ticket }
        var checked = ticket
        checked.retainSenderChecks(senderRejections, incomplete: senderIncomplete)
        return checked
    }

    init?(_ ticket: SocialTicket, inbox: RecipeInbox, directShare: Bool = false, host: SocialHostEvidence? = nil,
          allowDevice: Bool = SocialDeviceReader.enabled) {
        let pending = ticket.media == .preview || ticket.checkingConfirmedRecipe
        guard ticket.canCheckLink || pending, let link = SocialPostLink(ticket.source) else { return nil }
        if allowDevice {
            guard (directShare && ticket.canCheckLink) || (pending && ticket.readOnDevice == true),
                  ticket.sharedReadSession == nil, SocialPublicPost.supports(link),
                  (try? inbox.activeOwner()) == ticket.owner else { return nil }
            let expected = ticket.owner
            let http = SocialPostHTTP {
                guard try inbox.activeOwner() == expected else { throw RecipeImportError.changedAccount }
            }
            let offered = directShare && !pending ? host : nil
            senderRejections = offered.map {
                SocialReader.rejections($0.caption, $0.evidence, fragment: true)
            } ?? ticket.senderRejections
            senderIncomplete = offered?.incomplete == true
            route = .device(SocialDeviceReader(host: offered, http: http, senderRejections: senderRejections))
        } else {
            senderRejections = .init()
            senderIncomplete = false
            guard ticket.readOnDevice == nil, let reader = inbox.reader(owner: ticket.owner) else { return nil }
            if reader.shared != nil {
                guard link.isVideoShare, (directShare && ticket.canCheckLink) ||
                        (pending && ticket.sharedReadSession == reader.session) else { return nil }
            } else {
                guard ticket.sharedReadSession == nil, reader.post(for: link) != nil || (link.isShort && reader.posts.contains {
                    SocialPostLink($0.canonical)?.platform == link.platform
                }) else { return nil }
            }
            route = .paired(reader)
        }
        self.link = link
        self.inbox = inbox
        owner = ticket.owner
    }

    /// A freshly accepted request can show a preview while the full read is in progress.
    /// The app and extension race through the same revision-checked inbox.
    func readForSheet(_ ticket: SocialTicket, finalOnly: Bool,
                      progress: SocialDeviceReader.Progress? = nil) async throws -> SocialPostReader.Reading {
        guard case .device(let device) = route, ticket.owner == owner, ticket.source == link.url.absoluteString,
              ticket.readOnDevice == true, ticket.media == .preview, ticket.sharedReadSession == nil,
              try inbox.activeOwner() == owner, try inbox.sharedPost(owner: owner, link: link) == ticket else {
            throw RecipeImportError.changedAccount
        }
        return try await device.read(link, owner: owner, inbox: inbox, finalOnly: finalOnly,
                                     matching: ticket.findings.credit, attempt: ticket,
                                     evidence: inbox.evidenceDelivery(for: ticket), progress: progress)
    }

    @MainActor
    func resolve(_ ticket: SocialTicket, wait: TimeInterval, finalOnly: Bool = false,
                 progress: SocialDeviceReader.Progress? = nil) async throws
        -> (ticket: SocialTicket, reading: SocialPostReader.Reading?)? {
        guard ticket.owner == owner, ticket.source == link.url.absoluteString,
              try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
        let finishing = finalOnly || ticket.media == .preview || ticket.checkingConfirmedRecipe
        let reading: SocialPostReader.Reading
        switch route {
        case .device(let device):
            guard ticket.sharedReadSession == nil,
                  (!ticket.checkingConfirmedRecipe && ticket.media == nil) || ticket.readOnDevice == true else { return nil }
            reading = try await device.read(link, owner: owner, inbox: inbox, finalOnly: finishing,
                                            matching: ticket.findings.credit, attempt: ticket,
                                            evidence: inbox.evidenceDelivery(for: ticket), progress: progress)
        case .paired(let reader):
            guard ticket.readOnDevice == nil, inbox.reader(owner: owner) == reader else {
                throw RecipeImportError.changedAccount
            }
            return try await paired(ticket, reader: reader, wait: wait, finishing: finishing)
        }
        guard var resolved = try proposal(ticket, reading: reading, finishing: finishing, shared: true) else { return nil }
        if resolved.ticket.id == ticket.id { resolved.ticket.importEvidence = SocialImportEvidence(reading) }
        return resolved
    }

    @MainActor
    private func paired(_ ticket: SocialTicket, reader: SocialPostReader, wait: TimeInterval, finishing: Bool) async throws
        -> (ticket: SocialTicket, reading: SocialPostReader.Reading?)? {
        var expanded: SocialPostLink?
        if reader.shared == nil {
            if reader.post(for: link) == nil {
                if let credit = ticket.findings.credit, credit.valid(for: ticket.source) {
                    expanded = SocialPostLink(credit.canonical)
                } else {
                    expanded = try await expansion()
                }
                guard expanded != nil else { return nil }
            }
            try Task.checkCancellation()
            guard let post = reader.post(for: link, resolved: expanded),
                  let target = SocialPostLink(post.canonical) else { return nil }
            if ticket.media == nil, !ticket.checkingConfirmedRecipe,
               let prior = try inbox.sharedPost(owner: owner, link: target),
               prior.action != .linkOnly {
                if let original = prior.findings.credit, original != post.credit { throw RecipeImportError.unreadable }
                return (prior, nil)
            }
        }
        guard let reading = try await reader.read(link, resolved: expanded, owner: owner, inbox: inbox,
                                                   wait: wait, finalOnly: finishing) else { return nil }
        return try proposal(ticket, reading: reading, finishing: finishing, shared: reader.shared != nil)
    }

    func proposal(_ ticket: SocialTicket, reading: SocialPostReader.Reading, finishing: Bool, shared: Bool) throws
        -> (ticket: SocialTicket, reading: SocialPostReader.Reading?)? {
        guard ticket.owner == owner, ticket.source == link.url.absoluteString,
              try inbox.activeOwner() == owner else { throw RecipeImportError.changedAccount }
        var result = reading.findings
        if onDevice, result.isEmpty, !reading.stage.checkedMedia { result.incomplete = true }
        try Task.checkCancellation()
        if let bound = ticket.findings.credit, result.credit != bound {
            throw RecipeImportError.unreadable
        }
        // Reading an empty post still establishes its creator and canonical
        // destination. A later retry must check exactly this identity.
        var proposal = ticket
        if let credit = result.credit {
            guard credit.valid(for: ticket.source) else { throw RecipeImportError.unreadable }
            proposal.findings.credit = credit
        }
        if result.isEmpty && reading.rejected.isEmpty {
            if onDevice && ticket.media == .preview {
                var finished = ticket
                finished.finishPreview(result)
                return (finished, reading)
            }
            // A paired check can still use its existing preview fallback.
            return shared && !finishing ? (proposal, reading) : nil
        }
        // A complete contradiction must reach the second pass even though
        // there are no replacement rows. A missing read has no such veto.
        if result.isEmpty && ticket.media == nil && !ticket.checkingConfirmedRecipe {
            return (proposal, reading)
        }
        if shared, ticket.media == nil, !ticket.checkingConfirmedRecipe,
           let canonical = result.credit?.canonical, let target = SocialPostLink(canonical),
           let prior = try inbox.sharedPost(owner: owner, link: target) {
            if let original = prior.findings.credit, original != result.credit { throw RecipeImportError.unreadable }
            if prior.action != .linkOnly {
                if onDevice, let refreshed = prior.refreshedCafeReview(result) { return (refreshed, reading) }
                return (prior, nil)
            }
        }
        if ticket.checkingConfirmedRecipe {
            proposal.finishConfirmedVideo(reading)
        } else if ticket.media == .preview {
            proposal.finishPost(result, rejected: reading.rejected)
        } else {
            proposal = SocialTicket(owner: owner, source: ticket.source, findings: result)
            proposal.needsLookup = !result.cafes.isEmpty
            if onDevice, reading.stage == .caption {
                proposal = applyingSenderChecks(to: proposal)
                proposal.retainSenderChecks(reading.rejected, incomplete: false)
            }
        }
        return (proposal, reading)
    }

    @MainActor
    private func expansion() async throws -> SocialPostLink? {
        let provider = LPMetadataProvider()
        provider.shouldFetchSubresources = false
        provider.timeout = 5
        var request = URLRequest(url: link.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        request.httpShouldHandleCookies = false
        let metadata = try await withTaskCancellationHandler {
            try await provider.startFetchingMetadata(for: request)
        } onCancel: {
            Task { @MainActor in provider.cancel() }
        }
        guard let original = metadata.originalURL?.absoluteString, let url = metadata.url,
              link.acceptsPreview(original: original, resolved: url.absoluteString),
              let expanded = SocialPostLink(url.absoluteString), !expanded.isShort else { return nil }
        return expanded
    }
}
#endif
