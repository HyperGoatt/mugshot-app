#if DEBUG
import Foundation

/// Social requests use the recipe inbox's existing cross-process lock, active
/// owner and development container. A URL never becomes an account identifier.
extension RecipeInbox {
    struct SocialReport: Sendable {
        var tickets = [SocialTicket]()
        var unreadable = 0
    }

    func socialReport(owner: String, now: Date = Date()) throws -> SocialReport {
        try socialDirectory(owner: owner) { directory in
            try SocialFiles.report(in: directory, owner: owner, now: now)
        }
    }

    /// Reuse only an exact, active share. This is the same private receipt
    /// store used by submitSocial, including pause, expiry and owner checks.
    func sharedPost(owner: String, link: SocialPostLink) throws -> SocialTicket? {
        try socialDirectory(owner: owner, fromShare: true) { directory in
            try SocialFiles.report(in: directory, owner: owner, now: Date())
                .tickets.first { $0.matchesPost(link.url.absoluteString) }
        }
    }

    func submitSocial(_ proposal: SocialTicket, movie: URL? = nil, onlyIfNew: Bool = false) throws -> SocialTicket {
        try socialDirectory(owner: proposal.owner, fromShare: true) { directory in
            var ticket = proposal
            // Consent belongs to this owner and this share. No retroactive upgrades.
            ticket.assistVersion = SocialTicket.analysisPilot && ticket.readOnDevice == true && ticket.media == .preview
                ? SocialAssistState.read(in: directory, owner: ticket.owner).version : nil
            ticket.assistState = nil
            ticket.minimize()
            guard ticket.valid, ticket.revision == 0, ticket.completed.isEmpty, ticket.reviewStarted == nil,
                  ticket.action == .linkOnly || ticket.media != nil || !ticket.pendingIDs.isEmpty,
                  (movie != nil) == (ticket.media == .movie),
                  !SocialFiles.expired(ticket, now: Date()) else { throw RecipeImportError.missingDetails }
            let items = try SocialFiles.report(in: directory, owner: ticket.owner, now: Date())
            if let previous = items.tickets.first(where: {
                $0.id == ticket.id || !$0.postKeys.isDisjoint(with: ticket.postKeys)
            }) {
                if let original = previous.findings.credit, let resolved = ticket.findings.credit,
                   resolved != original { throw RecipeImportError.unreadable }
                if onlyIfNew || previous.awaitingAssist { return previous }
                if previous.media == .preview, ticket.media == .preview {
                    return try SocialFiles.coalescePreview(previous, with: ticket, in: directory)
                }
                if previous.action == .linkOnly, ticket.action == .linkOnly, previous.findings.credit == nil,
                   let binding = ticket.findings.credit, binding.valid(for: previous.source) {
                    var bound = previous
                    bound.findings.credit = binding
                    return try SocialFiles.write(bound, in: directory)
                }
                // A link held by choice can become a real, confirmed selection.
                // A fresh share cannot overwrite somebody's unfinished edits.
                guard previous.action == .linkOnly, ticket.action != .linkOnly,
                      previous.completed.isEmpty, previous.id != ticket.id,
                      previous.findings.isEmpty, previous.media == nil else { return previous }
                ticket.inheritBookmark(previous)
                guard previous.findings.credit == nil || (ticket.findings.credit == previous.findings.credit &&
                    ticket.source == previous.source) else { throw RecipeImportError.unreadable }
                let written = try SocialFiles.create(ticket, directory: directory, movie: movie)
                try SocialFiles.remove(previous.id, in: directory)
                return written
            }
            guard items.tickets.filter({ !$0.isFinished }).count < 64 else { throw RecipeImportError.tooLarge }
            return try SocialFiles.create(ticket, directory: directory, movie: movie)
        }
    }

