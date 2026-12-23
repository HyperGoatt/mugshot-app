#if DEBUG
import Foundation
@preconcurrency import LinkPresentation
import CryptoKit

/// Short-lived, operator-installed development pairing. The iOS app cannot
/// request an arbitrary download. The Mac sees only a slot number and a random request ID.
struct SocialPostReader: Codable, Equatable, Sendable {
    let session: UUID
    let expires: TimeInterval
    let posts: [Post]

    /// These details are transient. Neither the film text nor a transcript
    /// goes in the private bookmark, the saved cafe or the recipe.
    struct Reading: Sendable {
        enum Stage: Sendable { case caption, video, partial }
        let findings: SocialFindings
        let stage: Stage
        var signs: [String: String] = [:]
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
            let response = try JSONDecoder().decode(Response.self, from: bytes)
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
                findings.incomplete = findings.incomplete || partial
                if !partial { stage = .video }
                for cafe in findings.cafes {
                    signs[cafe.name] = Self.sign(for: cafe.name, in: frames)
                }
            default: throw RecipeImportError.unreadable
            }
            findings.credit = credit
            for index in findings.recipes.indices {
                findings.recipes[index].creator = credit.handle
            }
            return Reading(findings: findings, stage: stage, signs: signs)
        }

        // A sign can help someone spot a branch mismatch. Show at most one
        // neighboring line beside an exact name. It is never a map query.
        private static func sign(for name: String, in frames: [Response.Frame]) -> String? {
            func normalized(_ text: String) -> String {
                text.lowercased().filter { $0.isLetter || $0.isNumber }
            }
            let key = normalized(name)
            guard key.count >= 4 else { return nil }
            for frame in frames {
                let lines = frame.text.split(whereSeparator: \.isNewline).map { String($0).recipeTrim }
                for (title, next) in zip(lines, lines.dropFirst()) {
                    guard normalized(title) == key, title.count <= 48,
                          next.recipeContains(#"^[\p{L}][\p{L} '’.-]{3,31}$"#),
                          !SocialVisualEvidence.isInterfaceLabel(next), normalized(next) != key else { continue }
                    return String(format: "%d:%02d", frame.position / 60, frame.position % 60) + " · " + title + " / " + next
                }
            }
            return nil
        }
    }

    private struct Response: Decodable {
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
        guard remaining > 0, remaining <= 21_660, (1...24).contains(posts.count) else { return false }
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
        guard let post = post(for: link, resolved: resolved), let index = posts.firstIndex(of: post) else { return nil }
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
                      let data = try? open(Data(contentsOf: url), slot: index) else { continue }
                if let reading = try post.decode(data, for: link, finalOnly: finalOnly) {
                    try Task.checkCancellation()
                    guard inbox.reader(owner: owner) == self else { throw RecipeImportError.changedAccount }
                    return reading
                }
            }
            if !sent {
                // Leave the marker when the share sheet exits. The foreground
                // Mac can finish, and the owning app can consume the result.
                try Data([1]).write(to: request, options: [.atomic, .completeFileProtection])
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

/// The approved aliases resolve immediately. A fresh short share code is
/// eligible only after Apple's preview identifies the exact approved post.
/// Unknown URLs never leave for the reader, even with a session installed.
struct SocialPostRequest: Sendable {
    let link: SocialPostLink
    let reader: SocialPostReader
    let inbox: RecipeInbox
    let owner: String

    init?(_ ticket: SocialTicket, inbox: RecipeInbox) {
        guard ticket.canCheckLink || ticket.media == .preview || ticket.checkingConfirmedRecipe,
              let link = SocialPostLink(ticket.source), let reader = inbox.reader(owner: ticket.owner),
              reader.post(for: link) != nil || (link.isShort && reader.posts.contains {
                  SocialPostLink($0.canonical)?.platform == link.platform
              }) else { return nil }
        self.link = link
        self.reader = reader
        self.inbox = inbox
        owner = ticket.owner
    }

    @MainActor
    func resolve(_ ticket: SocialTicket, wait: TimeInterval, finalOnly: Bool = false) async throws
        -> (ticket: SocialTicket, reading: SocialPostReader.Reading?)? {
        guard ticket.owner == owner, ticket.source == link.url.absoluteString, inbox.reader(owner: owner) == reader else {
            throw RecipeImportError.changedAccount
        }
        var expanded: SocialPostLink?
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
           prior.action != .linkOnly { return (prior, nil) }
        guard let reading = try await reader.read(link, resolved: expanded, owner: owner, inbox: inbox, wait: wait,
                                                  finalOnly: finalOnly || ticket.media == .preview || ticket.checkingConfirmedRecipe),
              !reading.findings.isEmpty else { return nil }
        let result = reading.findings
        try Task.checkCancellation()
        var proposal = ticket
        if ticket.checkingConfirmedRecipe {
            proposal.finishConfirmedVideo(reading)
        } else if ticket.media == .preview {
            proposal.finishPost(result)
        } else {
            proposal = SocialTicket(owner: owner, source: ticket.source, findings: result)
            proposal.needsLookup = !result.cafes.isEmpty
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
