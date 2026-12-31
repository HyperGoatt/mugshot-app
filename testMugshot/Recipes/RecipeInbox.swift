import Foundation

struct RecipeInboxEntry: Identifiable, Codable, Equatable, Sendable {
    var draft: RecipeImport
    var owner: String
    var confirmed = false
    var createdAt = Date()
    var id: UUID { draft.id }
}

enum RecipeImportError: LocalizedError {
    case changedAccount, unreadable, tooLarge, unavailable, unsupported, missingDetails, duplicate

    var errorDescription: String? {
        switch self {
        case .changedAccount: return "Open Mugshot to check your account, then share again."
        case .unreadable: return "We couldn’t read the recipe. Paste a caption or add a clearer screenshot."
        case .tooLarge: return "Try a shorter caption or a smaller screenshot."
        case .unavailable: return "Couldn’t keep this recipe. Your edits are still here. Try again."
        case .unsupported: return "Keep this link or add a caption or screenshot to see the recipe."
        case .missingDetails: return "Give the recipe a name and add ingredients or steps."
        case .duplicate: return "You’ve saved this post. Open the saved recipe or review changes."
        }
    }
}

/// The app owns the workspace. The extension can only queue an individual, bounded
/// request against the last account activated by this copy of Mugshot.
struct RecipeInbox: Sendable {
    let root: URL
    static var shared: Self? {
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.co.mugshot.app.candlewood") else { return nil }
        #if DEBUG
        let path = "RecipeInbox-development-v1"
        #else
        let path = "RecipeInbox-v1"
        #endif
        return Self(root: group.appendingPathComponent(path, isDirectory: true))
    }

    private static let protection: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    private var current: URL { root.appendingPathComponent("active") }

    private func folder(_ owner: String) throws -> URL {
        guard owner == "guest" || (owner.hasPrefix("user.") && UUID(uuidString: String(owner.dropFirst(5))) != nil)
        else { throw RecipeImportError.changedAccount }
        return root.appendingPathComponent(owner, isDirectory: true)
    }

    #if DEBUG
    // flock is not recursive across separately opened descriptors. A
    // synchronous defaults notification can re-enter on this very thread.
    private var threadKey: String { "co.mugshot.recipe.lock." + root.standardizedFileURL.path }
    var coordinatingHere: Bool { Thread.current.threadDictionary[threadKey] != nil }
    #endif

