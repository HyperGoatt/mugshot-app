#if DEBUG
import Foundation

/// A time-limited local diagnostic. Enabling it requires a development launch
/// argument. Every observation requires a separate, explicit Record tap.
struct SocialShareCheck: Sendable {
    enum Origin: String, Codable, CaseIterable {
        case unknown = "Unconfirmed"
        case tiktok = "TikTok app"
        case instagram = "Instagram app"
        case paste = "Pasted link"
        case supplied = "Supplied media"
        case fixture = "Local test"
    }
    enum Example: String, Codable, CaseIterable {
        case unknown = "Unclassified"
        case cafe = "One cafe"
        case roundup = "Cafe roundup"
        case caption = "Written recipe"
        case speech = "Spoken recipe"
        case silent = "Text on video"
        case slides = "Photo sequence"
    }
    enum Caption: String, Codable, CaseIterable {
        case unknown = "Not checked"
        case full = "Complete"
        case partial = "Partial"
        case missing = "Missing"
        case absent = "No original caption"
    }
    enum Display: String, Codable, CaseIterable {
        case unknown = "Not checked"
        case normal = "Default"
        case expanded = "Expanded"
        case collapsed = "Collapsed"
    }

    struct Record: Codable, Equatable {
        let observation: SocialShareObservation
        var origin: Origin = .unknown
        var example: Example = .unknown
        var caption: Caption = .unknown
        var display: Display = .unknown
        var repeated = false
        var simulator: Bool {
            #if targetEnvironment(simulator)
            true
            #else
            false
            #endif
        }
    }

    let root: URL
    // A new start supersedes the previous session. A stale sheet cannot
    // append to a new session, even if the same app group is still installed.
    struct Session: Codable, Equatable {
        var id = UUID()
        var start: Date
        var finished: Bool?
    }

    struct Summary {
        let session: Session
        let active: Bool
        var entries = 0
        var linkOnly = 0
        var withText = 0
        var withMedia = 0
        var nativeCount = 0
        var repeats = 0
        var counts = [String: Int]()
    }
    private var marker: URL { root.appendingPathComponent("session.json") }
    private var files: FileManager { FileManager.default }
    static var shared: Self? {
        let identifier = "group.co.mugshot.app.candlewood"
        guard let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else { return nil }
        return Self(root: group.appendingPathComponent("Library/Caches/ShareCheck-development-v1", isDirectory: true))
    }

    func configure(_ arguments: [String], now: Date = Date()) throws {
        let enable = arguments.contains("--check-social-shares")
        let disable = arguments.contains("--end-share-check")
        if files.fileExists(atPath: marker.path) {
            let start = try? JSONDecoder().decode(Session.self, from: Data(contentsOf: marker)).start
            if disable || enable || (start.map { now.timeIntervalSince($0) >= 86_400 } ?? true) {
                try files.removeItem(at: root)
            }
        }
        guard enable && !disable else { return }
        try files.createDirectory(at: root, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        try JSONEncoder().encode(Session(start: now)).write(to: marker, options: [.atomic, .completeFileProtection])
    }

    func active(at now: Date = Date()) -> Session? {
        guard let session = try? JSONDecoder().decode(Session.self, from: Data(contentsOf: marker)),
              session.finished != true, (0..<1_800).contains(now.timeIntervalSince(session.start)) else { return nil }
        return session
    }

    func finish(_ session: Session) throws {
        guard (try? JSONDecoder().decode(Session.self, from: Data(contentsOf: marker))) == session else {
            throw RecipeImportError.unavailable
        }
        var done = session
        done.finished = true
        try JSONEncoder().encode(done).write(to: marker, options: [.atomic, .completeFileProtection])
    }

    func summary(at now: Date = Date()) throws -> Summary? {
        guard files.fileExists(atPath: marker.path) else { return nil }
        let session = try JSONDecoder().decode(Session.self, from: Data(contentsOf: marker))
        guard (0..<86_400).contains(now.timeIntervalSince(session.start)) else { return nil }
        var summary = Summary(session: session, active: active(at: now) != nil)
        let directory = root.appendingPathComponent(session.id.uuidString, isDirectory: true)
        guard files.fileExists(atPath: directory.path) else { return summary }
        let paths = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        for url in paths.prefix(96) where url.pathExtension == "json" {
            let file = try JSONDecoder().decode(ObservationFile.self, from: Data(contentsOf: url))
            let sample = file.record
            let facts = sample.observation
            summary.entries += 1
            let offered = facts.imageCount + facts.movieCount + facts.audioCount > 0
            if offered { summary.withMedia += 1 }
            if facts.textSize != .none { summary.withText += 1 }
            if !offered && facts.textSize == .none && (facts.platform != nil || facts.url) { summary.linkOnly += 1 }
            guard !file.simulator, sample.example != .unknown, [.tiktok, .instagram].contains(sample.origin) else { continue }
            if sample.repeated { summary.repeats += 1; continue }
            summary.nativeCount += 1
            summary.counts[sample.origin.rawValue + "/" + sample.example.rawValue, default: 0] += 1
        }
        return summary
    }

    func record(_ record: Record, id: UUID, session: Session, now: Date = Date()) throws {
        guard active(at: now) == session else { throw RecipeImportError.unavailable }
        let directory = root.appendingPathComponent(session.id.uuidString, isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        let target = directory.appendingPathComponent(id.uuidString + ".json")
        if files.fileExists(atPath: target.path) { return }
        guard try files.contentsOfDirectory(atPath: directory.path).count < 96 else { throw RecipeImportError.tooLarge }
        let data = try JSONEncoder().encode(ObservationFile(simulator: record.simulator, record: record))
        try data.write(to: target, options: [.atomic, .completeFileProtection])
        guard active(at: now) == session else {
            try? files.removeItem(at: target)
            throw RecipeImportError.unavailable
        }
    }

    private struct ObservationFile: Codable {
        let simulator: Bool
        let record: Record
    }
}
#endif
