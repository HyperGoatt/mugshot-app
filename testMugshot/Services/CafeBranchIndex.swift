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

    func query(for cafe: Cafe) -> String? {
        guard cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty != nil || cafe.remoteCafeId != nil,
              let point = cafe.location, CLLocationCoordinate2DIsValid(point),
              !Task.isCancelled else { return nil }
        let local = CafeLookupDirectory.components(cafe.address)
        let title = Self.businessName(cafe.name)
        guard !title.isEmpty, local.count >= 2, local[0].first?.isNumber == true else { return nil }
        let origin = CLLocation(latitude: point.latitude, longitude: point.longitude)

        return read { database -> String? in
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
            var candidates = Set<String>()
            while !Task.isCancelled {
                switch sqlite3_step(statement) {
                case SQLITE_ROW:
                    let branch = CLLocation(latitude: sqlite3_column_double(statement, 5),
                                            longitude: sqlite3_column_double(statement, 6))
                    guard branch.distance(from: origin) <= 180 else { continue }
                    let fields = (0...4).compactMap { column in
                        sqlite3_column_text(statement, Int32(column)).map { String(cString: $0) }
                    }
                    guard fields.count == 5, Self.businessName(fields[0]) == title,
                          Self.matchesStreet(local[0], publicStreet: fields[1]),
                          CafeLookupDirectory.components(fields[2]).first == local[1] else { continue }
                    if local.count >= 3 {
                        let region = CafeIdentity.normalizedName(fields[3])
                        guard local[2] == region else { continue }
                    }
                    candidates.insert(fields.joined(separator: ", "))
                    if candidates.count > 1 { return nil }
                case SQLITE_DONE: return candidates.first
                default: return nil
                }
            }
            return nil
        }
    }

    private static func matchesStreet(_ local: String, publicStreet: String) -> Bool {
        let parts = CafeLookupDirectory.components(publicStreet)
        guard !parts.isEmpty, parts.count <= 2 else { return false }
        let street = parts.joined(separator: " ")
        if street == local { return true }
        // Some pins omit the suite. Only the public record can fill it in,
        // and a second possible suite makes the entire lookup ambiguous.
        let tokens = street.split(separator: " ")
        guard let unit = tokens.lastIndex(of: "unit"), unit == tokens.count - 2,
              !local.split(separator: " ").contains("unit") else { return false }
        return tokens.prefix(unit).joined(separator: " ") == local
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