    // A short cross-process critical section covers the account check and file move.
    private func coordinated<T>(_ operation: () throws -> T) throws -> T {
        #if DEBUG
        guard !coordinatingHere else { throw RecipeImportError.unavailable }
        let key = threadKey
        Thread.current.threadDictionary[key] = true
        defer { Thread.current.threadDictionary.removeObject(forKey: key) }
        #endif
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let lock = root.appendingPathComponent("queue.lock")
        let descriptor = open(lock.path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw RecipeImportError.unavailable }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX) == 0 else { throw RecipeImportError.unavailable }
        defer { flock(descriptor, LOCK_UN) }
        return try operation()
    }

    #if DEBUG
    /// Export authenticates the owner separately. An account that never shared
    /// anything has an empty export even before the extension is activated.
    /// Reading any existing inbox still requires the active owner. This path
    /// never activates an account or removes files during an export.
    func socialExport(owner: String) throws -> SocialReport {
        try coordinated {
            guard owner.hasPrefix("user.") else { throw RecipeImportError.changedAccount }
            let directory = try folder(owner).appendingPathComponent("Social-v1", isDirectory: true)
            do {
                let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
                guard attributes[.type] as? FileAttributeType == .typeDirectory else { throw RecipeImportError.unreadable }
            } catch CocoaError.fileReadNoSuchFile {
                return SocialReport()
            }
            guard try active() == owner else { throw RecipeImportError.changedAccount }
            var report = try SocialFiles.report(in: directory, owner: owner, now: Date(), readOnly: true)
            // An export carries the owner's choice, never the local developer
            // session used to finish it. The live request remains unchanged.
            for index in report.tickets.indices {
                report.tickets[index].sharedReadSession = nil
                report.tickets[index].readOnDevice = nil
                report.tickets[index].assistVersion = nil
                report.tickets[index].assistState = nil
                report.tickets[index].clearSenderChecks()
            }
            return report
        }
    }

    func socialDirectory<T>(owner: String, fromShare: Bool = false, _ operation: (URL) throws -> T) throws -> T {
        try coordinated {
            if fromShare && sharesPaused { throw RecipeImportError.unavailable }
            guard try active() == owner else { throw RecipeImportError.changedAccount }
            return try operation(folder(owner).appendingPathComponent("Social-v1", isDirectory: true))
        }
    }
    #endif

    private func active() throws -> String {
        guard let owner = try? String(contentsOf: current, encoding: .utf8), !owner.isEmpty else {
            throw RecipeImportError.changedAccount
        }
        _ = try folder(owner)
        return owner
    }

    private var pause: URL { root.appendingPathComponent("extension-paused") }
    var sharesPaused: Bool {
        #if !DEBUG
        guard FileManager.default.fileExists(atPath: current.path) else { return true }
        #endif
        return FileManager.default.fileExists(atPath: pause.path)
    }

    func activeOwner() throws -> String {
        try coordinated {
            guard !sharesPaused else { throw RecipeImportError.unavailable }
            return try active()
        }
    }

    func activate(_ owner: String?, sharesEnabled: Bool = true) throws {
        try coordinated {
            if let owner { _ = try folder(owner) }
            try Data((owner ?? "").utf8).write(to: current, options: Self.protection)
            if !sharesEnabled { try Data().write(to: pause, options: Self.protection) }
            else if sharesPaused { try FileManager.default.removeItem(at: pause) }
        }
    }

    private func store(_ entry: RecipeInboxEntry) throws {
        let directory = try folder(entry.owner)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(entry)
        guard data.count <= 2_500_000 else { throw RecipeImportError.tooLarge }
        try data.write(to: directory.appendingPathComponent(entry.id.uuidString + ".json"), options: Self.protection)
    }

    func put(_ entry: RecipeInboxEntry, fromShare: Bool = false) throws {
        try coordinated {
            if fromShare && sharesPaused { throw RecipeImportError.unavailable }
            guard try active() == entry.owner else { throw RecipeImportError.changedAccount }
            if entry.confirmed && !entry.draft.canSave { throw RecipeImportError.missingDetails }
            // A bare link can arrive repeatedly with different tracking parameters.
            // Never replace another review's edits or a confirmed selection.
            if !entry.confirmed, !entry.draft.hasEvidence, entry.draft.cover == nil, entry.draft.pendingText == nil,
               entry.draft.drink.name.recipeTrim.isEmpty, let source = entry.draft.sourceKey,
               try contents(entry.owner).entries.contains(where: { $0.id != entry.id && $0.draft.sourceKey == source }) {
                return
            }
            try store(entry)
        }
    }

    struct ReadReport: Sendable {
        var entries: [RecipeInboxEntry] = []
        var unreadable = 0
    }

    // An interrupted item must not prevent the rest of the inbox from
    // finishing. Keep the original file for recovery and report a partial read.
    private func contents(_ owner: String) throws -> ReadReport {
        let directory = try folder(owner)
        var report = ReadReport()
        guard FileManager.default.fileExists(atPath: directory.path) else { return report }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
        for url in files where url.pathExtension == "json" {
            guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 2_500_000,
                  let entry = try? JSONDecoder().decode(RecipeInboxEntry.self, from: Data(contentsOf: url)),
                  entry.owner == owner, entry.id.uuidString == url.deletingPathExtension().lastPathComponent else {
                report.unreadable += 1
                continue
            }
            report.entries.append(entry)
        }
        report.entries.sort { $0.createdAt > $1.createdAt }
        return report
    }

    func report(for owner: String) throws -> ReadReport {
        try coordinated { try contents(owner) }
    }

    func entries(for owner: String) throws -> [RecipeInboxEntry] {
        try report(for: owner).entries
    }

    func acknowledge(_ id: UUID, owner: String) throws {
        try coordinated {
            guard try active() == owner else { throw RecipeImportError.changedAccount }
            let url = try folder(owner).appendingPathComponent(id.uuidString + ".json")
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }

    func removeAll(for owner: String) throws {
        try coordinated {
            if (try? active()) == owner { try Data().write(to: current, options: Self.protection) }
            let directory = try folder(owner)
            if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        }
    }

    func adoptGuest(into owner: String) throws {
        try coordinated {
            guard owner != "guest" else { return }
            let guest = try contents("guest")
            guard guest.unreadable == 0 else { throw RecipeImportError.unavailable }
            for var entry in guest.entries {
                entry.owner = owner
                let target = try folder(owner).appendingPathComponent(entry.id.uuidString + ".json")
                if !FileManager.default.fileExists(atPath: target.path) { try store(entry) }
                guard try JSONDecoder().decode(RecipeInboxEntry.self, from: Data(contentsOf: target)) == entry else {
                    throw RecipeImportError.unavailable
                }
                try FileManager.default.removeItem(at: try folder("guest").appendingPathComponent(target.lastPathComponent))
            }
            if (try? active()) == "guest" { try Data().write(to: current, options: Self.protection) }
        }
    }
}
