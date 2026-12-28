import Foundation

enum SavedCafeCategory: String, CaseIterable, Identifiable {
    case favorites = "Favorites"
    case wantToTry = "Want to Try"
    case all = "All Cafes"

    var id: String { rawValue }

    var hashVariant: Int {
        Int(MugsySceneResolver.stableSeed(for: rawValue) % 4)
    }
}

enum SavedCafeSort: String, CaseIterable, Identifiable {
    case recentActivity = "Recent activity"
    case highestRated = "Highest rated"
    case name = "Cafe name"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .recentActivity: "arrow.up.arrow.down"
        case .highestRated: "star.fill"
        case .name: "textformat.abc"
        }
    }
}

enum SavedCafeDensity: String, CaseIterable, Identifiable {
    case cards = "Cards"
    case compact = "Compact"

    var id: String { rawValue }
    var systemImage: String { self == .cards ? "rectangle.grid.1x2" : "list.bullet" }
}

enum SavedCafeFilter: Hashable {
    case city(String?)
    case visited, unvisited, multipleVisits
    case fourPlus, fourAndHalfPlus, unrated
    case imported, hasNote, favorite, wantToTry

    enum Group { case cities, visits, score, details }

    var group: Group {
        switch self {
        case .city: .cities
        case .visited, .unvisited, .multipleVisits: .visits
        case .fourPlus, .fourAndHalfPlus, .unrated: .score
        case .imported, .hasNote, .favorite, .wantToTry: .details
        }
    }

    func includes(_ entry: SavedCafeEntry) -> Bool {
        switch self {
        case .city(let name): entry.city == name
        case .visited: entry.visitCount > 0
        case .unvisited: entry.visitCount == 0
        case .multipleVisits: entry.visitCount >= 2
        case .fourPlus: entry.score >= 4
        case .fourAndHalfPlus: entry.score >= 4.5
        case .unrated: entry.score == 0
        case .imported: entry.cafe.discoverySource == .shareImport
        case .hasNote: entry.cafe.discoveryNote?.remoteTrimmedNonEmpty != nil
        case .favorite: entry.cafe.isFavorite
        case .wantToTry: entry.cafe.wantToTry
        }
    }
}

struct SavedCafeFilters: Equatable {
    var selected: Set<SavedCafeFilter> = []

    mutating func toggle(_ filter: SavedCafeFilter) {
        if selected.remove(filter) != nil { return }
        if filter.group == .visits || filter.group == .score {
            selected = selected.filter { $0.group != filter.group }
        }
        selected.insert(filter)
    }

    /// Cities are alternatives. Other choices narrow the result together.
    func includes(_ entry: SavedCafeEntry) -> Bool {
        if selected.contains(where: { $0.group == .cities }) && !selected.contains(.city(entry.city)) { return false }
        return selected.allSatisfy { $0.group == .cities || $0.includes(entry) }
    }

    func count(in entries: [SavedCafeEntry]) -> Int {
        entries.count(where: includes)
    }
}

struct SavedCafeLibraryQuery: Equatable {
    var category: SavedCafeCategory = .favorites
    var searchText = ""
    var sort: SavedCafeSort = .recentActivity
    var filters = SavedCafeFilters()
}

/// One small projection of the person's own library. The sheet preview,
/// visible rows and sort order all use this same set of facts.
struct SavedCafeEntry {
    let cafe: Cafe
    let city: String?
    let visitCount: Int
    let score: Double
    let recent: Date

    init(_ cafe: Cafe, visits: [Visit], lastActivity: Date? = nil, city: String? = nil) {
        self.cafe = cafe
        self.city = city?.remoteTrimmedNonEmpty ?? Self.city(from: cafe.address)
        visitCount = max(cafe.visitCount, visits.count)
        score = Self.personalScore(cafe, visits: visits)
        let imported = cafe.discoverySource == .shareImport ? cafe.discoveredAt : nil
        recent = [visits.map(\.createdAt).max(), lastActivity, imported].compactMap { $0 }.max() ?? .distantPast
    }

    static func personalScore(_ cafe: Cafe, visits: [Visit]) -> Double {
        let scores = visits.map(\.overallScore).filter { $0 > 0 }
        return scores.isEmpty ? max(0, cafe.averageRating) : scores.reduce(0, +) / Double(scores.count)
    }

