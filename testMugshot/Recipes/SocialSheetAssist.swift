#if DEBUG
import Foundation
import Security

/// Issued to the signed-in app. No Supabase session, refresh token or model key
/// leaves its owner. Both targets recheck the revocable grant before use.
struct SocialSheetPass: Codable, Sendable {
    let owner: UUID
    let version: UUID
    let origin: URL
    let pass: String
    let expires: TimeInterval

    func permits(_ actor: UUID, _ consent: UUID, at now: Date = Date()) -> Bool {
        owner == actor && version == consent && expires > now.timeIntervalSince1970 &&
            expires <= now.timeIntervalSince1970 + 86_700 && pass.hasPrefix("ms1.") && pass.count < 512 &&
            origin.scheme == "https" && origin.host?.hasSuffix(".supabase.co") == true &&
            origin.user == nil && origin.password == nil && origin.port == nil && origin.query == nil &&
            origin.fragment == nil && (origin.path.isEmpty || origin.path == "/")
    }

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "co.mugshot.app.dev.share-social-post.v1",
         kSecAttrAccount as String: "active",
         kSecAttrAccessGroup as String: "group.co.mugshot.app.candlewood"]
    }

    static func current() -> Self? {
        var query = query
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func clear() { SecItemDelete(query as CFDictionary) }

    func store() throws {
        guard permits(owner, version) else { throw RecipeImportError.unavailable }
        let attributes: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(self),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return }
        guard status == errSecItemNotFound,
              SecItemAdd(Self.query.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess
        else { throw RecipeImportError.unavailable }
    }
}

private final class SocialSheetNetwork: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct SocialJobReply: Decodable, Sendable {
    enum State: String, Decodable {
        case enabled, disabled, queued, processing, finished, failed, cancelled, limited, expired
    }
    let state: State
    var result: SocialReading?
}

extension SocialTicket {
    /// Both consumers validate the same references and preserve the same
    /// local decisions. A model-only finding still needs explicit approval.
    mutating func applyReading(_ reading: SocialReading, evidence: [SocialReadingInput]) throws {
        let model = try reading.findings(source: source, evidence: evidence)
        if action != .selection {
            findings = findings.reconciling(model)
            if action == .linkOnly, !findings.isEmpty { confirm(.review) }
            needsLookup = needsLookup || findings.cafes.contains(where: \.awaitsLookup)
        }
        assistState = .checked
    }
}

/// A stopped sheet leaves the identical packet and job available to the
/// foreground app. Only the extension's own newly created receipt is eligible.
@MainActor
struct SocialSheetAssist {
    enum Action: String, Codable { case enqueue, status, ack, cancel }
    private struct Command: Encodable {
        let version = 2
        let action: Action
        let owner, consentVersion, job: UUID
    }
    typealias Send = @MainActor (Action, SocialAssistState.Packet) async throws -> SocialJobReply
    let send: Send

    static let live = Self { action, packet in
        guard let grant = SocialSheetPass.current(), grant.permits(packet.owner, packet.consentVersion) else {
            throw RecipeImportError.unavailable
        }
        var request = URLRequest(url: grant.origin.appendingPathComponent("functions/v1/share-social-post"))
        request.httpMethod = "POST"
        request.setValue("Bearer " + grant.pass, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let encoder = JSONEncoder()
        if action == .enqueue {
            request.httpBody = try encoder.encode(packet)
        } else {
            request.httpBody = try encoder.encode(Command(action: action, owner: packet.owner,
                                                          consentVersion: packet.consentVersion, job: packet.job))
        }
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 6
        let session = URLSession(configuration: config, delegate: SocialSheetNetwork(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (bytes, response) = try await session.bytes(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.expectedContentLength <= 262_144 else { throw RecipeImportError.unavailable }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 262_144 else { throw RecipeImportError.tooLarge }
            data.append(byte)
        }
        return try JSONDecoder().decode(SocialJobReply.self, from: data)
    }

    func advance(_ handoff: SocialShareHandoff, in inbox: RecipeInbox) async throws -> SocialShareHandoff {
        var ticket = handoff.ticket
        guard handoff.ownsRequest, SocialTicket.analysisPilot, ticket.awaitingAssist else {
            throw RecipeImportError.unavailable
        }
        try Task.checkCancellation()
        let (packet, _) = try inbox.assistPacket(ticket)
        let reply = try await send(ticket.assistState == .ready ? .enqueue : .status, packet)
        try Task.checkCancellation()
        _ = try inbox.assistPacket(ticket)
        switch reply.state {
        case .queued, .processing:
            if ticket.assistState == .processing { return handoff }
            ticket.assistState = .processing
        case .finished:
            guard let reading = reply.result else { throw RecipeImportError.unreadable }
            try ticket.applyReading(reading, evidence: packet.evidence)
        case .limited: ticket.assistState = .limited
        case .expired, .failed, .cancelled: ticket.assistState = .unavailable
        default: throw RecipeImportError.unreadable
        }
        let saved = try inbox.replaceSocial(ticket, requiringConsent: packet.consentVersion)
        if saved.assistState == .checked {
            // Commit before clearing server findings. Never hold up the UI
            // while the acknowledgement travels back to the service.
            Task { _ = try? await send(.ack, packet) }
        }
        return SocialShareHandoff(saved, originated: ticket.id)
    }
}
#endif