    func replaceSocial(_ ticket: SocialTicket, rejected: SocialReader.Rejections = .init(),
                       requiringStage: Bool = false, requiringConsent: UUID? = nil) throws -> SocialTicket {
        try socialDirectory(owner: ticket.owner, fromShare: true) { directory in
            if let requiringConsent {
                guard ticket.assistVersion == requiringConsent,
                      SocialAssistState.read(in: directory, owner: ticket.owner).version == requiringConsent
                else { throw RecipeImportError.changedAccount }
            }
            let current = try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner)
            guard current.revision == ticket.revision, current.source == ticket.source, current.created == ticket.created,
                  current.completed.allSatisfy({ ticket.completed[$0.key] == $0.value }),
                  !SocialFiles.expired(current, now: Date()) else { throw RecipeImportError.changedAccount }
            if let original = current.findings.credit, ticket.findings.credit != original {
                throw RecipeImportError.unreadable
            }
            guard current.assistVersion == ticket.assistVersion, current.permitsReadResult(ticket) else { throw RecipeImportError.unreadable }
            // Two short shares can be queued before either resolves. The
            // verified identity can arrive even if the movie times out.
            // Compare it under the lock before writing a pending retry too.
            // Never replace an edited draft or apply its selections again.
            if current.media == .preview, current.findings.isEmpty, current.completed.isEmpty,
               let credit = ticket.findings.credit, credit.valid(for: current.source) {
                let now = Date()
                let keys = ticket.postKeys
                let matches = try SocialFiles.report(in: directory, owner: ticket.owner, now: now, readOnly: true)
                    .tickets.filter {
                        $0.id != current.id && !SocialFiles.expired($0, now: now) && !$0.postKeys.isDisjoint(with: keys)
                    }
                // A Reel code alone cannot override a verified creator.
                // Keep the original short link without claiming that receipt.
                if matches.contains(where: { $0.findings.credit != nil && $0.findings.credit != credit }) {
                    var held = current
                    held.finishPreview(nil)
                    return try SocialFiles.write(held, in: directory)
                }
                if let prior = matches.first(where: {
                    $0.awaitingAssist || ($0.action != .linkOnly && ($0.media != .preview || $0.findings.credit == credit))
                }) {
                    if prior.awaitingAssist {
                        try SocialFiles.remove(current.id, in: directory)
                        return prior
                    }
                    let retained = try SocialFiles.coalescePreview(prior, with: current, completedRead: ticket,
                                                                   rejected: rejected, in: directory)
                    try SocialFiles.remove(current.id, in: directory)
                    return retained
                }
            }
            // Bookmarks are retained by choice. The seven-day review clock
            // starts only when the person adds details to a kept link.
            var next = ticket
            if let version = current.assistVersion, current.media == .preview, current.readOnDevice == true,
               next.media == nil, next.findings.credit != nil, rejected.isEmpty, current.senderRejections.isEmpty,
               next.action == .whenReady || next.action == .linkOnly,
               let proof = next.importEvidence?.packetProof,
               let packet = try? SocialAssistState.Packet.load(next, in: directory), packet.consentVersion == version,
               try SocialAssistState.proof(packet.evidence) == proof {
                next.assistState = .ready
                let observed = Set(next.importEvidence?.channels ?? [])
                next.importEvidence?.channels = observed.union(packet.evidence.map(\.kind)).sorted()
            } else if requiringStage {
                throw RecipeImportError.unavailable
            }
            next.reviewStarted = current.action == .linkOnly && next.action != .linkOnly ? Date() : current.reviewStarted
            return try SocialFiles.write(next, in: directory)
        }
    }

    func discardSocial(_ ticket: SocialTicket) throws {
        try socialDirectory(owner: ticket.owner) { directory in
            let current = try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner)
            guard current.revision == ticket.revision else { throw RecipeImportError.changedAccount }
            if current.completed.isEmpty || (current.isFinished && current.needsSync.isEmpty) {
                try SocialFiles.remove(current.id, in: directory)
            } else {
                var saved = current
                saved.clearUnfinished()
                _ = try SocialFiles.write(saved, in: directory)
            }
        }
    }

    func socialMovie(_ ticket: SocialTicket) throws -> URL {
        try socialDirectory(owner: ticket.owner, fromShare: true) { directory in
            let current = try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner)
            guard current.revision == ticket.revision, current.media == .movie,
                  current.requestAnalysis == ticket.requestAnalysis,
                  Date().timeIntervalSince(current.created) < 86_400,
                  !SocialFiles.expired(current, now: Date()) else { throw RecipeImportError.unavailable }
            let path = SocialFiles.movie(current.id, in: directory)
            try SocialFiles.validateFile(path, limit: SocialFiles.movieLimit)
            return path
        }
    }
}

enum SocialFiles {
    private static let files = FileManager.default
    static let movieLimit = 48 * 1024 * 1024
    private static let ticketLimit = 2_500_000
    private static let protection: Data.WritingOptions = [.atomic, .completeFileProtection]

