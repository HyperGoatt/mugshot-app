import Foundation

/// A single ID is a preview candidate only. The caller owns the public query
/// and must keep the result scoped to the detail that requested it.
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

    private var flights: [String: Flight] = [:]
    var pendingCount: Int { flights.values.reduce(0) { $0 + $1.waiters.count } }

    func match(_ query: String) async throws -> String? {
        try Task.checkCancellation()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let credentials, !text.isEmpty, text.utf8.count <= 1024,
              text.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let waiter = UUID()
        let value: String? = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if flights[text] != nil {
                    flights[text]?.waiters[waiter] = continuation
                    return
                }
                let task = Task { [transport] in
                    do {
                        try Task.checkCancellation()
                        let request = try Self.request(text, credentials)
                        let (data, status) = try await transport(request)
                        let id = try Self.candidate(data, status: status)
                        finish(text, token: waiter, result: .success(id))
                    } catch {
                        finish(text, token: waiter, result: .failure(error))
                    }
                }
                flights[text] = Flight(token: waiter, task: task, waiters: [waiter: continuation])
            }
        } onCancel: {
            Task { await self.cancel(text, waiter: waiter) }
        }
        try Task.checkCancellation()
        return value
    }

    private func cancel(_ text: String, waiter: UUID) {
        guard let continuation = flights[text]?.waiters.removeValue(forKey: waiter) else { return }
        if flights[text]?.waiters.isEmpty == true {
            flights.removeValue(forKey: text)?.task.cancel()
        }
        continuation.resume(throwing: CancellationError())
    }

    private func finish(_ text: String, token: UUID, result: Result<String?, Error>) {
        // A cancelled network task can finish after a new lookup for the same text.
        guard flights[text]?.token == token, let flight = flights.removeValue(forKey: text) else { return }
        for waiter in flight.waiters.values { waiter.resume(with: result) }
    }

    private static func request(_ text: String, _ credentials: (bundle: String, key: String)) throws -> URLRequest {
        let url = URL(string: "https://places.googleapis.com/v1/places:searchText")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("places.id,nextPageToken", forHTTPHeaderField: "X-Goog-FieldMask")
        request.setValue(credentials.bundle, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        request.setValue(credentials.key, forHTTPHeaderField: "X-Goog-Api-Key")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["textQuery": text, "pageSize": 2])
        return request
    }

    private static func candidate(_ data: Data, status: Int) throws -> String? {
        guard status == 200 else { throw URLError(.badServerResponse) }
        guard data.count <= 64 * 1024,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(object.keys).isSubset(of: ["places", "nextPageToken"]) else {
            throw URLError(.cannotParseResponse)
        }
        guard object["nextPageToken"] == nil, let places = object["places"] else { return nil }
        guard let results = places as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
        guard results.count == 1 else { return nil }
        guard results[0].count == 1, let raw = results[0]["id"] as? String,
              let id = CafePlaceTarget.placeID(raw) else { throw URLError(.cannotParseResponse) }
        return id
    }
    #else
    private init() {}
    func match(_ query: String) async throws -> String? { nil }
    #endif
}
