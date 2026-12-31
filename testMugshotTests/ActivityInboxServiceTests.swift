import Foundation
import Supabase
import Testing
@testable import testMugshot

@MainActor
@Suite(.serialized)
struct ActivityInboxServiceTests {
    private let owner = UUID(uuidString: "00000000-0000-4000-8000-00000000a501")!

    @Test func postSharePinsTheSenderAndResolvesTheAuthorsVisibleDrinkWithoutExportingIt() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let service = ActivityService(client: client, legacySession: session,
            legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key"))
        let friend = UUID(uuidString: "00000000-0000-4000-8000-00000000a502")!
        let post = UUID(uuidString: "00000000-0000-4000-8000-00000000a503")!
        try await service.sendPost(post, from: owner, to: friend, note: "Next Saturday?")
        let call = try #require(ActivityInboxWire.requests.last)
        #expect(call.url?.path.hasSuffix("send_trusted_recommendation") == true)
        let body = try #require(try JSONSerialization.jsonObject(with: requestBody(call)) as? [String: String])
        #expect(body["p_target_kind"] == "visit")
        #expect(body["p_target_id"]?.lowercased() == post.uuidString.lowercased())
        #expect(body["p_recipient_id"]?.lowercased() == friend.uuidString.lowercased())
        #expect(body["p_note"] == "Next Saturday?")
        #expect(body.count == 4)
        let sent = try await service.sharedPosts(.init(account: owner, folder: .sent, offset: 0))
        let row = try #require(sent.first)
        #expect(row.visitID == post && row.peerUsername == "luis")
        #expect(row.drink == "Orange iced latte" && row.authorUsername == "maya")
        #expect(row.date != nil && row.note == "Next Saturday?")
        let received = try await service.sharedPosts(.init(account: owner, folder: .received, offset: 0))
        #expect(received.isEmpty) // A response scoped to Sent is never rendered as Received.
        let reads = ActivityInboxWire.requests.filter { $0.url?.path.hasSuffix("trusted_recommendations") == true }
        #expect(reads.count == 2)
        #expect(reads.first?.url?.query?.contains("sender_id=eq.") == true)
        #expect(reads.last?.url?.query?.contains("recipient_id=eq.") == true)
        #expect(reads.last?.url?.query?.contains("status=neq.dismissed") == true)
        for request in ActivityInboxWire.requests where request.url?.path.contains("/rest/") == true {
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-token")
            #expect(request.value(forHTTPHeaderField: "x-mugshot-account-id") == owner.uuidString.lowercased())
        }
    }

    @Test func legacyUpdatedRowCountIsNeverUsedAsTheRemainingBadge() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let remaining = try await ActivityService(client: client, legacySession: session, legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key")).markRead(eventID: UUID(), accountID: owner)
        #expect(remaining == 0) // Legacy mutation returns 1 updated row.
        let mutation = try #require(ActivityInboxWire.requests.last { $0.url?.path.hasSuffix("mark_activity_read_v1") == true })
        #expect(mutation.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic-token")
        #expect(ActivityInboxWire.requests.contains { $0.url?.path.hasSuffix("activity_unread_count_v1") == true })
    }

    @Test func mixedInboxReadPinsOwnerAndCarriesStablePaginationKey() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let service = ActivityService(client: client, legacySession: session, legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key"))
        let first = try await service.events(accountID: owner)
        let row = try #require(first.first)
        #expect(row.isReminder && row.actorUserID == nil)
        #expect(row.displayName == "Mugsy")
        #expect(row.reminder?.recipientID == owner)
        _ = try await service.events(accountID: owner, before: row)
        let request = try #require(ActivityInboxWire.requests.last { $0.url?.path.hasSuffix("list_activity_inbox_v1") == true })
        #expect(request.value(forHTTPHeaderField: "x-mugshot-account-id") == owner.uuidString.lowercased())
        let body = try #require(try JSONSerialization.jsonObject(with: requestBody(request)) as? [String: Any])
        #expect(body["p_before_inbox_key"] as? String == row.inboxKey)
    }

