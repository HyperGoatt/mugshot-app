import Foundation
import CryptoKit

/// A local match can select an independent public search string. Never build
/// a Google query from MapKit, a personal pin, a visit, or an arbitrary URL.
struct CafeLookupDirectory {
    private struct Branch: Decodable {
        let name: String
        let title: String?
        let address: String
        let appleID: String?
    }
    private let branches: [Branch]

    static let current: Self = {
        #if DEBUG
        if CafeTextSearch.isConfigured {
            return Self(Bundle.main.object(forInfoDictionaryKey: "MUGSHOT_QUERY_DATA") as? String)
        }
        #endif
        return Self(nil)
    }()

    init(_ base64: String?) {
        guard let base64, let data = Data(base64Encoded: base64),
              let rows = try? JSONDecoder().decode([Branch].self, from: data) else {
            branches = []
            return
        }
        branches = rows
    }

    func query(for cafe: Cafe) -> String? {
        let apple = cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty
        guard apple != nil || cafe.remoteCafeId != nil, cafe.location != nil,
              let name = cafe.name.remoteTrimmedNonEmpty,
              let address = cafe.address.remoteTrimmedNonEmpty else { return nil }
        let title = CafeIdentity.normalizedName(name)
        let local = Self.components(address)
        guard !title.isEmpty, local.count >= 2, local[0].contains(where: \.isNumber) else { return nil }
        let matches = branches.filter { branch in
            guard branch.appleID == nil || branch.appleID == apple,
                  branch.name.remoteTrimmedNonEmpty != nil,
                  title == CafeIdentity.normalizedName(branch.title ?? branch.name)
                    || title == CafeIdentity.normalizedName(branch.name) else { return false }
            let parts = Self.components(branch.address)
            guard parts.count >= 3 else { return false }
            // A map preview may omit the state. Require the independent
            // record to have a matching storefront ID for this shorter form.
            if local.count == 2 {
                return branch.appleID != nil && parts.count == 3 && parts.starts(with: local)
            }
            return parts == local
        }
        guard matches.count == 1, let match = matches.first else { return nil }
        return "\(match.name), \(match.address)"
    }

    static func components(_ value: String) -> [String] {
        let aliases = ["street":"st", "avenue":"ave", "road":"rd", "boulevard":"blvd",
                       "drive":"dr", "lane":"ln", "place":"pl", "highway":"hwy",
                       "north":"n", "south":"s", "west":"w", "east":"e",
                       "suite":"unit", "ste":"unit", "apartment":"unit"]
        var parts = value.replacingOccurrences(of: "#", with: " unit ")
            .split { $0 == "," || $0.isNewline }
            .map { CafeIdentity.normalizedName(String($0)).split(separator: " ").map(String.init) }
        if let last = parts.last, ["us","usa","united states"].contains(last.joined(separator: " ")) {
            parts.removeLast()
        }
        if let last = parts.last?.last, last.count == 5 && last.allSatisfy(\.isNumber), parts.count >= 3 {
            parts[parts.count - 1].removeLast()
            if parts.last?.isEmpty == true { parts.removeLast() }
        }
        return parts.map { words in words.map { aliases[$0] ?? $0 }.joined(separator: " ") }
            .filter { !$0.isEmpty }
    }
}

/// Store only opaque provider IDs under a viewer-scoped key. An explicit
/// rejection outlives candidate expiry and wins over a late network response.
@MainActor
struct CafePlaceMemory {
    // Keep the storage key stable so a new matching rule cannot erase
    // the viewer's manual selections or hidden IDs.
    private static let currentAutomaticVersion = 2

    private struct Record: Codable, Equatable {
        var hidden = Set<String>()
        var selected: String?
        var automatic: String?
        var automaticVersion: Int?
        var validUntil: Date?
        var fingerprint: String?
    }

    private let defaults: UserDefaults
    private let key: String
    private let fingerprint: String

    init?(cafe: Cafe, viewer: UUID?, defaults: UserDefaults = .standard) {
        let apple = cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty.map { "apple:" + $0 }
        let remote = cafe.remoteCafeId.map { "catalog:" + $0.uuidString }
        guard let store = apple ?? remote else { return nil }
        self.defaults = defaults
        key = "cafe.place.v1." + Self.digest((viewer?.uuidString ?? "guest") + "|" + store)
        fingerprint = Self.digest(CafeIdentity.normalizedName(cafe.name) + "|" + CafeIdentity.normalizedName(cafe.address))
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private var record: Record {
        get {
            guard let data = defaults.data(forKey: key) else { return Record() }
            return (try? JSONDecoder().decode(Record.self, from: data)) ?? Record()
        }
        nonmutating set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: key) }
        }
    }

    func isHidden(_ id: String) -> Bool { record.hidden.contains(id) }

    var reusable: CafePlaceLink? { reusable(at: Date()) }

    func reusable(at now: Date) -> CafePlaceLink? {
        let entry = record
        if entry.fingerprint == fingerprint {
            if let selected = entry.selected, !entry.hidden.contains(selected),
               CafePlaceTarget.placeID(selected) != nil { return .selection(selected) }
            if entry.automaticVersion == Self.currentAutomaticVersion,
               let automatic = entry.automatic, let expiration = entry.validUntil,
               expiration > now, entry.hidden.isEmpty,
               CafePlaceTarget.placeID(automatic) != nil { return .automatic(automatic) }
        }
        return entry.hidden.isEmpty ? nil : .missing
    }

    /// Capture the viewer's choice when loading starts. Only the displayed
    /// card that confirms its ID can commit, and a newer correction wins.
    func pendingChoice(_ link: CafePlaceLink) -> @MainActor () -> CafePlaceLink {
        let before = record
        return {
            if self.record == before { self.remember(link) }
            return self.reusable ?? .missing
        }
    }

    func remember(_ link: CafePlaceLink, now: Date = Date()) {
        var entry = record
        guard let id = link.googleID, CafePlaceTarget.placeID(id) != nil,
              !entry.hidden.contains(id) else { return }
        switch link {
        case .selection:
            entry.selected = id
            entry.automatic = nil
            entry.automaticVersion = nil
            entry.validUntil = nil
        case .automatic:
            guard entry.hidden.isEmpty, entry.selected == nil || entry.fingerprint != fingerprint else { return }
            if entry.automaticVersion == Self.currentAutomaticVersion,
               entry.automatic == id, entry.fingerprint == fingerprint,
               let deadline = entry.validUntil, deadline > now { return }
            entry.selected = nil
            entry.automatic = id
            entry.automaticVersion = Self.currentAutomaticVersion
            entry.validUntil = now.addingTimeInterval(30 * 86400)
        default: return
        }
        entry.fingerprint = fingerprint
        record = entry
    }

    /// Keep the previous value in this sheet only. A later correction wins.
    @discardableResult
    func hide(_ id: String) -> (() -> Bool)? {
        let prior = record
        guard CafePlaceTarget.placeID(id) != nil, !prior.hidden.contains(id) else { return nil }
        var entry = prior
        entry.hidden.insert(id)
        if entry.selected == id { entry.selected = nil }
        entry.automatic = nil
        entry.automaticVersion = nil
        entry.validUntil = nil
        record = entry
        return { [entry] in
            guard self.record == entry else { return false }
            self.record = prior
            return true
        }
    }
}
