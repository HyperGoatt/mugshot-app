#if DEBUG
import Foundation
import MapKit

enum SocialMapLookup {
    /// The full video can add more stops while the caption's first batch
    /// is in flight. Drain the new IDs once, including after an empty or
    /// failed lookup, without spinning on rows with no local matches.
    @MainActor
    static func lookupPending(current: @MainActor () -> [SocialCafe],
                              search: @escaping @MainActor @Sendable (String) async throws -> [SocialMapPlace],
                              receive: @MainActor (SocialCafe, [SocialMapPlace]?) -> Bool) async {
        struct Lookup: Hashable {
            let id: UUID
            let query: String
            let region: String?
        }
        var attempted = Set<Lookup>()
        var active = true
        while active && !Task.isCancelled && attempted.count < 24 {
            var batch = [SocialCafe]()
            for clue in current().prefix(24) where clue.awaitsLookup {
                if attempted.count == 24 { break }
                // A later frame may narrow a town locally without changing
                // the public query. The earlier result belongs to the old row.
                let key = Lookup(id: clue.id, query: clue.query, region: clue.tag?.regionCode)
                if attempted.insert(key).inserted { batch.append(clue) }
            }
            guard !batch.isEmpty else { break }
            await lookup(batch, search: search) { clue, results in
                active = receive(clue, results)
                return active
            }
        }
    }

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

