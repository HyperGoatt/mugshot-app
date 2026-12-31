import Foundation
import MapKit
import Testing
@testable import testMugshot

@MainActor
struct SavedMapSelectionTests {
    private let owner = UUID()
    private let point = CLLocationCoordinate2D(latitude: 32.78, longitude: -79.93)

    @Test func resolvesOnlySelectedIDsInSavedOrderFromTheCurrentLibrary() throws {
        var first = Cafe(name: "First", location: point, discoveryNote: "Old note")
        let removed = Cafe(name: "Removed", location: point)
        var unmapped = Cafe(name: "Lost location", location: point)
        let last = Cafe(name: "Last", location: point)
        let selection = try #require(SavedMapSelection(
            cafes: [first, removed, unmapped, last], category: .all, ownerID: owner
        ))

        first.name = "Renamed"
        first.discoveryNote = nil
        first.location = .init(latitude: 32.8, longitude: -79.91)
        unmapped.location = nil
        let library = [last, unmapped, Cafe(name: "Unselected", location: point), first, last]
        let resolved = selection.resolve(in: library, ownerID: owner)
        #expect(resolved.map(\.id) == [first.id, last.id])
        #expect(resolved.first?.name == "Renamed")
        #expect(resolved.first?.location?.latitude == 32.8)
        #expect(resolved.first?.discoveryNote == nil)
    }

    @Test func rechecksEachSavedCategoryAfterEdits() throws {
        var cafe = Cafe(name: "Orchard", location: point, isFavorite: true, wantToTry: true)
        let favorites = try #require(SavedMapSelection(cafes: [cafe], category: .favorites, ownerID: owner))
        let planned = try #require(SavedMapSelection(cafes: [cafe], category: .wantToTry, ownerID: owner))
        cafe.isFavorite = false
        #expect(favorites.resolve(in: [cafe], ownerID: owner).isEmpty)
        #expect(planned.resolve(in: [cafe], ownerID: owner).map(\.id) == [cafe.id])
        cafe.wantToTry = false
        cafe.isFavorite = true
        #expect(planned.resolve(in: [cafe], ownerID: owner).isEmpty)
        #expect(favorites.resolve(in: [cafe], ownerID: owner).map(\.id) == [cafe.id])
    }

    @Test func accountChangesNeverResolveThePreviousOwnersSelection() throws {
        let library = [Cafe(name: "Harbor", location: point)]
        let personal = try #require(SavedMapSelection(cafes: library, category: .all, ownerID: owner))
        let guest = try #require(SavedMapSelection(cafes: library, category: .all, ownerID: nil))
        #expect(personal.resolve(in: library, ownerID: UUID()).isEmpty)
        #expect(personal.resolve(in: library, ownerID: nil).isEmpty)
        #expect(guest.resolve(in: library, ownerID: owner).isEmpty)
        #expect(guest.resolve(in: library, ownerID: nil).count == 1)
    }

    @Test func missingAndInvalidLocationsCannotOpenMapOrDistortItsBounds() throws {
        let unavailable = [
            Cafe(name: "No location"),
            Cafe(name: "Invalid latitude", location: .init(latitude: 91, longitude: -10)),
            Cafe(name: "Invalid longitude", location: .init(latitude: 10, longitude: -181)),
            Cafe(name: "Nonfinite", location: .init(latitude: .nan, longitude: 0))
        ]
        let coordinator = TabCoordinator(selectedTab: .saved)
        coordinator.showSavedCafesOnMap(cafes: unavailable, category: .all, ownerID: owner)
        #expect(coordinator.selectedTab == .saved)
        #expect(coordinator.savedMapSelection == nil)
        #expect(SavedMapSelection.region(for: unavailable) == nil)

        let cafe = Cafe(name: "Harbor", location: point)
        let mixed = unavailable + [cafe, cafe] + unavailable
        let selection = try #require(SavedMapSelection(cafes: mixed, category: .all, ownerID: owner))
        #expect(selection.cafeIDs == [cafe.id])
        #expect(selection.missingLocations == unavailable.count)
        let region = try #require(SavedMapSelection.region(for: mixed))
        #expect(abs(region.center.longitude - point.longitude) < 0.001)
        #expect(abs(region.center.latitude - point.latitude) < 0.001)
        #expect(region.span.latitudeDelta > 0)
        #expect(region.span.longitudeDelta > 0)
    }

    @Test func cafesAcrossTheAntimeridianFitInTheShortArc() throws {
        let east = Cafe(name: "East", location: .init(latitude: 10, longitude: 179.7))
        let west = Cafe(name: "West", location: .init(latitude: 11, longitude: -179.9))
        let region = try #require(SavedMapSelection.region(for: [west, east]))
        #expect(abs(region.center.longitude - 179.9) < 0.001)
        #expect(region.center.latitude == 10.5)
        #expect(region.span.longitudeDelta >= 0.4)
        #expect(region.span.longitudeDelta < 1)
        #expect(region.span.latitudeDelta >= 1)
    }

    @Test func clearingTheTemporarySelectionStaysOnMapAndLeavingMapDiscardsIt() {
        let coordinator = TabCoordinator(selectedTab: .saved)
        let cafe = Cafe(name: "Harbor", location: point)
        coordinator.showSavedCafesOnMap(cafes: [cafe], category: .all, ownerID: owner)
        #expect(coordinator.selectedTab == .map)
        #expect(coordinator.savedMapSelection?.cafeIDs == [cafe.id])
        coordinator.clearSavedMapSelection()
        #expect(coordinator.selectedTab == .map)
        #expect(coordinator.savedMapSelection == nil)

        coordinator.showSavedCafesOnMap(cafes: [cafe], category: .all, ownerID: owner)
        coordinator.selectedTab = .saved
        coordinator.selectedTab = .map
        #expect(coordinator.savedMapSelection == nil)
    }

    @Test func singleCafeAndSavedRoutesReplaceEachOther() {
        let coordinator = TabCoordinator()
        let cafe = Cafe(name: "Individual", location: point)
        let saved = Cafe(name: "Saved", location: point)
        coordinator.showCafeOnMap(cafe)
        coordinator.showSavedCafesOnMap(cafes: [saved], category: .all, ownerID: owner)
        #expect(coordinator.pendingMapCafe == nil)
        #expect(coordinator.savedMapSelection?.cafeIDs == [saved.id])
        coordinator.showCafeOnMap(cafe)
        #expect(coordinator.savedMapSelection == nil)
        #expect(coordinator.pendingMapCafe?.id == cafe.id)
        coordinator.clearMapRoutes()
        #expect(coordinator.pendingMapCafe == nil)
    }
}
