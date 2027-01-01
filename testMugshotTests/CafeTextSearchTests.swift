#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct CafeTextSearchTests {
    private static let query = "Paper Cup, 12 Example St, Portland OR"

    @Test func onlyTheNarrowSearchContractIsSent() async throws {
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
            #expect(Set(fields.keys) == ["textQuery", "pageSize"])
            #expect(fields["textQuery"] as? String == Self.query)
            #expect(fields["pageSize"] as? Int == 2)
            return (Data(#"{"places":[{"id":"example_ID-1"}]}"#.utf8), 200)
        }
        let result = try await service.match("  \(Self.query)  ")
        #expect(result == "example_ID-1")
    }

    @Test func partialDuplicateOrAmbiguousResultsAreNeverSelected() async throws {
        for body in [
            #"{}"#,
            #"{"places":[]}"#,
            #"{"places":[{"id":"first"},{"id":"second"}]}"#,
            #"{"places":[{"id":"same"},{"id":"same"}]}"#,
            #"{"places":[{"id":"first"}],"nextPageToken":"more"}"#
        ] {
            let service = CafeTextSearch(testKey: UUID().uuidString) { _ in (Data(body.utf8), 200) }
            let result = try await service.match(Self.query)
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
            await #expect(throws: URLError.self) { try await service.match(Self.query) }
        }
    }

    @Test func invalidInputNeverLeavesDevice() async throws {
        let service = CafeTextSearch(testKey: UUID().uuidString) { _ in
            Issue.record("Unexpected request")
            throw URLError(.badURL)
        }
        for text in ["  \n", "cafe\u{0000}street", String(repeating: "a", count: 1025)] {
            let result = try await service.match(text)
            #expect(result == nil)
        }
    }

    @Test func concurrentCallersShareOneRequestAndCancelIndependently() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { _ in try await gate.load() }
        let first = Task { try await service.match(Self.query) }
        let second = Task { try await service.match(Self.query) }
        try await waitUntil { await service.pendingCount == 2 }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        await gate.release(0)
        let result = try await second.value
        #expect(result == "result0")
        #expect(await gate.started == 1)
        #expect(await gate.cancelled == 0)
        #expect(await service.pendingCount == 0)
    }

    @Test func lastCancellationStopsTransportAndNextLookupStartsFresh() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { _ in try await gate.load() }
        let first = Task { try await service.match(Self.query) }
        try await waitUntil { await gate.started == 1 }
        first.cancel()
        await #expect(throws: CancellationError.self) { try await first.value }
        let replacement = Task { try await service.match(Self.query) }
        try await waitUntil { await gate.started == 2 }
        try await waitUntil { await gate.cancelled == 1 }
        await gate.release(1)
        let result = try await replacement.value
        #expect(result == "result1")
    }

    @Test func differentQueriesMayFinishOutOfOrderAndNoResultIsCached() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { _ in try await gate.load() }
        let first = Task { try await service.match(Self.query) }
        try await waitUntil { await gate.started == 1 }
        let other = Task { try await service.match("Paper Cup, 99 Example St, Portland OR") }
        try await waitUntil { await gate.started == 2 }
        await gate.release(1)
        let secondResult = try await other.value
        #expect(secondResult == "result1")
        await gate.release(0)
        let firstResult = try await first.value
        #expect(firstResult == "result0")
        await gate.release(2)
        let fresh = try await service.match(Self.query)
        #expect(fresh == "result2")
    }

    @Test func failureAllowsRetry() async throws {
        let gate = Gate()
        let service = CafeTextSearch(testKey: UUID().uuidString) { _ in try await gate.load(failFirst: true) }
        await gate.release(0)
        await gate.release(1)
        await #expect(throws: URLError.self) { try await service.match(Self.query) }
        let fresh = try await service.match(Self.query)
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
        private(set) var cancelled = 0
        private var released: Set<Int> = []

        func release(_ index: Int) { released.insert(index) }

        func load(failFirst: Bool = false) async throws -> (Data, Int) {
            let index = started
            started += 1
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
            if failFirst && index == 0 { throw URLError(.notConnectedToInternet) }
            return (Data(#"{"places":[{"id":"result\#(index)"}]}"#.utf8), 200)
        }
    }
}
#endif