    /// Try the published name first. Use at most two shorter trade names
    /// while retaining the geography and checking the original identity.
    @MainActor
    static func matches(for clue: SocialCafe,
                        search: @MainActor (String) async throws -> [SocialMapPlace]) async throws -> [SocialMapPlace] {
        // Older pending tickets and alternate names may predate the
        // field-level privacy check. Validate even an injected lookup.
        guard let terms = clue.directoryQuery else { throw RecipeImportError.missingDetails }
        func fetch(_ query: String) async throws -> [SocialMapPlace] {
            try Task.checkCancellation()
            let rows = try await search(query)
            try Task.checkCancellation()
            guard rows.count <= SocialMapPlace.directoryLimit else { throw URLError(.dataLengthExceedsMaximum) }
            return rows
        }
        let results = try await fetch(terms)
        if let tag = clue.tag {
            let direct = results.filter { $0.valid && tag.matches($0, for: clue) }
            guard direct.isEmpty, !tag.street.isEmpty else { return direct }
            let conflicts = results.filter { clue.canReviewDistrict(of: $0) }
            if !conflicts.isEmpty { return conflicts.count == 1 ? conflicts : [] }
            guard let alternate = tag.alternateName else { return [] }
            var local = clue
            local.name = alternate
            guard let alternateTerms = local.directoryQuery else { return [] }
            let listings = try await fetch(alternateTerms)
            return listings.filter { $0.valid && (tag.matches($0, for: clue) || clue.canReviewDistrict(of: $0)) }
        }
        let variants = clue.shorterCafeNames
        if !variants.isEmpty, !clue.city.isEmpty,
           !clue.area.isEmpty || clue.sheetTown.region != nil || variants.count > 1 {
            var rows = results
            for variant in variants {
                var probe = clue
                probe.resolve(rows)
                // Never shrink a list of plausible branches to manufacture a singleton.
                guard !probe.hasAddressToReview else { break }
                probe.name = variant
                probe.city = clue.directoryTown
                guard let query = probe.directoryQuery else { break }
                rows = try await fetch(query)
            }
            return rows
        }
        guard clue.area.isEmpty, !clue.city.isEmpty,
              !clue.name.recipeContains(#"\b(?:coffee|cafe|roasters)\b"#) else { return results }
        var probe = clue
        probe.resolve(results)
        // A same-name listing in a different known town cannot establish
        // a local match. Keep uncertain postal geography available for review.
        guard !probe.choices.contains(where: { $0.locality == nil || $0.hasLocality(clue.city) })
        else { return results }
        probe.name += " Coffee"
        guard let broader = probe.directoryQuery else { return [] }
        return try await fetch(broader).filter { $0.valid && $0.hasLocality(clue.city) }
    }

    /// Both an initial query and each fallback must still belong to the
    /// active review. A late response can outlive the account, row or query.
    @MainActor
    static func searchIfCurrent(_ query: String, current: @MainActor () -> Bool,
                                search: @MainActor (String) async throws -> [SocialMapPlace] = SocialMapLookup.search)
        async throws -> [SocialMapPlace] {
        guard !Task.isCancelled, current() else { throw CancellationError() }
        let places = try await search(query)
        guard !Task.isCancelled, current() else { throw CancellationError() }
        return places
    }

    /// Send only a place name and geographical clues. Never use the device
    /// position, media, creator, source link or the rest of the post as query.
    @MainActor
    static func search(_ clue: String) async throws -> [SocialMapPlace] {
        try await search(clue, includeHospitality: false)
    }

    @MainActor
    static func searchMixedUse(_ clue: String) async throws -> [SocialMapPlace] {
        try await search(clue, includeHospitality: true)
    }

    @MainActor
    private static func search(_ clue: String, includeHospitality: Bool) async throws -> [SocialMapPlace] {
        let query = clue.recipeTrim
        guard query.count <= 250, SocialCafeTag.safeDirectoryText(clue), !query.recipeContains(#"https?:"#) else {
            throw RecipeImportError.missingDetails
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        request.resultTypes = .pointOfInterest
        // A coffee counter can share a Maps listing with its restaurant.
        // Require the exact venue name and leave these for manual review.
        var categories: [MKPointOfInterestCategory] = [.cafe, .bakery, .restaurant]
        if includeHospitality { categories += [.nightlife, .hotel] }
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: categories)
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
        return try collect(response.mapItems) { item in
            guard let identifier = item.identifier?.rawValue, let name = item.name,
                  let address = item.placemark.title else { return nil }
            if let category = item.pointOfInterestCategory, [.restaurant, .nightlife, .hotel].contains(category),
               name.compare(requestedName, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame { return nil }
            let coordinate = item.placemark.coordinate
            return SocialMapPlace(id: identifier, name: name.asciiCafe, address: address,
                                  latitude: coordinate.latitude, longitude: coordinate.longitude,
                                  coffeeCategory: item.pointOfInterestCategory == .cafe,
                                  locality: SocialCafeTag.localityLabel(item.placemark.locality),
                                  district: SocialCafeTag.localityLabel(item.placemark.subLocality))
        }
    }

    /// A malformed row must not reserve an identifier, and an unseen
    /// branch could change a singleton into a tie. Fail oversized replies
    /// as unavailable so the reader can retry without choosing an address.
    static func collect<Row>(_ rows: [Row], place: (Row) -> SocialMapPlace?) throws -> [SocialMapPlace] {
        guard rows.count <= SocialMapPlace.directoryLimit else { throw URLError(.dataLengthExceedsMaximum) }
        // Drop identical rows here. The same ID can have different
        // addresses. Only the caller knows which one matches the tag.
        var places = [SocialMapPlace]()
        for row in rows {
            guard let value = place(row), value.valid, !places.contains(value) else { continue }
            places.append(value)
        }
        return places
    }

    /// The caption name and an existing Maps result are the only inputs.
    /// Resolve at most three other completions serially, verifying the
    /// actual place again before showing it. No GPS or sign text is used.
    @MainActor
    static func otherBranches(for clue: SocialCafe, current: @MainActor () -> Bool) async -> [SocialMapPlace] {
        guard let anchor = clue.branchAnchor, clue.directoryQuery != nil,
              !Task.isCancelled, current() else { return [] }
        let completer = BranchCompleter()
        let suggestions = await completer.find(clue.name, around: anchor)
        var places: [SocialMapPlace] = []
        let matches = suggestions.prefix(12).filter {
            clue.isLocalBranch($0.title, address: $0.subtitle) &&
                !($0.title == anchor.name && $0.subtitle == anchor.address)
        }
        for suggestion in matches.prefix(3) {
            guard !Task.isCancelled, current() else { return [] }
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
