#if DEBUG
import Foundation
import MapKit

enum SocialMapLookup {
    /// Send only a place name and geographical clues. Never use the device
    /// position, media, creator, source link or the rest of the post as query.
    @MainActor
    static func search(_ clue: String) async throws -> [SocialMapPlace] {
        let query = clue.recipeTrim
        guard !query.isEmpty, query.count <= 250,
              !query.recipeContains(#"(?:https?:|www\.|@|[\r\n]|://)"#) else {
            throw RecipeImportError.missingDetails
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        // A coffee counter can share a Maps listing with its restaurant.
        // Require the exact venue name and leave these for manual review.
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.cafe, .bakery, .restaurant])
        let requestedName = String(query.prefix { $0 != "," }).recipeTrim
        let search = MKLocalSearch(request: request)
        let response: MKLocalSearch.Response
        do {
            response = try await withTaskCancellationHandler {
                try await search.start()
            } onCancel: {
                Task { @MainActor in search.cancel() }
            }
        } catch let error as MKError where error.code == .placemarkNotFound {
            return []
        }
        try Task.checkCancellation()
        var seen: Set<String> = []
        return response.mapItems.prefix(12).compactMap { item in
            guard let identifier = item.identifier?.rawValue, seen.insert(identifier).inserted,
                  let name = item.name, let address = item.placemark.title else { return nil }
            if item.pointOfInterestCategory == .restaurant,
               name.compare(requestedName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame { return nil }
            let coordinate = item.placemark.coordinate
            let place = SocialMapPlace(id: identifier, name: name, address: address,
                                       latitude: coordinate.latitude, longitude: coordinate.longitude,
                                       coffeeCategory: item.pointOfInterestCategory == .cafe)
            return place.valid ? place : nil
        }
    }
}
#endif