    /// Only pending direct reads may share verdicts. A stronger negative
    /// from an alias must survive even when the richer caption owns the job.
    static func coalescePreview(_ prior: SocialTicket, with other: SocialTicket,
                                completedRead: SocialTicket? = nil, rejected: SocialReader.Rejections = .init(),
                                in directory: URL) throws -> SocialTicket {
        guard prior.media == .preview, other.media == .preview,
              prior.readOnDevice == true, other.readOnDevice == true,
              prior.owner == other.owner else { return prior }
        var retained = prior
        retained.retainSenderChecks(other.senderRejections, incomplete: other.findings.incomplete)
        // A second short link can finish before the first caption's movie
        // even starts. Reconcile the complete read with that untouched
        // caption before deleting the alias. A later retry may be offline.
        if prior.completed.isEmpty, prior.reviewed.isEmpty, prior.excluded.isEmpty, prior.confirmed.isEmpty,
           let read = completedRead, read.id == other.id, read.owner == prior.owner,
           read.source == other.source, read.media == nil,
           read.action == .whenReady || (read.action == .linkOnly && read.previewStatus == .noDetails),
           read.findings.awaitingMedia != true, read.completed.isEmpty, read.confirmed.isEmpty,
           let credit = prior.findings.credit, credit == read.findings.credit,
           credit.valid(for: prior.source), credit.valid(for: read.source),
           read.findings.recipes.allSatisfy({ $0.source == read.source }) {
            var found = read.findings
            retained.senderRejections.apply(to: &found)
            // A final check can disprove only one earlier name, or every
            // place and still leave a drink. Keep the verdict in memory.
            let removesRow = retained.findings.recipes.contains(where: rejected.affects) ||
                retained.findings.cafes.contains { rejected.excludes($0.name) }
            if !found.isEmpty || removesRow {
                for index in found.recipes.indices {
                    found.recipes[index].source = prior.source
                    found.recipes[index].creator = credit.handle
                }
                var merged = retained
                merged.finishPost(found, rejected: rejected)
                // Leave an unchanged, uninterrupted preview on its normal
                // path. A recovered or enriched result always needs review.
                let before = retained.findings
                let after = merged.findings
                let sameRecipes = before.recipes.count == after.recipes.count &&
                    zip(before.recipes, after.recipes).allSatisfy { old, new in
                        old.matchesVideo(new) && old.drink.steps == new.drink.steps && old.warnings == new.warnings
                    }
                if prior.waitingForConnection || before.cafes != after.cafes ||
                    before.incomplete != after.incomplete || !sameRecipes {
                    if !after.isEmpty {
                        merged.findings.incomplete = true
                        merged.confirm(.review)
                    }
                    retained = merged
                }
            }
            // Even an empty alias can rule out a category or title
            // before the first request discovers it. A possible address
            // reference needs review but may be corroborated on retry.
            if retained.media == .preview {
                var checks = SocialReader.Rejections(recipes: rejected.recipes,
                                                     cafes: rejected.cafes && !rejected.possibleAddressReference)
                checks.useTitles(from: rejected)
                let review = read.findings.incomplete || rejected.possibleAddressReference || rejected.conflictingLocation
                retained.retainSenderChecks(checks, incomplete: review)
            }
        }
        return retained == prior ? prior : try write(retained, in: directory)
    }

    static func movie(_ id: UUID, in directory: URL) -> URL {
        directory.appendingPathComponent(id.uuidString + ".mov")
    }

    static func validateFile(_ url: URL, limit: Int) throws {
        guard url.isFileURL else { throw RecipeImportError.unavailable }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size > 0, size <= limit else { throw RecipeImportError.tooLarge }
    }

    static func create(_ ticket: SocialTicket, directory: URL, movie input: URL?) throws -> SocialTicket {
        var url = directory
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        var options = URLResourceValues()
        options.isExcludedFromBackup = true
        try url.setResourceValues(options)
        guard !files.fileExists(atPath: directory.appendingPathComponent(ticket.id.uuidString + ".json").path)
        else { throw RecipeImportError.duplicate }
        let file = movie(ticket.id, in: directory)
        if let input {
            try validateFile(input, limit: movieLimit)
            try files.copyItem(at: input, to: file)
        }
        do {
            if input != nil {
                try files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
                try validateFile(file, limit: movieLimit)
            }
            return try write(ticket, in: directory)
        } catch {
            if input != nil { try? files.removeItem(at: file) }
            throw error
        }
    }

    static func write(_ ticket: SocialTicket, in directory: URL) throws -> SocialTicket {
        var next = ticket
        next.importEvidence?.packetProof = nil
        next.minimize()
        guard next.valid, next.revision < Int.max else { throw RecipeImportError.unavailable }
        next.revision += 1
        let bytes = try JSONEncoder().encode(next)
        guard bytes.count <= ticketLimit else { throw RecipeImportError.tooLarge }
        try bytes.write(to: directory.appendingPathComponent(ticket.id.uuidString + ".json"), options: protection)
        if !next.awaitingAssist {
            try? files.removeItem(at: SocialAssistState.packet(next.id, in: directory))
        }
        if next.media != .movie { try? files.removeItem(at: movie(next.id, in: directory)) }
        return next
    }