    @Test func readAllSendsExplicitNullAndDoesNotRecordAnOpen() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        #expect(try await ActivityService(client: client, legacySession: session, legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key")).markInboxRead(key: nil, accountID: owner) == 0)
        let request = try #require(ActivityInboxWire.requests.last { $0.url?.path.hasSuffix("mark_activity_inbox_read_v1") == true })
        let body = try #require(try JSONSerialization.jsonObject(with: requestBody(request)) as? [String: Any])
        #expect(body["p_inbox_key"] is NSNull)
        #expect(!ActivityInboxWire.requests.contains { $0.url?.path.contains("notification_open") == true })
    }

    @Test func missingInboxRPCFallsBackToSocialWithoutInventingReminders() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        ActivityInboxWire.missingInbox = true
        let events = try await ActivityService(client: client, legacySession: session, legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key")).events(accountID: owner)
        #expect(events.isEmpty)
        #expect(ActivityInboxWire.requests.contains { $0.url?.path.hasSuffix("list_activity_events_v1") == true })
    }

    @Test func resolverAndNearbyAcknowledgementAreOwnerBound() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let service = ActivityService(client: client, legacySession: session, legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key"))
        let entry = try #require(try await service.events(accountID: owner).first)
        let destination = try #require(try await service.resolveInboxReminder(key: entry.inboxKey, accountID: owner))
        #expect(destination.destination == .weekly(MugsyNotificationIntent.parseDate("2026-11-29T23:00:00Z")!))
        try await service.recordNearbyInboxReceipt(permitID: UUID(), deviceID: UUID(), accountID: owner)
        for r in ActivityInboxWire.requests.filter({ $0.url?.path.contains("/rpc/") == true }) {
            #expect(r.value(forHTTPHeaderField: "x-mugshot-account-id") == owner.uuidString.lowercased())
        }
    }

    @Test func differentOwnerCannotListReadResolveOrAcknowledge() async throws {
        let (client, session) = try await makeClient()
        defer { session.invalidateAndCancel() }
        let service = ActivityService(client: client, legacySession: session, legacyConfiguration: .init(url: URL(string: "https://activity-inbox.invalid")!, publishableKey: "synthetic-key")), other = UUID()
        await #expect(throws: ActivityServiceError.accountScopeChanged) {
            try await service.sendPost(UUID(), from: other, to: self.owner, note: "")
        }
        await #expect(throws: ActivityServiceError.accountScopeChanged) {
            _ = try await service.sharedPosts(.init(account: other, folder: .sent, offset: 0))
        }
        await #expect(throws: ActivityServiceError.accountScopeChanged) { _ = try await service.events(accountID: other) }
        await #expect(throws: ActivityServiceError.accountScopeChanged) { _ = try await service.markInboxRead(key: nil, accountID: other) }
        await #expect(throws: ActivityServiceError.accountScopeChanged) { _ = try await service.resolveInboxReminder(key: "weekly:fixture", accountID: other) }
        await #expect(throws: ActivityServiceError.accountScopeChanged) { try await service.recordNearbyInboxReceipt(permitID: UUID(), deviceID: UUID(), accountID: other) }
        #expect(!ActivityInboxWire.requests.contains { $0.url?.path.contains("/rpc/") == true })
    }

    @Test func decodingRejectsForgedSocialActorsAndMismatchedReminderKeys() throws {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let row = ActivityInboxWire.row
        #expect(throws: DecodingError.self) { _ = try decoder.decode(MugshotActivityEvent.self, from: Data(row.replacingOccurrences(of: "mugsy_reminder", with: "friend_post").utf8)) }
        #expect(throws: DecodingError.self) { _ = try decoder.decode(MugshotActivityEvent.self, from: Data(row.replacingOccurrences(of: "\"inbox_key\":\"weekly:fixture\",\"kind\"", with: "\"inbox_key\":\"wrong\",\"kind\"").utf8)) }
    }

    private func makeClient() async throws -> (SupabaseClient, URLSession) {
        ActivityInboxWire.reset()
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ActivityInboxWire.self]
        let session = URLSession(configuration: config)
        let client = SupabaseClient(supabaseURL: URL(string: "https://activity-inbox.invalid")!, supabaseKey: "synthetic-key",
            options: .init(auth: .init(storage: ActivityInboxMemoryStorage(), autoRefreshToken: false, emitLocalSessionAsInitialSession: true), global: .init(session: session)))
        _ = try await AuthService(client: client).signIn(email: "inbox@example.invalid", password: "synthetic-password")
        return (client, session)
    }

    private func requestBody(_ request: URLRequest) -> Data {
        if let data = request.httpBody { return data }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open(); defer { stream.close() }
        var result = Data(), bytes = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&bytes, maxLength: bytes.count)
            if n <= 0 { break }; result.append(bytes, count: n)
        }
        return result
    }
}

