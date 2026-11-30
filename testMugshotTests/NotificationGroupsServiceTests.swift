import Foundation
import Supabase
import Testing
@testable import testMugshot

@MainActor
@Suite(.serialized)
struct NotificationGroupsServiceTests {
    private let owner = UUID(uuidString: "00000000-0000-4000-8000-00000000a401")!

    @Test func unloadedChoicesNeverAssumeConsent() {
        let preferences = NotificationGroupsPreferences()
        #expect(!preferences.remindersEnabled)
        #expect(!preferences.friendActivityEnabled)
        #expect(!preferences.anyPushEnabled)
        #expect(preferences.revision == 0)
    }

    @Test func authenticatedReadPinsTheOwnerAndPreservesIndependentChoices() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let preferences = try await NotificationGroupsService(client: client, accountID: owner).fetch()
        #expect(preferences.remindersEnabled)
        #expect(!preferences.friendActivityEnabled)
        #expect(preferences.anyPushEnabled)
        #expect(preferences.revision == 8)
        let request = try #require(NotificationGroupsWireProtocol.requests.last {
            $0.url?.path.hasSuffix("get_notification_groups_v1") == true
        })
        #expect(request.value(forHTTPHeaderField: "x-mugshot-account-id") == owner.uuidString.lowercased())
    }

    @Test func targetedWriteNeverSendsTheUnchangedGroupOrGlobalMaster() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let requestID = UUID()
        let result = try await NotificationGroupsService(client: client, accountID: owner).set(
            group: .friendActivity, enabled: false, expectedRevision: 7,
            requestID: requestID, timezoneName: "America/New_York")
        #expect(result.remindersEnabled && result.anyPushEnabled)
        #expect(!result.friendActivityEnabled)
        let request = try #require(NotificationGroupsWireProtocol.requests.last {
            $0.url?.path.hasSuffix("set_notification_group_v1") == true
        })
        #expect(request.value(forHTTPHeaderField: "x-mugshot-account-id") == owner.uuidString.lowercased())
        let body = try #require(try JSONSerialization.jsonObject(with: Self.body(of: request)) as? [String: Any])
        #expect(Set(body.keys) == Set(["p_group", "p_enabled", "p_expected_revision", "p_request_id", "p_timezone_name"]))
        #expect(body["p_group"] as? String == "friend_activity")
        #expect(body["p_enabled"] as? Bool == false)
        #expect(body["p_expected_revision"] as? Int == 7)
        #expect((body["p_request_id"] as? String)?.lowercased() == requestID.uuidString.lowercased())
        #expect(body["p_timezone_name"] as? String == "America/New_York")
    }

    @Test func aDifferentSessionOwnerCannotReadOrWriteChoices() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let service = NotificationGroupsService(client: client, accountID: UUID())
        let before = NotificationGroupsWireProtocol.requests.count
        await #expect(throws: CancellationError.self) { _ = try await service.fetch() }
        await #expect(throws: CancellationError.self) {
            _ = try await service.set(group: .reminders, enabled: true, expectedRevision: 0,
                requestID: UUID(), timezoneName: "UTC")
        }
        #expect(NotificationGroupsWireProtocol.requests.count == before)
    }

    private func makeClient() async throws -> (SupabaseClient, URLSession) {
        NotificationGroupsWireProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NotificationGroupsWireProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = SupabaseClient(supabaseURL: URL(string: "https://notification-groups.invalid")!,
            supabaseKey: "synthetic-key", options: .init(
                auth: .init(storage: NotificationGroupsWireStorage(), autoRefreshToken: false,
                    emitLocalSessionAsInitialSession: true), global: .init(session: session)))
        _ = try await AuthService(client: client).signIn(email: "groups@example.invalid", password: "synthetic-password")
        return (client, session)
    }

    private static func body(of request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open(); defer { stream.close() }
        var result = Data(), bytes = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&bytes, maxLength: bytes.count)
            if count <= 0 { break }
            result.append(bytes, count: count)
        }
        return result
    }
}

private final class NotificationGroupsWireStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.lock(); defer { lock.unlock() }; values[key] = value }
    func retrieve(key: String) throws -> Data? { lock.lock(); defer { lock.unlock() }; return values[key] }
    func remove(key: String) throws { lock.lock(); defer { lock.unlock() }; values.removeValue(forKey: key) }
}

private final class NotificationGroupsWireProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var recorded: [URLRequest] = []
    static var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return recorded }
    static func reset() { lock.lock(); defer { lock.unlock() }; recorded = [] }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "notification-groups.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.recorded.append(request); Self.lock.unlock()
        let text: String
        if request.url!.path.contains("/auth/") {
            text = """
            {"access_token":"synthetic-token","refresh_token":"synthetic-refresh","token_type":"bearer","expires_in":3600,"expires_at":\(Date.now.timeIntervalSince1970 + 3600),"user":{"id":"00000000-0000-4000-8000-00000000a401","aud":"authenticated","role":"authenticated","email":"groups@example.invalid","app_metadata":{"provider":"email"},"user_metadata":{},"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z","identities":[]}}
            """
        } else {
            text = """
            {"reminders_enabled":true,"friend_activity_enabled":false,"any_push_enabled":true,"revision":8,"delivery_mode":"shadow"}
            """
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200,
            httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
