#if DEBUG
import Foundation
import Testing
@testable import testMugshot

@MainActor
struct CafePlacePilotTests {
    private let now = Date(timeIntervalSince1970: 4_000_000)
    private let apple = CafePilotLinks.digest("apple:branch")
    private let cafe = UUID()
    private var remote: String { CafePilotLinks.digest("cafe:" + cafe.uuidString.lowercased()) }

    @Test func snapshotExpiresAndRejectsFutureTimestamps() {
        for stamp in ["0", "4000001", "", "nan", "4000000bad"] {
            let links = CafePilotLinks("\(stamp),\(apple):shop", now: now)
            #expect(links.resolve(apple: "branch", remote: nil) == nil)
        }
    }

    @Test func mismatchedAppleIDsCannotFallBackToTheCatalog() {
        let links = CafePilotLinks("4000000,\(apple):shop,\(remote):elsewhere", now: now)
        #expect(links.resolve(apple: "branch", remote: nil) == "shop")
        #expect(links.resolve(apple: nil, remote: cafe) == "elsewhere")
        #expect(links.resolve(apple: "branch", remote: cafe) == nil)
        #expect(links.resolve(apple: "other", remote: cafe) == nil)
        #expect(links.resolve(apple: nil, remote: nil) == nil)
    }

    @Test func conflictingOrMalformedLinksAreNotShown() {
        for entries in ["\(apple):bad id", "\(apple)::shop", "\(apple):a,\(apple):b,\(apple):a"] {
            let links = CafePilotLinks("4000000,\(entries)", now: now)
            #expect(links.resolve(apple: "branch", remote: nil) == nil)
        }
    }

    @Test func searchRequiresDeliberateAndBoundedInput() {
        #expect(CafePlacePicker.query("  \n ") == nil)
        #expect(CafePlacePicker.query("ab") == nil)
        #expect(CafePlacePicker.query(String(repeating: "x", count: 161)) == nil)
        #expect(CafePlacePicker.query("  Coffee in town\n") == "Coffee in town")
    }
}
#endif
