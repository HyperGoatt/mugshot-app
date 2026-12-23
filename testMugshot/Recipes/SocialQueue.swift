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

    func submitSocial(_ proposal: SocialTicket, movie: URL? = nil) throws -> SocialTicket {
        try socialDirectory(owner: proposal.owner, fromShare: true) { directory in
            var ticket = proposal
            ticket.minimize()
            guard ticket.valid, ticket.revision == 0, ticket.completed.isEmpty, ticket.reviewStarted == nil,
                  ticket.action == .linkOnly || ticket.media != nil || !ticket.pendingIDs.isEmpty,
                  (movie != nil) == (ticket.media == .movie),
                  !SocialFiles.expired(ticket, now: Date()) else { throw RecipeImportError.missingDetails }
            let items = try SocialFiles.report(in: directory, owner: ticket.owner, now: Date())
            if let previous = items.tickets.first(where: {
                $0.id == ticket.id || !$0.postKeys.isDisjoint(with: ticket.postKeys)
            }) {
                // A link held by choice can become a real, confirmed selection.
                // A fresh share cannot overwrite somebody's unfinished edits.
                guard previous.action == .linkOnly, ticket.action != .linkOnly,
                      previous.completed.isEmpty, previous.id != ticket.id,
                      previous.findings.isEmpty, previous.media == nil else { return previous }
                ticket.inheritBookmark(previous)
                let written = try SocialFiles.create(ticket, directory: directory, movie: movie)
                try SocialFiles.remove(previous.id, in: directory)
                return written
            }
            guard items.tickets.filter({ !$0.isFinished }).count < 64 else { throw RecipeImportError.tooLarge }
            return try SocialFiles.create(ticket, directory: directory, movie: movie)
        }
    }

    func replaceSocial(_ ticket: SocialTicket) throws -> SocialTicket {
        try socialDirectory(owner: ticket.owner, fromShare: true) { directory in
            let current = try SocialFiles.read(ticket.id, in: directory, owner: ticket.owner)
            guard current.revision == ticket.revision, current.source == ticket.source, current.created == ticket.created,
                  current.completed.allSatisfy({ ticket.completed[$0.key] == $0.value }),
                  !SocialFiles.expired(current, now: Date()) else { throw RecipeImportError.changedAccount }
            // Two different short shares can be queued before either one
            // resolves. Coalesce only the still-empty request under the lock.
            // Never replace an edited draft or apply its selections again.
            if current.media == .preview, current.findings.isEmpty, current.completed.isEmpty,
               ticket.media == nil, ticket.findings.credit?.valid(for: current.source) == true,
               let prior = try SocialFiles.report(in: directory, owner: ticket.owner, now: Date(), readOnly: true)
                .tickets.first(where: {
                    $0.id != current.id && $0.action != .linkOnly && $0.media != .preview &&
                        !SocialFiles.expired($0, now: Date()) && !$0.postKeys.isDisjoint(with: ticket.postKeys)
                }) {
                try SocialFiles.remove(current.id, in: directory)
                return prior
            }
            // Bookmarks are retained by choice. The seven-day review clock
            // starts only when the person adds details to a kept link.
            var next = ticket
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
        next.minimize()
        guard next.valid, next.revision < Int.max else { throw RecipeImportError.unavailable }
        next.revision += 1
        let bytes = try JSONEncoder().encode(next)
        guard bytes.count <= ticketLimit else { throw RecipeImportError.tooLarge }
        try bytes.write(to: directory.appendingPathComponent(ticket.id.uuidString + ".json"), options: protection)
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
        for url in urls where url.pathExtension == "mov" {
            if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), !retained.contains(id) {
                // An interrupted write can leave an unreferenced temporary movie.
                if !files.fileExists(atPath: directory.appendingPathComponent(id.uuidString + ".json").path) ||
                    result.unreadable == 0 { try? files.removeItem(at: url) }
            }
        }
        // Recover a link upgrade interrupted between the durable richer write
        // and removal of the old bookmark. Never discard edited drafts.
        let upgraded = Set(result.tickets.filter { $0.action != .linkOnly }.flatMap(\.postKeys))
        let redundant = result.tickets.filter {
            $0.action == .linkOnly && !upgraded.isDisjoint(with: $0.postKeys)
        }
        let removed = Set(redundant.map(\.id))
        for old in redundant { try remove(old.id, in: directory) }
        result.tickets.removeAll { removed.contains($0.id) }
        result.tickets.sort { $0.created > $1.created }
        return result
    }
}
#endif
