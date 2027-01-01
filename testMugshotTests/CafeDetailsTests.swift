import CoreLocation
import Foundation
import Testing
@testable import testMugshot

struct CafeDetailsTests {
    private let point = CLLocationCoordinate2D(latitude: 45.52, longitude: -122.67)
    private var cafe: Cafe {
        Cafe(name: "Fir & Fern", location: point, address: "10 Oak St, Portland, OR",
             appleMapsPlaceID: "apple-storefront", discoveryNote: "Private journal text")
    }

    @Test func matchingRequiresTheSameStorefront() throws {
        let target = try #require(CafePlaceTarget(cafe: cafe))
        #expect(target.matches(name: "Fir and Fern", address: "10 Oak Street", coordinate: point, id: "googleID"))
        #expect(!target.matches(name: "Other Coffee", address: "10 Oak Street", coordinate: point, id: "googleID"))
        #expect(!target.matches(name: "Fir & Fern", address: "14 Oak Street", coordinate: point, id: "googleID"))
        #expect(!target.matches(name: "Fir & Fern", address: "10 Oak Street", coordinate: .init(latitude: 45.53, longitude: -122.67), id: "googleID"))
        #expect(!target.matches(name: nil, address: "10 Oak Street", coordinate: point, id: "googleID"))
        #expect(!target.matches(name: "Fir & Fern", address: "10 Oak Street", coordinate: kCLLocationCoordinate2DInvalid, id: "googleID"))
    }

    @Test func sameNumberDoesNotEstablishAStreetOrSuiteMatch() throws {
        var selected = cafe
        selected.address = "10 Oak St, Suite 33, Portland, OR"
        let target = try #require(CafePlaceTarget(cafe: selected))
        for address in ["10 Pine Street, Suite 33", "10 Oak Street, Ste 34", "10 Oak Street"] {
            #expect(!target.matches(name: cafe.name, address: address, coordinate: point, id: "googleID"))
        }
        selected.address = "10 Oak Street #33, Portland"
        #expect(target.matches(name: cafe.name, address: selected.address, coordinate: point, id: "googleID"))
        let reformatted = try #require(CafePlaceTarget(cafe: selected))
        #expect(target.sameListing(as: reformatted))
    }

    @Test func privatePinsAndInvalidCoordinatesStayNative() {
        var pin = cafe
        pin.appleMapsPlaceID = nil
        pin.mapItemURL = "https://unrelated.example"
        #expect(CafePlaceTarget(cafe: pin) == nil)
        pin.appleMapsPlaceID = "public"
        for coordinate in [nil, kCLLocationCoordinate2DInvalid, CLLocationCoordinate2D(latitude: 0, longitude: 0)] {
            pin.location = coordinate
            #expect(CafePlaceTarget(cafe: pin) == nil)
        }
    }

    @Test func mapsLinkKeepsPrivateFieldsOutAndEscapesTheName() throws {
        let target = try #require(CafePlaceTarget(cafe: cafe))
        let url = try #require(target.listingURL(verifiedID: "verified"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(url.host == "www.google.com")
        #expect(items.first { $0.name == "query" }?.value == "Fir & Fern, 10 Oak St, Portland, OR")
        #expect(items.first { $0.name == "query_place_id" }?.value == "verified")
        #expect(!url.absoluteString.contains("Private"))
        #expect(!url.absoluteString.contains("apple-storefront"))
    }

    @Test func stableRequestDoesNotChangeForSocialUpdates() {
        var changed = cafe
        let initial = CafePlaceTarget(cafe: changed)
        changed.isFavorite.toggle()
        changed.discoveryNote = "Updated private note"
        changed.remoteCafeId = UUID()
        #expect(CafePlaceTarget(cafe: changed) == initial)
        changed.location?.latitude += 0.01
        #expect(CafePlaceTarget(cafe: changed) != initial)
    }

    @Test func catalogPlaceIDRoundTripsWithoutChangingAppleIdentity() throws {
        let id = UUID()
        let json = """
        {"id":"\(id)","name":"Fir & Fern","address":"10 Oak St, Portland, OR",
         "latitude":45.52,"longitude":-122.67,"google_place_id":"verified"}
        """
        let summary = try JSONDecoder().decode(SupabaseCafeSummary.self, from: Data(json.utf8))
        let decoded = try JSONDecoder().decode(Cafe.self, from: JSONEncoder().encode(summary.localCafe()))
        let target = try #require(CafePlaceTarget(cafe: decoded))
        #expect(target.googleID == "verified")
        #expect(target.matches(name: nil, address: nil, coordinate: point, id: "verified"))
        #expect(!target.matches(name: target.name, address: target.address, coordinate: point, id: "another"))
        var legacy = decoded
        legacy.googlePlaceID = nil
        #expect(CafeIdentity.key(for: legacy) == CafeIdentity.key(for: decoded))
        let restored = try JSONDecoder().decode(Cafe.self, from: JSONEncoder().encode(legacy))
        #expect(restored.googlePlaceID == nil)
        #expect(CafePlaceTarget(cafe: restored) == nil)
    }

    @Test func expansionPreservesReaderPositionOnce() {
        var layout = CafePlaceLayout()
        #expect(layout.expand(preview: 600, pageOffset: 140) == nil)
        layout.contentHeight = 280
        #expect(layout.height(preview: 600) == 280)
        layout.contentHeight = 642
        #expect(layout.height(preview: 600) == 642)
        #expect(!layout.offersExpansion(preview: 600))
        layout.contentHeight = 2000
        #expect(layout.height(preview: 600) == 600)
        layout.offset = 216
        #expect(layout.expand(preview: 600, pageOffset: 140) == 356)
        #expect(layout.height(preview: 600) == 2000)
        #expect(layout.expand(preview: 600, pageOffset: 140) == nil)
        #expect(CafePlacePhase.failed.verifiedID == nil)
        #expect(!CafePlacePhase.unmatched.needsCard)
        #expect(CafePlacePhase.verified("expected").needsCard)
    }

    @Test @MainActor func automaticTestsCannotStartBillableRequests() {
        #expect(!CafePlaces.enabled)
        #expect(CafePlaces.configuration.content.contains(.reviews()))
        #expect(CafePlaces.configuration.content.contains(.openNowStatus()))
        #expect(CafePlaces.configuration.content.contains(.media()))
        #expect(!CafePlaces.configuration.content.contains(.openingHours()))
    }
}
