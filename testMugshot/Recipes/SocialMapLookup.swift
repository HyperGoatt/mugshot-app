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
        if let tag = clue.tag {
            let direct = results.filter { $0.valid && tag.matches($0, for: clue) }
            guard direct.isEmpty, !tag.street.isEmpty, let alternate = tag.alternateName else { return direct }
            var local = clue
            local.name = alternate
            let listings = try await search(local.query)
            try Task.checkCancellation()
            return listings.filter { $0.valid && tag.matches($0, for: clue) }
        }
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
        return try await results(request, named: requestedName)
    }

    @MainActor
    private static func results(_ request: MKLocalSearch.Request, named requestedName: String) async throws -> [SocialMapPlace] {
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
            let place = SocialMapPlace(id: identifier, name: name.asciiCafe, address: address,
                                       latitude: coordinate.latitude, longitude: coordinate.longitude,
                                       coffeeCategory: item.pointOfInterestCategory == .cafe)
            return place.valid ? place : nil
        }
    }

    /// The caption name and an existing Maps result are the only inputs.
    /// Resolve at most three other completions serially, verifying the
    /// actual place again before showing it. No GPS or sign text is used.
    @MainActor
    static func otherBranches(for clue: SocialCafe) async -> [SocialMapPlace] {
        guard let anchor = clue.branchAnchor, !Task.isCancelled else { return [] }
        let completer = BranchCompleter()
        let suggestions = await completer.find(clue.name, around: anchor)
        var places: [SocialMapPlace] = []
        let matches = suggestions.prefix(12).filter {
            clue.isLocalBranch($0.title, address: $0.subtitle) &&
                !($0.title == anchor.name && $0.subtitle == anchor.address)
        }
        for suggestion in matches.prefix(3) {
            guard !Task.isCancelled else { return [] }
            let request = MKLocalSearch.Request(completion: suggestion)
            if let place = try? await results(request, named: suggestion.title).first,
               place.coffeeCategory, clue.isLocalBranch(place.name, address: place.address) {
                places.append(place)
            }
        }
        return places
    }

    @MainActor
    private final class BranchCompleter: NSObject, @MainActor MKLocalSearchCompleterDelegate {
        private let search = MKLocalSearchCompleter()
        private let updates = AsyncStream<[MKLocalSearchCompletion]>.makeStream(bufferingPolicy: .bufferingNewest(1))

        func find(_ name: String, around anchor: SocialMapPlace) async -> [MKLocalSearchCompletion] {
            search.delegate = self
            search.region = MKCoordinateRegion(center: .init(latitude: anchor.latitude, longitude: anchor.longitude),
                                               latitudinalMeters: 30_000, longitudinalMeters: 30_000)
            search.regionPriority = .required
            search.resultTypes = .pointOfInterest
            search.pointOfInterestFilter = MKPointOfInterestFilter(including: [.cafe, .bakery, .restaurant])
            let timeout = Task { [updates] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                updates.continuation.finish()
            }
            defer {
                timeout.cancel()
                search.delegate = nil
                search.cancel()
                updates.continuation.finish()
            }
            search.queryFragment = name
            for await choices in updates.stream { return choices }
            return []
        }

        func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
            updates.continuation.yield(completer.results)
        }

        func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
            updates.continuation.finish()
        }
    }
}
#endif
