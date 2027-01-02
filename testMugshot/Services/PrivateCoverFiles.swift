import Foundation

/// A local preference never changes a saved place or its public photos.
/// No post media or addresses are written here. The directory is inside
/// the owner's workspace for account deletion, outside its sync manifest.
enum PrivateCoverTarget: Equatable, Hashable, Sendable {
    case recipe(UUID), cafe(UUID)

    var id: UUID {
        switch self { case .recipe(let id), .cafe(let id): return id }
    }
    var key: String {
        switch self {
        case .recipe(let id): return "recipe-" + id.uuidString
        case .cafe(let id): return "cafe-" + id.uuidString
        }
    }
}

struct PrivateCoverFiles: Sendable {
    enum Choice: Equatable, Sendable { case automatic, hidden, ownerPhoto(Data) }
    let root: URL
    private var directory: URL { root.appendingPathComponent("private-covers", isDirectory: true) }
    private func location(_ target: PrivateCoverTarget) -> URL { directory.appendingPathComponent(target.key) }

    private func write(_ bytes: Data, to file: URL) throws {
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try folder.setResourceValues(attributes)
        try bytes.write(to: file, options: [.atomic, .completeFileProtection])
    }

    func choice(for target: PrivateCoverTarget) -> Choice {
        let url = location(target)
        guard FileManager.default.fileExists(atPath: url.path) else { return .automatic }
        guard let data = try? Data(contentsOf: url), !data.isEmpty,
              data.count <= 1_500_000, case .cafe = target else { return .hidden }
        return .ownerPhoto(data)
    }

    func save(_ value: Choice, for target: PrivateCoverTarget) throws {
        let url = location(target)
        switch value {
        case .automatic:
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        case .hidden:
            try write(Data(), to: url)
        case .ownerPhoto(let data):
            guard case .cafe = target, !data.isEmpty, data.count <= 1_500_000 else { throw CocoaError(.fileWriteUnknown) }
            try write(data, to: url)
        }
    }

    // Only a photo the owner explicitly picked. Temporary social previews
    // never enter draft storage or the workspace media manifest.
    private func draftURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("draft-" + id.uuidString)
    }

    func saveDraftPhoto(_ data: Data, id: UUID) throws {
        guard !data.isEmpty, data.count <= 1_500_000 else { throw CocoaError(.fileWriteUnknown) }
        try write(data, to: draftURL(id))
    }

    func draftPhoto(_ id: UUID) -> Data? {
        guard let bytes = try? Data(contentsOf: draftURL(id)), bytes.count <= 1_500_000 else { return nil }
        return bytes
    }

    func removeDraftPhoto(_ id: UUID) { try? FileManager.default.removeItem(at: draftURL(id)) }

    /// Called by guest adoption with only the records the owner is adopting.
    /// Never copy cafe data, source grants, unrelated files or existing choices.
    func adoptGuestRecipes(from source: Self, recipeIDs: [UUID], draftIDs: [UUID]) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: source.directory.path) else { return }
        for id in recipeIDs {
            let from = source.location(.recipe(id))
            let to = location(.recipe(id))
            guard manager.fileExists(atPath: from.path), !manager.fileExists(atPath: to.path) else { continue }
            guard try Data(contentsOf: from).isEmpty else { continue }
            try save(.hidden, for: .recipe(id))
            guard try Data(contentsOf: to).isEmpty else { throw CocoaError(.fileWriteUnknown) }
        }
        for id in draftIDs {
            let from = source.draftURL(id)
            let to = draftURL(id)
            guard manager.fileExists(atPath: from.path), !manager.fileExists(atPath: to.path) else { continue }
            let data = try Data(contentsOf: from)
            try saveDraftPhoto(data, id: id)
            guard try Data(contentsOf: to) == data else { throw CocoaError(.fileWriteUnknown) }
        }
    }

    #if DEBUG
    // Only receipt IDs, never media, provider links, tokens or raw text.
    func enable(_ ticket: UUID, for target: PrivateCoverTarget) throws {
        try write(Data(ticket.uuidString.utf8), to: location(target).appendingPathExtension("source"))
    }

    func receipt(for target: PrivateCoverTarget) -> UUID? {
        guard let raw = try? String(contentsOf: location(target).appendingPathExtension("source"), encoding: .utf8) else { return nil }
        return UUID(uuidString: raw)
    }
    #endif
}
