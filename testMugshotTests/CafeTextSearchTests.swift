#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct CafeTextSearchTests {
    private static let query = "Paper Cup, 12 Example St, Portland OR"

    private static let branch = CafeStorefront(name: "Paper Cup", street: "12 Example St",
                                                city: "Portland", region: "OR", country: "US",
                                                latitude: 45.5, longitude: -122.6)

    @Test func eitherMissingCorroborationBlocksThePrimaryEvenWhenOtherIDsAgree() async throws {
        for missing in ["locationRestriction", "locationBias"] {
            let service = CafeTextSearch(testKey: UUID().uuidString) { request in
                let data = try #require(request.httpBody)
                let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                if fields[missing] != nil {
                    return (Data(#"{"places":[{"id":"other"}]}"#.utf8), 200)
                }
                return (Data(#"{"places":[{"id":"primary"}]}"#.utf8), 200)
            }
            let result = try await service.match(Self.branch)
            #expect(result == nil)
        }
    }

    private actor Calls {
        private(set) var kinds: [String] = []
        func record(_ kind: String) { kinds.append(kind) }
    }

    @Test func onlyTheNarrowSearchContractIsSent() async throws {
        let calls = Calls()
        let credential = UUID().uuidString
        let service = CafeTextSearch(testKey: credential) { request in
            #expect(request.url?.absoluteString == "https://places.googleapis.com/v1/places:searchText")
            #expect(request.httpMethod == "POST")
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
            #expect(request.value(forHTTPHeaderField: "X-Goog-FieldMask") == "places.id,nextPageToken")
            #expect(request.value(forHTTPHeaderField: "X-Ios-Bundle-Identifier") == "co.mugshot.app.dev")
            #expect(request.value(forHTTPHeaderField: "X-Goog-Api-Key") == credential)
            #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
            #expect(request.timeoutInterval <= 10)
            let data = try #require(request.httpBody)
            let object = try JSONSerialization.jsonObject(with: data)
            let fields = try #require(object as? [String: Any])
            let query = try #require(fields["textQuery"] as? String)
            await calls.record(query)
            if query == Self.query {
                #expect(Set(fields.keys) == ["textQuery", "pageSize"])
                #expect(fields["pageSize"] as? Int == 2)
                return (Data(#"{"places":[{"id":"example_ID-1"}]}"#.utf8), 200)
            }
            #expect(fields["pageSize"] as? Int == 20)
            #expect(fields["regionCode"] as? String == "US")
            if query == "cafes" {
                #expect(Set(fields.keys) == ["textQuery", "pageSize", "regionCode", "locationRestriction"])
                let box = try #require(fields["locationRestriction"] as? [String: [String: [String: Double]]])
                let dy = 75.0 / 111_320.0, dx = dy / cos(45.5 * .pi / 180)
                #expect(box == ["rectangle": [
                    "low": ["latitude": 45.5 - dy, "longitude": -122.6 - dx],
                    "high": ["latitude": 45.5 + dy, "longitude": -122.6 + dx]
                ]])
            } else {
                #expect(query == "Paper Cup, Portland, OR")
                #expect(Set(fields.keys) == ["textQuery", "pageSize", "regionCode", "locationBias"])
                let bias = try #require(fields["locationBias"] as? [String: [String: Any]])
                #expect(bias["circle"]?["center"] as? [String: Double] == ["latitude": 45.5, "longitude": -122.6])
                #expect(bias["circle"]?["radius"] as? Double == 200)
            }
            let page = #"{"places":[{"id":"other"},{"id":"example_ID-1"}],"nextPageToken":"more"}"#
            return (Data(page.utf8), 200)
        }
        let result = try await service.match(Self.branch, primaryQuery: "  \(Self.query)  ")
        #expect(result == "example_ID-1")
        let sent = await calls.kinds
        #expect(sent.first == Self.query)
        #expect(sent.sorted() == [Self.query, "Paper Cup, Portland, OR", "cafes"].sorted())
    }

    @Test func partialDuplicateOrAmbiguousResultsAreNeverSelected() async throws {
        for body in [
            #"{}"#,
            #"{"places":[]}"#,
            #"{"places":[{"id":"first"},{"id":"second"}]}"#,
            #"{"places":[{"id":"same"},{"id":"same"}]}"#,
            #"{"places":[{"id":"first"}],"nextPageToken":"more"}"#
        ] {
            let service = CafeTextSearch(testKey: UUID().uuidString) { request in
                let data = try #require(request.httpBody)
                let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect(fields["textQuery"] as? String == Self.branch.text)
                #expect(fields["pageSize"] as? Int == 2)
                return (Data(body.utf8), 200)
            }
            let result = try await service.match(Self.branch)
            #expect(result == nil)
        }
    }

    @Test func malformedResponsesAndHTTPFailuresAreNotMatches() async {
        for (body, status) in [
            ("<html>", 200),
            (#"{"places":[{"id":"places/invalid"}]}"#, 200),
            (#"{"places":[{}]}"#, 200),
            (#"{"error":{},"places":[{"id":"unexpected"}]}"#, 200),
            (#"{"places":[{"id":"other"}]}"#, 302),
            (#"{"places":[{"id":"other"}]}"#, 429)
        ] {
            let service = CafeTextSearch(testKey: UUID().uuidString) { _ in (Data(body.utf8), status) }
            await #expect(throws: URLError.self) { try await service.match(Self.branch) }
        }
    }

    @Test func malformedOrUnavailableSupportIsNeverEnough() async {
        for (body, status) in [
            (#"{"places":[{"id":"primary"},{"id":"bad id"}]}"#, 200),
            (#"{"places":[{"id":"primary"},{"id":"primary"}]}"#, 200),
            (#"{"places":[{"id":"primary","displayName":"extra"}]}"#, 200),
            (#"{"places":[{"id":"primary"}],"nextPageToken":true}"#, 200),
            (#"{"places":[{"id":"primary"}]}"#, 503)
        ] {
            let service = CafeTextSearch(testKey: UUID().uuidString) { request in
                let data = try #require(request.httpBody)
                let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                if fields["locationBias"] != nil { return (Data(body.utf8), status) }
                return (Data(#"{"places":[{"id":"primary"}]}"#.utf8), 200)
            }
            await #expect(throws: URLError.self) { try await service.match(Self.branch) }
        }
    }

    @Test func invalidInputNeverLeavesDevice() async throws {
        let service = CafeTextSearch(testKey: UUID().uuidString) { _ in
            Issue.record("Unexpected request")
            throw URLError(.badURL)
        }
        for (lat, lon) in [(Double.nan, 0.0), (0.0, Double.infinity), (89.9999, 0.0), (0.0, 179.9999)] {
            let bad = CafeStorefront(name: "Paper Cup", street: "12 Example St", city: "Portland",
                                     region: "OR", country: "US", latitude: lat, longitude: lon)
            #expect(try await service.match(bad) == nil)
        }
        for text in ["  \n", "cafe\u{0000}street", String(repeating: "a", count: 1025)] {
            let result = try await service.match(Self.branch, primaryQuery: text)
            #expect(result == nil)
        }
    }

    @Test func concurrentCallersShareThreeRequestsAndCancelIndependently() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { try await gate.load($0) }
        let first = Task { try await service.match(Self.branch) }
        let second = Task { try await service.match(Self.branch) }
        try await waitUntil { await service.pendingCount == 2 }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        await gate.release(0)
        let result = try await second.value
        #expect(result == "result0")
        #expect(await gate.started == 1)
        #expect(await gate.checks == 2)
        #expect(await gate.cancelled == 0)
        #expect(await service.pendingCount == 0)
    }

    @Test func lastCancellationStopsTransportAndNextLookupStartsFresh() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { try await gate.load($0) }
        let first = Task { try await service.match(Self.branch) }
        try await waitUntil { await gate.started == 1 }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        let replacement = Task { try await service.match(Self.branch) }
        try await waitUntil { await gate.started == 2 }
        try await waitUntil { await gate.cancelled == 1 }
        await gate.release(1)
        let result = try await replacement.value
        #expect(result == "result1")
    }

    @Test func dismissingDuringVerificationCancelsBothChecksAndAllowsRetry() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { try await gate.load($0, pauseChecks: true) }
        await gate.release(0)
        let first = Task { try await service.match(Self.branch) }
        try await waitUntil { await gate.checks == 2 }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        try await waitUntil { await gate.cancelled == 2 }
        #expect(await service.pendingCount == 0)
        await gate.release(1)
        await gate.release(-1)
        #expect(try await service.match(Self.branch) == "result1")
        #expect(await gate.checks == 4)
    }

    @Test func sameTextDifferentPointsMayFinishOutOfOrderAndNoResultIsCached() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { try await gate.load($0) }
        let first = Task { try await service.match(Self.branch) }
        try await waitUntil { await gate.started == 1 }
        let otherPoint = CafeStorefront(name: "Paper Cup", street: "12 Example St", city: "Portland",
                                        region: "OR", country: "US", latitude: 45.501, longitude: -122.6)
        let other = Task { try await service.match(otherPoint) }
        try await waitUntil { await gate.started == 2 }
        await gate.release(1)
        let secondResult = try await other.value
        #expect(secondResult == "result1")
        await gate.release(0)
        let firstResult = try await first.value
        #expect(firstResult == "result0")
        await gate.release(2)
        let fresh = try await service.match(Self.branch)
        #expect(fresh == "result2")
    }

    @Test func failureAllowsRetry() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { try await gate.load($0, failFirst: true) }
        await gate.release(0)
        await gate.release(1)
        await #expect(throws: URLError.self) { try await service.match(Self.branch) }
        let fresh = try await service.match(Self.branch)
        #expect(fresh == "result1")
    }

    private func waitUntil(_ ready: () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !(await ready()) {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private actor Gate {
        private(set) var started = 0
        private(set) var checks = 0
        private(set) var cancelled = 0
        private var released: Set<Int> = []

        func release(_ index: Int) { released.insert(index) }

        func load(_ request: URLRequest, failFirst: Bool = false, pauseChecks: Bool = false) async throws -> (Data, Int) {
            let data = try #require(request.httpBody)
            let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if fields["pageSize"] as? Int == 20 {
                checks += 1
                if pauseChecks { try await waitForRelease(-1) }
                return (Data(#"{"places":[{"id":"result0"},{"id":"result1"},{"id":"result2"}]}"#.utf8), 200)
            }
            let index = started
            started += 1
            try await waitForRelease(index)
            if failFirst && index == 0 { throw URLError(.notConnectedToInternet) }
            return (Data(#"{"places":[{"id":"result\#(index)"}]}"#.utf8), 200)
        }

        private func waitForRelease(_ index: Int) async throws {
            let deadline = ContinuousClock.now + .seconds(4)
            do {
                while !released.contains(index) {
                    guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
                    try await Task.sleep(for: .milliseconds(1))
                }
            } catch is CancellationError {
                cancelled += 1
                throw CancellationError()
            }
        }
    }
}
#endif