private final class ActivityInboxMemoryStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock(); private var values: [String: Data] = [:]
    func store(key: String, value: Data) throws { lock.lock(); defer { lock.unlock() }; values[key] = value }
    func retrieve(key: String) throws -> Data? { lock.lock(); defer { lock.unlock() }; return values[key] }
    func remove(key: String) throws { lock.lock(); defer { lock.unlock() }; values.removeValue(forKey: key) }
}

private final class ActivityInboxWire: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private static var recorded: [URLRequest] = []
    nonisolated(unsafe) static var missingInbox = false
    static let postShare = """
    {"id":"00000000-0000-4000-8000-00000000a505","sender_id":"00000000-0000-4000-8000-00000000a501",
    "recipient_id":"00000000-0000-4000-8000-00000000a502","target_kind":"visit","target_visit_id":"00000000-0000-4000-8000-00000000a503",
    "note":"Next Saturday?","status":"sent","created_at":"2026-12-31T20:00:00.223813+00:00","updated_at":"2026-12-31T20:00:00Z"}
    """
    static var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return recorded }
    static func reset() { lock.lock(); defer { lock.unlock() }; recorded = []; missingInbox = false }
    static let metadata = """
    {"source":"reflection","occurrence_id":"00000000-0000-4000-8000-00000000a503","recipient_id":"00000000-0000-4000-8000-00000000a501","deep_link":"mugshot://mugsy/weekly?end=2026-11-29T23:00:00Z","expires_at":"2099-01-01T00:00:00Z","family":"weekly_pour","week_end":"2026-11-29T23:00:00Z","memory_id":null,"inbox_key":"weekly:fixture"}
    """
    static let row = """
    {"event_id":"00000000-0000-4000-8000-00000000a503","inbox_key":"weekly:fixture","kind":"mugsy_reminder","actor_user_id":null,"actor_display_name":null,"actor_username":"mugsy","actor_avatar_url":null,"title":"Your week, freshly brewed","body":"Your Weekly Pour is ready.","visit_id":null,"comment_id":null,"cafe_list_id":null,"friend_request_id":null,"deep_link":"mugshot://mugsy/weekly?end=2026-11-29T23:00:00Z","can_open_visit":false,"can_remove_tag":false,"created_at":"2026-11-29T23:00:01Z","read_at":null,"reminder_metadata":\(metadata)}
    """
    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "activity-inbox.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.recorded.append(request); let missing = Self.missingInbox; Self.lock.unlock()
        let path = request.url!.path
        var status = 200, text = "0"
        if path.contains("/auth/") {
            text = """
            {"access_token":"synthetic-token","refresh_token":"synthetic-refresh","token_type":"bearer","expires_in":3600,"expires_at":\(Date.now.timeIntervalSince1970 + 3600),"user":{"id":"00000000-0000-4000-8000-00000000a501","aud":"authenticated","role":"authenticated","email":"inbox@example.invalid","app_metadata":{"provider":"email"},"user_metadata":{},"created_at":"2026-11-01T00:00:00Z","updated_at":"2026-11-01T00:00:00Z","identities":[]}}
            """
        } else if path.hasSuffix("send_trusted_recommendation") {
            text = Self.postShare
        } else if path.hasSuffix("trusted_recommendations") {
            text = "[\(Self.postShare)]"
        } else if path.hasSuffix("visits") {
            text = """
            [{"id":"00000000-0000-4000-8000-00000000a503","user_id":"00000000-0000-4000-8000-00000000a504","drink_subtype":"Orange iced latte"}]
            """
        } else if path.hasSuffix("users") {
            text = """
            [{"id":"00000000-0000-4000-8000-00000000a502","username":"luis"},{"id":"00000000-0000-4000-8000-00000000a504","username":"maya"}]
            """
        } else if path.hasSuffix("list_activity_inbox_v1") {
            if missing { status = 404; text = "{\"code\":\"PGRST202\",\"message\":\"Could not find function public.list_activity_inbox_v1 in the schema cache\"}" }
            else { text = "[\(Self.row)]" }
        } else if path.hasSuffix("list_activity_events_v1") { text = "[]" }
        else if path.hasSuffix("mark_activity_read_v1") { text = "1" }
        else if path.hasSuffix("get_activity_inbox_destination_v1") { text = Self.metadata }
        else if path.hasSuffix("record_activity_inbox_nearby_v1") { text = "true" }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type":"application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
