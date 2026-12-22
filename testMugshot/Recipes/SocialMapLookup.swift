#if DEBUG
import Foundation
import MapKit

enum SocialMapLookup {
    /// Present names in post order while independent addresses arrive.
    /// A failed search is distinct from an empty result. The sheet can
    /// stop outstanding work as soon as it takes a snapshot for saving.
    @MainActor
    static func lookup(_ clues: [SocialCafe],
                       search: @escaping @MainActor @Sendable (String) async throws -> [SocialMapPlace],
                       receive: @MainActor (SocialCafe, [SocialMapPlace]?) -> Bool) async {
        await withTaskGroup(of: (Int, [SocialMapPlace]?).self) { group in
            var next = 0
            var active = 0
            while !Task.isCancelled {
                while next < clues.count && active < 3 {
                    let index = next
                    let clue = clues[index]
                    group.addTask {
                        guard !Task.isCancelled else { return (index, nil) }
                        return (index, try? await matches(for: clue, search: search))
                    }
                    next += 1
                    active += 1
                }
                guard let (index, hits) = await group.next() else { return }
                active -= 1
                guard !Task.isCancelled, receive(clues[index], hits) else { break }
            }
            group.cancelAll()
        }
    }

    /// If a city-only search found no plausible venue, try once with
    /// "Coffee". Keep a more specific neighborhood query as given.
    @MainActor
    static func matches(for clue: SocialCafe,
                        search: @MainActor (String) async throws -> [SocialMapPlace]) async throws -> [SocialMapPlace] {
        let results = try await search(clue.query)
        try Task.checkCancellation()
        guard clue.area.isEmpty, !clue.city.isEmpty,
              !clue.name.recipeContains(#"\b(?:coffee|cafe|roasters)\b"#) else { return results }
        var probe = clue
        probe.resolve(results)
        guard probe.choices.isEmpty else { return results }
        probe.name += " Coffee"
        return try await search(probe.query)
    }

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
