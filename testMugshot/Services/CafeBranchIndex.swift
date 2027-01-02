#if DEBUG
import CoreLocation
import Foundation
import SQLite3

/// Read only nearby independent storefronts. No device position or MapKit
/// content is forwarded to the data provider or used as Google query text.
actor CafeBranchIndex {
    static let resource = Bundle.main.url(forResource: "CafeBranches.local", withExtension: "sqlite")
    static let shared = CafeBranchIndex(url: resource)

    struct Notice: Sendable {
        let title: String
        let body: String
    }

    private let url: URL?

    init(url: URL?) {
        self.url = url
    }

    func notices() -> [Notice] {
        read { database in
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(database, "SELECT title,body FROM notices ORDER BY rowid", -1, &statement, nil) == SQLITE_OK
            else { return [] }
            var entries: [Notice] = []
            while sqlite3_step(statement) == SQLITE_ROW {
                if let title = sqlite3_column_text(statement, 0), let body = sqlite3_column_text(statement, 1) {
                    entries.append(Notice(title: String(cString: title), body: String(cString: body)))
                }
            }
            return entries
        } ?? []
    }

    func storefront(for cafe: Cafe) -> CafeStorefront? {
        guard cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty != nil,
              let point = cafe.location, CLLocationCoordinate2DIsValid(point),
              !Task.isCancelled else { return nil }
        let local = CafeLookupDirectory.components(cafe.address)
        let title = Self.businessName(cafe.name)
        guard Self.isDistinctive(title), (2...3).contains(local.count),
              local[0].first?.isNumber == true else { return nil }
        let canUseAliases = local.count == 3 && local[2].count == 2 &&
            local[0].split(separator: " ").first?.allSatisfy(\.isNumber) == true
        let alternateName = canUseAliases ? Self.alternateName(cafe.name) : nil
        let alternateStreet = Self.streetAliases(local[0])
        let origin = CLLocation(latitude: point.latitude, longitude: point.longitude)

        return read { database -> CafeStorefront? in
            let sql = """
                SELECT name, street, city, region, country, lat, lon FROM branches
                WHERE lat BETWEEN ?1 AND ?2 AND lon BETWEEN ?3 AND ?4
                """
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
            let tolerance = 0.002 / max(0.01, cos(point.latitude * .pi / 180))
            sqlite3_bind_double(statement, 1, point.latitude - 0.002)
            sqlite3_bind_double(statement, 2, point.latitude + 0.002)
            sqlite3_bind_double(statement, 3, point.longitude - tolerance)
            sqlite3_bind_double(statement, 4, point.longitude + tolerance)
            var exact = Set<CafeStorefront>()
            var alternatives = Set<CafeStorefront>()
            var matchedStreet: String?
            while !Task.isCancelled {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    let latitude = sqlite3_column_double(statement, 5)
                    let longitude = sqlite3_column_double(statement, 6)
                    let point = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
                    guard CLLocationCoordinate2DIsValid(point),
                          CLLocation(latitude: latitude, longitude: longitude).distance(from: origin) <= 180 else { continue }
                    let fields = (0...4).compactMap { column in
                        sqlite3_column_text(statement, Int32(column)).map { String(cString: $0) }
                    }
                    guard fields.count == 5, fields[4] == "US",
                          CafeLookupDirectory.components(fields[2]).first == local[1],
                          local.count == 2 || CafeIdentity.normalizedName(fields[3]) == local[2] else { continue }
                    let parts = CafeLookupDirectory.components(fields[1])
                    guard (1...2).contains(parts.count) else { continue }
                    let street = parts.joined(separator: " ")
                    let canonicalStreet = Self.streetAliases(street)
                    let matches = Self.businessName(fields[0]) == title && Self.matchesStreet(local[0], street)
                    if !matches {
                        guard let alternateName, Self.alternateName(fields[0]) == alternateName,
                              Self.matchesStreet(alternateStreet, canonicalStreet) else { continue }
                    }
                    // Apple supplies comparisons only. All text and both coordinates come from the index.
                    let candidate = CafeStorefront(name: fields[0], street: fields[1], city: fields[2],
                                                   region: fields[3], country: fields[4],
                                                   latitude: latitude, longitude: longitude)
                    guard candidate.isValid else { continue }
                    // A missing suite cannot break a tie between different possible storefronts.
                    if let matchedStreet, matchedStreet != canonicalStreet { return nil }
                    matchedStreet = canonicalStreet
                    if matches {
                        exact.insert(candidate)
                        if exact.count > 1 { return nil }
                    } else {
                        alternatives.insert(candidate)
                    }
                case SQLITE_DONE:
                    if let match = exact.first { return match }
                    // Count competing branches across the full search radius, even if only one is close.
                    guard alternatives.count == 1, let match = alternatives.first,
                          CLLocation(latitude: match.latitude, longitude: match.longitude)
                            .distance(from: origin) <= 60 else { return nil }
                    return match
                default: return nil
                }
            }
            return nil
        }
    }

    // Only abbreviate a street suffix. Keep the number, direction and suite intact.
    private static func streetAliases(_ street: String) -> String {
        var words = street.split(separator: " ")
        var end = words.firstIndex(of: "unit") ?? words.count
        if end > 0, ["n", "s", "e", "w", "ne", "se", "nw", "sw"].contains(words[end - 1]) { end -= 1 }
        guard end > 2 else { return street }
        let suffixes: [Substring: Substring] = ["parkway": "pkwy", "turnpike": "tpke", "square": "sq",
                                                 "circle": "cir", "court": "ct", "terrace": "ter"]
        if let suffix = suffixes[words[end - 1]] { words[end - 1] = suffix }
        return words.joined(separator: " ")
    }

    private static func matchesStreet(_ local: String, _ street: String) -> Bool {
        if street == local { return true }
        // Some pins omit the suite. Only the public record can fill it in,
        // and a second possible suite makes the entire lookup ambiguous.
        let tokens = street.split(separator: " ")
        guard let unit = tokens.lastIndex(of: "unit"), unit == tokens.count - 2,
              !local.split(separator: " ").contains("unit") else { return false }
        return tokens.prefix(unit).joined(separator: " ") == local
    }

    private static func isDistinctive(_ name: String) -> Bool {
        let generic: Set<Substring> = ["the", "coffee", "cafe", "co", "company", "shop", "roasters",
                                       "roastery", "house", "bar", "tea", "bakery", "espresso", "restaurant"]
        return name.split(separator: " ").contains { !generic.contains($0) && $0.contains(where: \.isLetter) }
    }

    private static func alternateName(_ value: String) -> String? {
        let spelling = value.lowercased().replacingOccurrences(of: "’s", with: "s")
            .replacingOccurrences(of: "'s", with: "s")
        var words = CafeIdentity.normalizedName(spelling).split(separator: " ")
        if words.suffix(2) == ["coffee", "company"] { words.removeLast() }
        let title = businessName(words.joined(separator: " "))
        return title.count >= 4 && isDistinctive(title) ? title : nil
    }

    // Accept an omitted category suffix only with the same numbered street,
    // locality and a nearby position. Never perform a broad substring search.
    private static func businessName(_ name: String) -> String {
        var words = CafeIdentity.normalizedName(name).split(separator: " ")
        let endings: Set<Substring> = ["coffee", "cafe", "co", "shop", "roasters", "roastery", "house"]
        while words.count > 1, let last = words.last, endings.contains(last) {
            words.removeLast()
        }
        return words.joined(separator: " ")
    }

    private func read<T>(_ operation: (OpaquePointer) -> T?) -> T? {
        guard let url, url.isFileURL, !Task.isCancelled else { return nil }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let database else { return nil }
        var version: OpaquePointer?
        defer { sqlite3_finalize(version) }
        guard sqlite3_prepare_v2(database, "PRAGMA user_version", -1, &version, nil) == SQLITE_OK,
              sqlite3_step(version) == SQLITE_ROW, sqlite3_column_int(version, 0) == 1 else { return nil }
        return operation(database)
    }
}
#endif
