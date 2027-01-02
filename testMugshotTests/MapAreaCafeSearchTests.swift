import Foundation
import MapKit
import Testing
@testable import testMugshot

@MainActor
struct MapAreaCafeSearchTests {
    #if DEBUG
    @Test func debugAreaAcceptsOnlyOneValidCoordinatesAndSpanArgument() throws {
        let prefix = "--debug-cafe-area="
        let input = prefix + "32.655,-79.94,0.018"
        let result = try #require(DebugCafeArea.parse(["Mugshot", input]))
        #expect(result.center.latitude == 32.655)
        #expect(result.center.longitude == -79.94)
        #expect(result.span.latitudeDelta == 0.018)
        #expect(result.span.longitudeDelta == 0.018)
        #expect(DebugCafeArea.parse([input, input]) == nil)
        for bad in ["", "1,2", "1,,3", "1,2,3,4", "nan,1,1", "1,inf,1", "1,1,0",
                    "91,0,0.1", "0,181,0.1", "1,1,-1", "1,1,40", "1,1,nan"] {
            #expect(DebugCafeArea.parse([prefix + bad]) == nil)
        }
    }
    #endif

    private func request(_ latitude: Double = 32.65, refresh: Int = 0) -> MapAreaCafeSearch.Request {
        .init(region: MKCoordinateRegion(
            center: .init(latitude: latitude, longitude: -79.94),
            span: .init(latitudeDelta: 0.02, longitudeDelta: 0.02)
        ), refresh: refresh)
    }

    private func cafe(_ title: String, _ apple: String?, latitude: Double = 32.65) -> Cafe {
        Cafe(name: title, location: .init(latitude: latitude, longitude: -79.94),
             address: "3 Main St, Folly Beach, SC", appleMapsPlaceID: apple)
    }

    @Test func bothSourcesAreBoundedToTheViewportAndNewPinsUseMint() async throws {
        var requests: [MapAreaCafeSearch.Source] = []
        let service = MapAreaCafeSearch()
        let first = cafe("Coffee", "1")
        let second = cafe("Roasters", "2")
        let outside = cafe("Far away", "3", latitude: 35)
        let lookup: MapAreaCafeSearch.Lookup = { source, _ in
            requests.append(source)
            return source == .cafes ? [first, outside] : [first, second]
        }
        await service.search(request(), lookup: lookup)
        #expect(requests == [.cafes, .coffeeShops])
        #expect(service.status == .ready)
        #expect(service.cafes.map(\.id) == [first.id, second.id])
        let pin = MapPinPresentation.resolve(scope: .all, cafe: second, pinScore: nil, friendCount: 0)
        #expect(pin.ratingBand == .unrated)
        #expect(pin.ratingBand.color == .mugshotMint)
        await service.search(request(32.65001), lookup: lookup)
        #expect(requests.count == 2)
        await service.search(request(refresh: 1), lookup: lookup)
        #expect(requests.count == 4)
        await service.search(request(33, refresh: 1), lookup: lookup)
        #expect(requests.count == 6)
        #expect(service.status == .empty)
        #expect(service.cafes.isEmpty)
    }

    @Test func existingStateWinsWithoutHidingAnotherAppleBranch() {
        var personal = cafe("Coffee", nil)
        personal.isFavorite = true
        personal.remoteCafeId = UUID()
        let apple = cafe("Coffee", "1")
        let neighbor = cafe("Coffee", "2")
        let combined = MapAreaCafeSearch.merged([personal, apple, neighbor])
        #expect(combined.map(\.id) == [personal.id, neighbor.id])
        #expect(combined.first?.appleMapsPlaceID == "1")
        #expect(combined.first?.isFavorite == true)
        #expect(personal.appleMapsPlaceID == nil)
    }

    @Test func broadFallbackNeverRunsAWorldSearch() async {
        let service = MapAreaCafeSearch()
        await service.search(.init(region: MapInitialCameraPolicy.broadFallbackRegion, refresh: 0)) { _, _ in
            Issue.record("Unexpected world search")
            return []
        }
        #expect(service.status == .zoomIn)
    }

    @Test func oneSourceCanFailAndRetryDoesNotRemoveExistingPins() async {
        let service = MapAreaCafeSearch()
        let bean = cafe("Bean", "1")
        await service.search(request()) { source, _ in
            if source == .cafes { throw URLError(.timedOut) }
            return [bean]
        }
        #expect(service.status == .partial)
        #expect(service.cafes == [bean])
        await service.search(request(refresh: 1)) { _, _ in throw URLError(.timedOut) }
        #expect(service.status == .failed)
        #expect(service.cafes == [bean])
        await service.search(request(refresh: 2)) { _, _ in [bean] }
        #expect(service.status == .ready)
        #expect(service.cafes == [bean])
    }

    @Test func oldResponsesCannotOverwriteNewRegionOrRestoreClearedPins() async {
        let service = MapAreaCafeSearch()
        let old = cafe("Old", "1")
        let fresh = cafe("Fresh", "2", latitude: 33)
        await service.search(request()) { _, _ in
            await service.search(request(33)) { _, _ in [fresh] }
            return [old]
        }
        #expect(service.cafes == [fresh])
        await service.search(request()) { _, _ in
            service.clear()
            return [old]
        }
        #expect(service.status == .idle)
        #expect(service.cafes.isEmpty)
    }
}
