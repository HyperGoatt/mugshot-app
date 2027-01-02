import Foundation

#if DEBUG
/// The independent index supplies all fields, including the coordinates.
/// An Apple pin may select this record locally but cannot populate it.
struct CafeStorefront: Hashable, Sendable {
    let name: String
    let street: String
    let city: String
    let region: String
    let country: String
    let latitude: Double
    let longitude: Double

    var text: String { [name, street, city, region, country].joined(separator: ", ") }
    var nameQuery: String { [name, city, region].joined(separator: ", ") }

    // A 150 m square, with no wrapping at the poles or antimeridian.
    fileprivate var deltaLatitude: Double { 75 / 111_320.0 }
    fileprivate var deltaLongitude: Double { deltaLatitude / cos(latitude * .pi / 180) }

    var isValid: Bool {
        country == "US" && region.utf8.count == 2 && region.utf8.allSatisfy { (65...90).contains($0) }
            && street.first?.isNumber == true && text.utf8.count <= 1024
            && [name, street, city].allSatisfy {
                !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    && $0.rangeOfCharacter(from: .controlCharacters) == nil
            }
            && abs(latitude) + deltaLatitude < 90 && abs(longitude) + deltaLongitude < 180
    }
}
#endif

/// A corroborated ID remains a preview scoped to the requesting detail.
actor CafeTextSearch {
    static let shared = CafeTextSearch()

    nonisolated static var isConfigured: Bool {
        #if DEBUG
        configuration != nil
        #else
        false
        #endif
    }

    #if DEBUG
    private static let developmentID = "co.mugshot.app.dev"
    private static var configuration: (bundle: String, key: String)? {
        let env = ProcessInfo.processInfo.environment
        guard !MugshotLaunchEnvironment.isUITesting,
              env["XCTestConfigurationFilePath"] == nil, env["XCODE_RUNNING_FOR_PREVIEWS"] != "1",
              let bundle = Bundle.main.bundleIdentifier, bundle == developmentID,
              let key = Bundle.main.object(forInfoDictionaryKey: "MUGSHOT_PLACES_SEARCH_KEY") as? String,
              key.hasPrefix("AIza"), key.utf8.count == 39,
              key.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return (bundle, key)
    }

    private final class BlockRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config, delegate: BlockRedirects(), delegateQueue: nil)
    }()

    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
    private let transport: Transport
    private let credentials: (bundle: String, key: String)?

    private init() {
        credentials = Self.configuration
        transport = { request in
            let (data, response) = try await CafeTextSearch.session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.url == request.url else {
                throw URLError(.badServerResponse)
            }
            return (data, http.statusCode)
        }
    }

    init(testKey: String, transport: @escaping Transport) {
        credentials = (Self.developmentID, testKey)
        self.transport = transport
    }

    private struct Flight {
        let token: UUID
        let task: Task<Void, Never>
        var waiters: [UUID: CheckedContinuation<String?, Error>]
    }

    private struct Lookup: Hashable, Sendable {
        let storefront: CafeStorefront
        let text: String
    }

    private var flights: [Lookup: Flight] = [:]
    var pendingCount: Int { flights.values.reduce(0) { $0 + $1.waiters.count } }

    func match(_ storefront: CafeStorefront, primaryQuery: String? = nil) async throws -> String? {
        try Task.checkCancellation()
        let text = (primaryQuery ?? storefront.text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let credentials, storefront.isValid, !text.isEmpty, text.utf8.count <= 1024,
              text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let lookup = Lookup(storefront: storefront, text: text)
        let waiter = UUID()
        let value: String? = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if flights[lookup] != nil {
                    flights[lookup]?.waiters[waiter] = continuation
                    return
                }
                let task = Task { [transport] in
                    do {
                        try Task.checkCancellation()
                        let id = try await Self.verify(lookup, credentials, transport)
                        finish(lookup, token: waiter, result: .success(id))
                    } catch {
                        finish(lookup, token: waiter, result: .failure(error))
                    }
                }
                flights[lookup] = Flight(token: waiter, task: task, waiters: [waiter: continuation])
            }
        } onCancel: {
            Task { await self.cancel(lookup, waiter: waiter) }
        }
        try Task.checkCancellation()
        return value
    }

    private func cancel(_ lookup: Lookup, waiter: UUID) {
        guard let continuation = flights[lookup]?.waiters.removeValue(forKey: waiter) else { return }
        if flights[lookup]?.waiters.isEmpty == true {
            flights.removeValue(forKey: lookup)?.task.cancel()
        }
        continuation.resume(throwing: CancellationError())
    }

    private func finish(_ lookup: Lookup, token: UUID, result: Result<String?, Error>) {
        // A cancelled network task can finish after a new lookup for the same storefront.
        guard flights[lookup]?.token == token, let flight = flights.removeValue(forKey: lookup) else { return }
        for waiter in flight.waiters.values { waiter.resume(with: result) }
    }

    private typealias Credentials = (bundle: String, key: String)

    private static func verify(_ lookup: Lookup, _ credentials: Credentials,
                               _ transport: Transport) async throws -> String? {
        let primary = try await search(.address, lookup, credentials, transport)
        guard primary.count == 1, let id = primary.first else { return nil }

        // Only corroborate the original ID. Never choose a substitute from a
        // broader result set, follow a page token or call Nearby Search.
        try Task.checkCancellation()
        async let area = search(.area, lookup, credentials, transport)
        async let name = search(.name, lookup, credentials, transport)
        let (localIDs, namedIDs) = try await (area, name)
        try Task.checkCancellation()
        return localIDs.contains(id) && namedIDs.contains(id) ? id : nil
    }

    private enum Search: Sendable {
        case address, area, name

        var pageSize: Int { self == .address ? 2 : 20 }

        func body(_ lookup: Lookup) -> [String: Any] {
            let store = lookup.storefront
            switch self {
            case .address:
                return ["textQuery": lookup.text, "pageSize": pageSize]
            case .area:
                let dy = store.deltaLatitude, dx = store.deltaLongitude
                return ["textQuery": "cafes", "pageSize": pageSize, "regionCode": "US",
                        "locationRestriction": ["rectangle": [
                            "low": ["latitude": store.latitude - dy, "longitude": store.longitude - dx],
                            "high": ["latitude": store.latitude + dy, "longitude": store.longitude + dx]
                        ]]]
            case .name:
                let center = ["latitude": store.latitude, "longitude": store.longitude]
                let circle: [String: Any] = ["center": center, "radius": 200.0]
                return ["textQuery": store.nameQuery, "pageSize": pageSize, "regionCode": "US",
                        "locationBias": ["circle": circle]]
            }
        }
    }

    private static func search(_ kind: Search, _ lookup: Lookup, _ credentials: Credentials,
                               _ transport: Transport) async throws -> [String] {
        try Task.checkCancellation()
        let url = URL(string: "https://places.googleapis.com/v1/places:searchText")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("places.id,nextPageToken", forHTTPHeaderField: "X-Goog-FieldMask")
        request.setValue(credentials.bundle, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        request.setValue(credentials.key, forHTTPHeaderField: "X-Goog-Api-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: kind.body(lookup))
        let (data, status) = try await transport(request)
        try Task.checkCancellation()
        guard status == 200 else { throw URLError(.badServerResponse) }
        guard data.count <= 64 * 1024,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: ["places", "nextPageToken"]) else {
            throw URLError(.cannotParseResponse)
        }
        if let token = object["nextPageToken"] {
            guard let token = token as? String, !token.isEmpty else { throw URLError(.cannotParseResponse) }
            if kind == .address { return [] }
        }
        guard let places = object["places"] else { return [] }
        guard let results = places as? [[String: Any]], results.count <= kind.pageSize else {
            throw URLError(.cannotParseResponse)
        }
        if kind == .address && results.count != 1 { return [] }
        let ids = try results.map { result in
            guard result.count == 1, let raw = result["id"] as? String,
                  let id = CafePlaceTarget.placeID(raw) else { throw URLError(.cannotParseResponse) }
            return id
        }
        guard Set(ids).count == ids.count else { throw URLError(.cannotParseResponse) }
        return ids
    }
    #else
    private init() {}
    #endif
}
