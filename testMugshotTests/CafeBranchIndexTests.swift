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
        let storefront = await db.storefront(for: cafe)
        #expect(storefront?.text == expected)
        #expect(storefront?.latitude == 32.6501)
        #expect(storefront?.longitude == -79.9399)
        cafe.address = "103 E Cooper Ave, Folly Beach"
        #expect(await db.storefront(for: cafe)?.text == expected)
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
        #expect(await single.storefront(for: cafe)?.text == expected)
        #expect(await multiple.storefront(for: cafe)?.text == nil)
        cafe.address = "103 E Cooper Ave Suite B, Folly Beach, SC"
        #expect(await single.storefront(for: cafe)?.text == nil)
        cafe.address = "103 E Cooper Ave #A, Folly Beach, SC"
        #expect(await multiple.storefront(for: cafe)?.text == expected)
    }

    @Test func fallbackUsesIndependentSpellingAndCoordinatesWithinSixtyMeters() async throws {
        let url = try fixture(extra: """
            INSERT INTO branches VALUES
            ('Juniper','104 E Cooper Pkwy','Folly Beach','SC','US',32.6502,-79.94),
            ('Old Timer''s Cafe','106 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94);
            """)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = CafeBranchIndex(url: url)
        var cafe = pin
        cafe.name = "Juniper Coffee Company"
        cafe.address = "104 East Cooper Parkway, Folly Beach, SC"
        let result = await db.storefront(for: cafe)
        #expect(result?.text == "Juniper, 104 E Cooper Pkwy, Folly Beach, SC, US")
        #expect(result?.latitude == 32.6502)
        cafe.location = .init(latitude: 32.651, longitude: -79.94)
        #expect(await db.storefront(for: cafe)?.text == nil)
        cafe.address = "104 E Cooper Pkwy, Folly Beach, SC"
        cafe.name = "Juniper"
        #expect(await db.storefront(for: cafe)?.text == "Juniper, 104 E Cooper Pkwy, Folly Beach, SC, US")
        cafe = pin
        cafe.name = "Old Timers"
        cafe.address = "106 E Cooper Ave, Folly Beach, SC"
        #expect(await db.storefront(for: cafe)?.text == "Old Timer's Cafe, 106 E Cooper Ave, Folly Beach, SC, US")
    }

    @Test func fallbackKeepsStreetNumberDirectionUnitAndLocality() async throws {
        let url = try fixture(extra: """
            INSERT INTO branches VALUES
            ('Juniper','103 E Cooper Pkwy Unit A','Folly Beach','SC','US',32.65,-79.94);
            """)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = CafeBranchIndex(url: url)
        var cafe = pin
        cafe.name = "Juniper Coffee Company"
        let expected = "Juniper, 103 E Cooper Pkwy Unit A, Folly Beach, SC, US"
        cafe.address = "103 East Cooper Parkway, Folly Beach, SC"
        #expect(await db.storefront(for: cafe)?.text == expected)
        cafe.address = "103 East Cooper Parkway Suite A, Folly Beach, SC"
        #expect(await db.storefront(for: cafe)?.text == expected)
        for address in ["103 West Cooper Parkway, Folly Beach, SC", "103 Cooper Parkway, Folly Beach, SC",
                        "105 East Cooper Parkway, Folly Beach, SC", "103 E Cooper Parkway #B, Folly Beach, SC",
                        "103 E Cooper Parkway, Folly Beach", "103 E Cooper Parkway, Another City, SC",
                        "103 E Cooper Parkway, Folly Beach, NC"] {
            cafe.address = address
            #expect(await db.storefront(for: cafe)?.text == nil)
        }
    }

    @Test func exactWinsButDuplicatesAndConflictingSuitesStayUnresolved() async throws {
        let url = try fixture(extra: """
            INSERT INTO branches VALUES
            ('Coastal Morning Coffee Company','103 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94),
            ('Juniper','103 E Cooper Ave Unit A','Folly Beach','SC','US',32.65,-79.94),
            ('Juniper','103 E Cooper Ave Unit B','Folly Beach','SC','US',32.651,-79.94),
            ('Harbor','103 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94),
            ('Harbor','103 E Cooper Ave','Folly Beach','SC','US',32.6501,-79.94),
            ('Northstar','103 E Cooper Ave Unit A','Folly Beach','SC','US',32.65,-79.94),
            ('Northstar Coffee Company','103 E Cooper Ave Unit B','Folly Beach','SC','US',32.65,-79.94),
            ('Coffee House','103 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94),
            ('Clear Sky','103 E Cooper Ave','Folly Beach','SC','CA',32.65,-79.94);
            """)
        defer { try? FileManager.default.removeItem(at: url) }
        let db = CafeBranchIndex(url: url)
        var cafe = pin
        #expect(await db.storefront(for: cafe)?.text == "Coastal Morning Cafe, 103 E Cooper Ave, Folly Beach, SC, US")
        for name in ["Harbor", "Harbor Coffee Company", "Juniper Coffee Company", "Northstar", "Coffee Shop", "Clear Sky"] {
            cafe.name = name
            #expect(await db.storefront(for: cafe)?.text == nil)
        }
    }

    @Test func addressConflictsAmbiguityAndPrivatePinsFailClosed() async throws {
        let url = try fixture()
        defer { try? FileManager.default.removeItem(at: url) }
        let db = CafeBranchIndex(url: url)
        for address in ["", "103 Main St, Folly Beach", "103 E Cooper Avenue, Folly Beach, MA",
                        "103 E Cooper Ave #4, Folly Beach", "103 E Cooper Ave, Another Town"] {
            var cafe = pin
            cafe.address = address
            #expect(await db.storefront(for: cafe)?.text == nil)
        }
        var other = pin
        other.appleMapsPlaceID = nil
        #expect(await db.storefront(for: other)?.text == nil)
        other.remoteCafeId = UUID()
        #expect(await db.storefront(for: other)?.text == nil)
        other.appleMapsPlaceID = "   "
        #expect(await db.storefront(for: other)?.text == nil)
        other = pin
        other.location = .init(latitude: .nan, longitude: -79.94)
        #expect(await db.storefront(for: other)?.text == nil)
        other = pin
        other.name = "Coastal Evening"
        #expect(await db.storefront(for: other)?.text == nil)
        other = pin
        other.location = .init(latitude: 32.68, longitude: -79.94)
        #expect(await db.storefront(for: other)?.text == nil)
        let duplicate = try fixture(extra: """
            INSERT INTO branches VALUES
            ('Coastal Morning Coffee','103 E Cooper Ave','Folly Beach','SC','US',32.65,-79.94);
            """)
        defer { try? FileManager.default.removeItem(at: duplicate) }
        #expect(await CafeBranchIndex(url: duplicate).storefront(for: pin)?.text == nil)
        #expect(await CafeBranchIndex(url: nil).storefront(for: pin)?.text == nil)
    }
}
#endif
