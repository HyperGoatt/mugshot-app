import Combine
import Foundation
import MapKit

/// Apple-only, in-memory discovery for All. No journal state, recommendation
/// ranking or provider matching is required to put a storefront on the map.
@MainActor
final class MapAreaCafeSearch: ObservableObject {
    enum Source: CaseIterable { case cafes, coffeeShops }
    enum Status { case idle, searching, zoomIn, empty, partial, failed, ready }
    typealias Lookup = @MainActor (Source, MKCoordinateRegion) async throws -> [Cafe]

    struct Request: Equatable {
        let region: MKCoordinateRegion
        let refresh: Int

        static func == (lhs: Request, rhs: Request) -> Bool {
            lhs.refresh == rhs.refresh &&
            lhs.region.center.latitude == rhs.region.center.latitude &&
            lhs.region.center.longitude == rhs.region.center.longitude &&
            lhs.region.span.latitudeDelta == rhs.region.span.latitudeDelta &&
            lhs.region.span.longitudeDelta == rhs.region.span.longitudeDelta
        }

        var canSearch: Bool {
            let span = region.span
            return CLLocationCoordinate2DIsValid(region.center)
                && span.latitudeDelta > 0 && span.latitudeDelta <= 1
                && span.longitudeDelta > 0 && span.longitudeDelta <= 2
        }

        func contains(_ cafe: Cafe) -> Bool {
            guard let point = cafe.location, CLLocationCoordinate2DIsValid(point) else { return false }
            let offset = abs(point.longitude - region.center.longitude)
            return abs(point.latitude - region.center.latitude) <= region.span.latitudeDelta / 2
                && min(offset, 360 - offset) <= region.span.longitudeDelta / 2
        }

        func covers(_ next: Request) -> Bool {
            let span = region.span
            return refresh == next.refresh
                && abs(region.center.latitude - next.region.center.latitude) < span.latitudeDelta * 0.12
                && abs(region.center.longitude - next.region.center.longitude) < span.longitudeDelta * 0.12
                && abs(span.latitudeDelta - next.region.span.latitudeDelta) < span.latitudeDelta * 0.15
                && abs(span.longitudeDelta - next.region.span.longitudeDelta) < span.longitudeDelta * 0.15
        }
    }

    @Published private(set) var cafes: [Cafe] = []
    @Published private(set) var status: Status = .idle
    private var completed: Request?
    private var generation = UUID()
    private var active: MKLocalSearch?
    private var nextAllowed = ContinuousClock.now

    func clear() {
        generation = UUID()
        active?.cancel()
        active = nil
        completed = nil
        if !cafes.isEmpty { cafes = [] }
        if status != .idle { status = .idle }
    }

    func search(_ request: Request, lookup: Lookup? = nil) async {
        guard !Task.isCancelled else { return }
        guard request.canSearch else {
            clear()
            status = .zoomIn
            return
        }
        if completed?.covers(request) == true { return }

        let token = UUID()
        generation = token
        active?.cancel()
        active = nil
        completed = nil
        status = .searching
        cafes = cafes.filter(request.contains)
        defer {
            if generation == token {
                active = nil
                if Task.isCancelled { status = .idle }
            }
        }

        // Wait for the camera to settle. Even continuous panning cannot
        // start a new pair of live requests more than once per three seconds.
        if lookup == nil {
            let deadline = max(ContinuousClock.now.advanced(by: .milliseconds(450)), nextAllowed)
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard generation == token, !Task.isCancelled else { return }
            nextAllowed = .now.advanced(by: .seconds(3))
        }

        var found: [Cafe] = []
        var failures = 0
        for source in Source.allCases {
            do {
                let rows = try await (lookup ?? fetch)(source, request.region)
                guard generation == token, !Task.isCancelled else { return }
                found += rows.filter(request.contains)
                if !found.isEmpty { cafes = Self.merged(found) }
            } catch {
                guard generation == token, !Task.isCancelled else { return }
                if (error as? MKError)?.code != .placemarkNotFound { failures += 1 }
            }
        }
        if failures == 0 {
            cafes = Self.merged(found)
            completed = request
            status = cafes.isEmpty ? .empty : .ready
        } else {
            status = found.isEmpty ? .failed : .partial
        }
    }

    private func fetch(_ source: Source, _ region: MKCoordinateRegion) async throws -> [Cafe] {
        let search: MKLocalSearch
        switch source {
        case .cafes:
            let request = MKLocalPointsOfInterestRequest(coordinateRegion: region)
            request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.cafe])
            search = MKLocalSearch(request: request)
        case .coffeeShops:
            // Coffee shops may be cataloged as bakeries or restaurants.
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = "coffee shop"
            request.resultTypes = [.pointOfInterest]
            request.region = region
            request.regionPriority = .required
            search = MKLocalSearch(request: request)
        }
        active = search
        let response = try await search.start()
        return response.mapItems.compactMap { item in
            guard item.placemark.location != nil, item.name?.remoteTrimmedNonEmpty != nil else { return nil }
            return DiscoveryPlaceCandidate(mapItem: item).cafe
        }
    }

    /// Earlier rows own their visit identity and scores. A public pin can
    /// fill in the Apple identifier on a display copy of the same storefront.
    static func merged(_ rows: [Cafe]) -> [Cafe] {
        var result: [Cafe] = []
        var ids: [UUID: Int] = [:]
        var apple: [String: Int] = [:]
        var names: [String: [Int]] = [:]
        for cafe in rows where cafe.location != nil {
            let provider = cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty
            let name = CafeIdentity.normalizedName(cafe.name)
            let index = ids[cafe.id] ?? cafe.remoteCafeId.flatMap { ids[$0] }
                ?? provider.flatMap { apple[$0] }
                ?? names[name]?.first { i in
                    let prior = result[i]
                    guard provider == nil || prior.appleMapsPlaceID?.remoteTrimmedNonEmpty == nil else { return false }
                    return CafeIdentity.shouldStitch(prior, cafe)
                }
            let i = index ?? result.count
            if index == nil {
                result.append(cafe)
                names[name, default: []].append(i)
            } else if result[i].appleMapsPlaceID?.remoteTrimmedNonEmpty == nil {
                result[i].appleMapsPlaceID = provider
            }
            ids[cafe.id] = i
            if let remote = cafe.remoteCafeId { ids[remote] = i }
            if let provider { apple[provider] = i }
        }
        return result
    }
}