    static func read(_ id: UUID, in directory: URL, owner: String) throws -> SocialTicket {
        let url = directory.appendingPathComponent(id.uuidString + ".json")
        guard files.fileExists(atPath: url.path) else { throw RecipeImportError.unavailable }
        try validateFile(url, limit: ticketLimit)
        let ticket = try JSONDecoder().decode(SocialTicket.self, from: Data(contentsOf: url))
        guard ticket.owner == owner, ticket.id == id, ticket.revision > 0, ticket.valid else {
            throw RecipeImportError.unreadable
        }
        return ticket
    }

    static func remove(_ id: UUID, in directory: URL) throws {
        try? files.removeItem(at: SocialAssistState.packet(id, in: directory))
        let file = movie(id, in: directory)
        if files.fileExists(atPath: file.path) { try files.removeItem(at: file) }
        try files.removeItem(at: directory.appendingPathComponent(id.uuidString + ".json"))
    }

    static func expired(_ ticket: SocialTicket, now: Date) -> Bool {
        !ticket.isFinished && ticket.action != .linkOnly && ticket.expires <= now
    }

    static func report(in directory: URL, owner: String, now: Date, readOnly: Bool = false) throws -> RecipeInbox.SocialReport {
        var result = RecipeInbox.SocialReport()
        guard files.fileExists(atPath: directory.path) else { return result }
        let urls = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var retained = Set<UUID>()
        for url in urls where url.pathExtension == "json" {
            do {
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else {
                    throw RecipeImportError.unreadable
                }
                var ticket = try read(id, in: directory, owner: owner)
                if readOnly {
                    result.tickets.append(ticket)
                    continue
                }
                if ticket.media == .preview, expired(ticket, now: now) {
                    // A delayed preview must not discard the original link.
                    ticket.finishPreview(nil)
                    ticket = try write(ticket, in: directory)
                } else if expired(ticket, now: now) {
                    if ticket.completed.isEmpty {
                        try remove(id, in: directory)
                        continue
                    }
                    ticket.clearUnfinished()
                    ticket = try write(ticket, in: directory)
                } else if ticket.media == .movie, now.timeIntervalSince(ticket.created) >= 86_400 {
                    ticket.media = nil
                    ticket.requestAnalysis = nil
                    ticket.unavailable = true
                    ticket.findings.incomplete = true
                    ticket = try write(ticket, in: directory)
                }
                if ticket.media == .movie { retained.insert(id) }
                result.tickets.append(ticket)
            } catch { result.unreadable += 1 }
        }
        if readOnly {
            result.tickets.sort { $0.created > $1.created }
            return result
        }
        let active = Set(result.tickets.filter {
            $0.awaitingAssist && now.timeIntervalSince($0.created) < 86_400
        }.map(\.id))
        for url in urls where url.pathExtension == "evidence" {
            // A sheet may still be completing an atomic handoff. Leave a fresh
            // packet until its pending preview either commits or is discarded.
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent),
               !active.contains(id), !result.tickets.contains(where: {
                   $0.id == id && $0.media == .preview && now.timeIntervalSince($0.created) < 86_400
               }) { try? files.removeItem(at: url) }
        }
        for url in urls where url.pathExtension == "mov" {
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !retained.contains(id) {
                // An interrupted write can leave an unreferenced temporary movie.
                if !files.fileExists(atPath: directory.appendingPathComponent(id.uuidString + ".json").path) ||
                    result.unreadable == 0 { try? files.removeItem(at: url) }
            }
        }
        // Recover a link upgrade interrupted between the durable richer write
        // and removal of the old bookmark. Never discard edited drafts.
        // A bare Reel code can be the same even if the creator is not.
        // A failed attempt under another short URL is not an upgrade.
        var upgrades = [String: [SocialTicket]]()
        for ticket in result.tickets where ticket.action != .linkOnly {
            for key in ticket.postKeys { upgrades[key, default: []].append(ticket) }
        }
        let redundant = result.tickets.filter { bookmark in
            guard bookmark.action == .linkOnly else { return false }
            return bookmark.postKeys.contains { key in
                upgrades[key]?.contains { candidate in
                    if candidate.waitingForConnection && candidate.source != bookmark.source { return false }
                    guard let prior = bookmark.findings.credit else { return true }
                    if let credit = candidate.findings.credit { return prior == credit }
                    // Older upgrades may have just a full TikTok URL. Only
                    // that address carries both the creator and post ID.
                    return !candidate.waitingForConnection && candidate.source == prior.canonical &&
                        candidate.creator == prior.handle
                } == true
            }
        }
        let removed = Set(redundant.map(\.id))
        for old in redundant { try remove(old.id, in: directory) }
        result.tickets.removeAll { removed.contains($0.id) }
        result.tickets.sort { $0.created > $1.created }
        return result
    }
}
#endif
