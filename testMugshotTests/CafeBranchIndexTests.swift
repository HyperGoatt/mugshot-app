#if DEBUG
import Foundation
import SQLite3
import Testing
@testable import testMugshot

struct CafeBranchIndexTests {
    private var pin: Cafe {
        Cafe(name: "Coastal Morning", location: .init(latitude: 32.65, longitude: -79.94),
             address: "103 East Cooper Avenue, Folly Beach, SC 29439, United States",
             appleMapsPlaceID: "public-branch", discoveryNote: "Private note")
    }

    private func fixture(extra: String = "") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var database: OpaquePointer?
        try #require(sqlite3_open(url.path, &database) == SQLITE_OK)
        defer { sqlite3_close(database) }
        let sql = """
            PRAGMA user_version=1;
            CREATE TABLE branches (name,street,city,region,country,lat,lon);
            CREATE TABLE notices (title,body);
            INSERT INTO notices VALUES ('Provider','Terms');
            INSERT INTO branches VALUES
              ('Coastal Morning Cafe','103 E Cooper Ave','Folly Beach','SC','US',32.6501,-79.9399),
              ('Coastal Morning Cafe','103 E Cooper Ave','Folly Beach','SC','US',32.665,-79.94),
              ('Coastal Morning','105 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94);
            \(extra)
            """
        try #require(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK)
        return url
    }

    @Test func publicRecordSuppliesAllTextIncludingMissingSuffixAndRegion() async throws {
        let url = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let db = CafeBranchIndex(url: url)
        var cafe = pin
        let expected = "Coastal Morning Cafe, 103 E Cooper Ave, Folly Beach, SC, US"
        #expect(await db.query(for: cafe) == expected)
        cafe.address = "103 E Cooper Ave, Folly Beach"
        #expect(await db.query(for: cafe) == expected)
        #expect(await db.notices().first?.body == "Terms")
    }

    @Test func omittedUnitRequiresOneUniqueBranchAndPreservesProviderUnit() async throws {
        let a = """
            INSERT INTO branches VALUES
            ('Juniper Cup','103 E Cooper Ave Unit A','Folly Beach','SC','US',32.65,-79.94);
            """
        let url = try fixture(extra: a)
        let another = try fixture(extra: a + a.replacingOccurrences(of: "Unit A", with: "Unit B"))
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: another)
        }
        var cafe = pin
        cafe.name = "Juniper Cup"
        let expected = "Juniper Cup, 103 E Cooper Ave Unit A, Folly Beach, SC, US"
        let single = CafeBranchIndex(url: url)
        let multiple = CafeBranchIndex(url: another)
        #expect(await single.query(for: cafe) == expected)
        #expect(await multiple.query(for: cafe) == nil)
        cafe.address = "103 E Cooper Ave Suite B, Folly Beach, SC"
        #expect(await single.query(for: cafe) == nil)
        cafe.address = "103 E Cooper Ave #A, Folly Beach, SC"
        #expect(await multiple.query(for: cafe) == expected)
    }

    @Test func addressConflictsAmbiguityAndPrivatePinsFailClosed() async throws {
        let url = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let db = CafeBranchIndex(url: url)
        for address in ["", "103 Main St, Folly Beach", "103 E Cooper Avenue, Folly Beach, MA",
                        "103 E Cooper Ave #4, Folly Beach", "103 E Cooper Ave, Another Town"] {
            var cafe = pin
            cafe.address = address
            #expect(await db.query(for: cafe) == nil)
        }
        var other = pin
        other.appleMapsPlaceID = nil
        #expect(await db.query(for: other) == nil)
        other = pin
        other.name = "Coastal Evening"
        #expect(await db.query(for: other) == nil)
        other = pin
        other.location = .init(latitude: 32.68, longitude: -79.94)
        #expect(await db.query(for: other) == nil)
        let duplicate = try fixture(extra: """
            INSERT INTO branches VALUES
            ('Coastal Morning Coffee','103 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94);
            """)
        defer { try? FileManager.default.removeItem(at: duplicate) }
        #expect(await CafeBranchIndex(url: duplicate).query(for: pin) == nil)
        #expect(await CafeBranchIndex(url: nil).query(for: pin) == nil)
    }
}
#endif