    private static let countryNames: Set<String> = {
        let english = Locale(identifier: "en_US")
        return Set(Locale.Region.isoRegions.compactMap {
            english.localizedString(forRegionCode: $0.identifier)?.lowercased()
        }).union(["usa", "us", "uk"])
    }()

    /// A missing or street-only address belongs in the unassigned bucket.
    /// Use existing address text only, without requesting the person's location.
    static func city(from address: String) -> String? {
        var fields = address.components(separatedBy: ",").compactMap(\.remoteTrimmedNonEmpty)
        if let last = fields.last, fields.count > 1, countryNames.contains(last.lowercased()) { fields.removeLast() }
        guard fields.count >= 2, let tail = fields.last else { return nil }
        let state = tail.range(of: #"^(?:[A-Z]{2}(?:\s|$)|[\p{L} .]+\s+\d{5}(?:-\d{4})?$)"#,
                               options: .regularExpression) != nil
        let part = state ? fields[fields.count - 2] : tail
        let name = part.replacingOccurrences(of: #"^\d{4,6}\s+"#, with: "", options: .regularExpression)
        guard (2...70).contains(name.count), name.contains(where: \.isLetter),
              !name.contains(where: \.isNumber),
              !["unknown", "location unavailable", "address unavailable"].contains(name.lowercased()) else { return nil }
        return name
    }
}

enum SavedCafeLibraryProjector {
    static func entries(
        cafes: [Cafe],
        visits: [Visit],
        query: SavedCafeLibraryQuery,
        remoteActivityDates: [UUID: Date] = [:],
        remoteCities: [UUID: String] = [:]
    ) -> [SavedCafeEntry] {
        let visitsByCafeID = Dictionary(grouping: visits.filter { $0.context == .cafe }, by: \.cafeId)
        let search = normalized(query.searchText)
        return cafes.compactMap { cafe in
            if query.category == .favorites && !cafe.isFavorite { return nil }
            if query.category == .wantToTry && !cafe.wantToTry { return nil }
            let entry = SavedCafeEntry(cafe, visits: visitsByCafeID[cafe.id, default: []],
                                       lastActivity: remoteActivityDates[cafe.remoteCafeId ?? cafe.id] ?? remoteActivityDates[cafe.id],
                                       city: remoteCities[cafe.remoteCafeId ?? cafe.id])
            if !search.isEmpty {
                let words = [cafe.consumerDisplayName, cafe.address, cafe.consumerPlaceCategory ?? "", entry.city ?? ""]
                guard normalized(words.joined(separator: " ")).contains(search) else { return nil }
            }
            return entry
        }
    }

    static func project(
        cafes: [Cafe],
        visits: [Visit],
        query: SavedCafeLibraryQuery,
        remoteActivityDates: [UUID: Date] = [:],
        remoteCities: [UUID: String] = [:]
    ) -> [Cafe] {
        entries(cafes: cafes, visits: visits, query: query, remoteActivityDates: remoteActivityDates,
                remoteCities: remoteCities)
            .filter(query.filters.includes)
            .sorted { lhs, rhs in
                switch query.sort {
                case .recentActivity:
                    if lhs.recent != rhs.recent { return lhs.recent > rhs.recent }
                    if lhs.visitCount != rhs.visitCount { return lhs.visitCount > rhs.visitCount }
                case .highestRated:
                    if lhs.score != rhs.score { return lhs.score > rhs.score }
                case .name: break
                }
                return lhs.cafe.consumerDisplayName.localizedCaseInsensitiveCompare(rhs.cafe.consumerDisplayName) == .orderedAscending
            }.map(\.cafe)
    }

    private static func normalized(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }
}

enum CafePhotoSelection {
    static func mostRecentLocalPosterPath(in visits: [Visit]) -> String? {
        visits
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap { $0.posterImagePath?.remoteTrimmedNonEmpty }
            .first
    }

    static func mostRecentRemotePosterURL(in visits: [RemoteVisitSummary]) -> String? {
        visits
            .sorted { $0.visit.createdAtDate > $1.visit.createdAtDate }
            .compactMap { $0.visit.posterPhotoURL?.remoteTrimmedNonEmpty }
            .first
    }

    static func isRemotePhotoReference(_ value: String) -> Bool {
        if VisitPhotoStorageReference(storedValue: value) != nil {
            return true
        }
        guard let scheme = URL(string: value)?.scheme?.lowercased() else {
            return false
        }
        return scheme == "https" || scheme == "http"
    }
}
