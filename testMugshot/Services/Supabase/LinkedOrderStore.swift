import Combine
import Foundation
import Supabase

struct LinkedOrderGroup: Decodable, Identifiable, Equatable {
    let id: UUID
    let visitIDs: [UUID]

    enum CodingKeys: String, CodingKey {
        case id = "group_id"
        case visitIDs = "visit_ids"
    }

    /// Preserve the order of the feed or search results. A member outside
    /// this page or filter cannot suppress a matching friend's post.
    static func representatives(_ ordered: [UUID], groups: [Self]) -> [UUID] {
        var byVisit: [UUID: UUID] = [:]
        for group in groups where group.visitIDs.count > 1 {
            for id in group.visitIDs { byVisit[id] = group.id }
        }
        var seen = Set<UUID>()
        return ordered.filter { id in byVisit[id].map { seen.insert($0).inserted } ?? true }
    }
}

struct LinkedOrderInvitation: Decodable, Identifiable, Equatable {
    let id: UUID
    let groupID: UUID
    let sourceVisitID: UUID
    let senderID: UUID
    let recipientID: UUID
    let expiresAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case groupID = "group_id"
        case sourceVisitID = "source_visit_id"
        case senderID = "sender_id"
        case recipientID = "recipient_id"
        case expiresAt = "expires_at"
    }
}

struct LinkedOrderSnapshot: Decodable {
    let groups: [LinkedOrderGroup]
    let invitations: [LinkedOrderInvitation]
}

enum LinkedOrderChange: Equatable {
    case invite(UUID, [UUID], UUID?)
    case accept(UUID, UUID)
    case dismiss(UUID)
    case leave(UUID, UUID)
}

enum LinkedOrderError: LocalizedError {
    case unavailable

    var errorDescription: String? { "This order is unavailable. Refresh your feed and try again." }
}

@MainActor
protocol LinkedOrderTransport {
    func matches(_ viewerID: UUID) -> Bool
    func read(_ ids: [UUID], viewerID: UUID) async throws -> LinkedOrderSnapshot
    func change(_ action: LinkedOrderChange, viewerID: UUID) async throws
}

private struct LinkedOrderRPC: LinkedOrderTransport {
    func matches(_ viewerID: UUID) -> Bool {
        (try? SupabaseClientProvider.shared.client().auth.currentUser?.id) == viewerID
    }

    private func call<T: Decodable, P: Encodable>(
        _ name: String, _ params: P, _ viewerID: UUID
    ) async throws -> T {
        let client = try SupabaseClientProvider.shared.client()
        guard matches(viewerID) else { throw LinkedOrderError.unavailable }
        let value: T = try await client.rpc(name, params: params)
            .setHeader(name: "x-mugshot-account-id", value: viewerID.uuidString.lowercased())
            .execute().value
        guard matches(viewerID) else { throw LinkedOrderError.unavailable }
        return value
    }

    func read(_ ids: [UUID], viewerID: UUID) async throws -> LinkedOrderSnapshot {
        try await call("get_linked_orders_v1", ["p_visit_ids": ids], viewerID)
    }

    func change(_ action: LinkedOrderChange, viewerID: UUID) async throws {
        let ok: Bool
        switch action {
        case .invite(let id, let recipients, let request):
            struct Params: Encodable {
                let p_visit_id: UUID
                let p_recipient_ids: [UUID]
                let p_request_id: UUID?
            }
            ok = try await call("invite_linked_orders_v1",
                                Params(p_visit_id: id, p_recipient_ids: recipients, p_request_id: request), viewerID)
        case .accept(let token, let id):
            ok = try await call("accept_linked_order_v1",
                                ["p_invitation_id": token, "p_visit_id": id], viewerID)
        case .dismiss(let token):
            ok = try await call("dismiss_linked_order_v1", ["p_invitation_id": token], viewerID)
        case .leave(let id, let groupID):
            ok = try await call("leave_linked_order_v1", ["p_visit_id": id, "p_group_id": groupID], viewerID)
        }
        guard ok else { throw LinkedOrderError.unavailable }
    }
}

/// UI state contains only the current viewer's authorized IDs. The existing
/// visit service remains the sole source of photos, notes and reactions.
@MainActor
final class LinkedOrderStore: ObservableObject {
    static let shared = LinkedOrderStore(transport: LinkedOrderRPC())
    private let transport: LinkedOrderTransport
    private var viewer: UUID?
    private var revision = 0
    private var sessionStart = 0
    private var inboxRevision = 0
    private var visitRevision: [UUID: Int] = [:]
    @Published private var groups: [UUID: LinkedOrderGroup] = [:]
    @Published private(set) var invitations: [LinkedOrderInvitation] = []
    @Published private var supported = false

    init(transport: LinkedOrderTransport) { self.transport = transport }

    func reset() {
        viewer = nil
        revision += 1
        sessionStart = revision
        inboxRevision = revision
        visitRevision.removeAll()
        groups = [:]
        invitations = []
        supported = false
    }

    func isAvailable(for viewerID: UUID) -> Bool {
        viewer == viewerID && supported && transport.matches(viewerID)
    }

    func invitations(for viewerID: UUID) -> [LinkedOrderInvitation] {
        guard isAvailable(for: viewerID) else { return [] }
        return invitations.filter { $0.expiresAt > Date() }
    }

    func group(for visitID: UUID, viewerID: UUID) -> LinkedOrderGroup? {
        guard isAvailable(for: viewerID) else { return nil }
        return groups.values.first { $0.visitIDs.contains(visitID) }
    }

    func visibleRepresentatives(_ ids: [UUID], viewerID: UUID) -> Set<UUID> {
        guard isAvailable(for: viewerID) else { return Set(ids) }
        return Set(LinkedOrderGroup.representatives(ids, groups: Array(groups.values)))
    }

    func refresh(visitIDs: [UUID], viewerID: UUID) async throws {
        guard transport.matches(viewerID) else { throw LinkedOrderError.unavailable }
        if viewer != viewerID { reset(); viewer = viewerID }
        let ids = Array(Set(visitIDs))
        var start = 0
        repeat {
            let chunk = Array(ids.dropFirst(start).prefix(80))
            try await fetch(chunk, viewerID: viewerID)
            start += 80
        } while start < ids.count
    }

    private func fetch(_ ids: [UUID], viewerID: UUID) async throws {
        revision += 1
        let token = revision
        let requested = Set(ids)
        do {
            let value = try await transport.read(ids, viewerID: viewerID)
            try Task.checkCancellation()
            // A previous session can finish after the same user signs back in.
            guard token > sessionStart, viewer == viewerID, transport.matches(viewerID)
            else { throw LinkedOrderError.unavailable }
            if token >= inboxRevision {
                inboxRevision = token
                supported = true
                invitations = value.invitations.filter {
                    ($0.senderID == viewerID || $0.recipientID == viewerID) && $0.expiresAt > Date()
                }
            }
            let fresh = requested.filter { token >= visitRevision[$0, default: 0] }
            guard !fresh.isEmpty else { return }
            var next = groups.filter { fresh.isDisjoint(with: $0.value.visitIDs) }
            for group in value.groups where !fresh.isDisjoint(with: group.visitIDs) {
                guard group.visitIDs.allSatisfy({ token >= visitRevision[$0, default: 0] }) else { continue }
                next[group.id] = group
                for id in group.visitIDs { visitRevision[id] = token }
            }
            for id in fresh { visitRevision[id] = token }
            if groups != next { groups = next }
        } catch {
            if viewer == viewerID, token > sessionStart, !Task.isCancelled {
                if token == revision, SupabaseBackendCompatibility.isMissingFunction(error) {
                    reset()
                } else {
                    // Never let stale group membership hide an otherwise readable post.
                    let stale = requested.filter { token >= visitRevision[$0, default: 0] }
                    let removed = groups.values.filter { !stale.isDisjoint(with: $0.visitIDs) }
                    for group in removed { groups[group.id] = nil }
                    for id in stale.union(removed.flatMap(\.visitIDs)) { visitRevision[id] = token }
                }
            }
            throw error
        }
    }

    func invite(visitID: UUID, recipientIDs: [UUID], viewerID: UUID, operationID: UUID? = nil) async throws {
        guard !recipientIDs.isEmpty, !recipientIDs.contains(viewerID) else { throw LinkedOrderError.unavailable }
        try await apply(.invite(visitID, Array(Set(recipientIDs)), operationID), viewerID: viewerID, ids: [visitID])
    }

    func accept(invitationID: UUID, visitID: UUID, viewerID: UUID) async throws {
        try await apply(.accept(invitationID, visitID), viewerID: viewerID, ids: [visitID], token: invitationID)
    }

    func dismiss(invitationID: UUID, viewerID: UUID) async throws {
        try await apply(.dismiss(invitationID), viewerID: viewerID, ids: [], token: invitationID)
    }

    func leave(visitID: UUID, groupID: UUID, viewerID: UUID) async throws {
        try await apply(.leave(visitID, groupID), viewerID: viewerID, ids: [visitID])
    }

    private func apply(_ change: LinkedOrderChange, viewerID: UUID, ids: [UUID], token: UUID? = nil) async throws {
        guard transport.matches(viewerID) else { throw LinkedOrderError.unavailable }
        if viewer != viewerID { reset(); viewer = viewerID }
        let session = sessionStart
        let source = invitations(for: viewerID).first(where: { $0.id == token })?.sourceVisitID
        do {
            try await transport.change(change, viewerID: viewerID)
        } catch {
            // An authorization error for a different session is not a decline.
            guard sessionStart == session, viewer == viewerID, transport.matches(viewerID)
            else { throw LinkedOrderError.unavailable }
            throw error
        }
        guard sessionStart == session, viewer == viewerID, transport.matches(viewerID)
        else { throw LinkedOrderError.unavailable }
        revision += 1
        inboxRevision = revision
        if let token { invitations.removeAll { $0.id == token } }
        let affected = Set(ids + [source].compactMap { $0 })
        let members = groups.values.filter { !affected.isDisjoint(with: $0.visitIDs) }.flatMap(\.visitIDs)
        let refreshIDs = affected.union(members)
        for id in refreshIDs { visitRevision[id] = revision }
        if case .leave = change {
            groups = groups.filter { affected.isDisjoint(with: $0.value.visitIDs) }
            invitations.removeAll { affected.contains($0.sourceVisitID) }
        }
        // A failed subsequent read is not a failed mutation. Never submit a
        // second order just because the phone lost connectivity after the write.
        try? await refresh(visitIDs: Array(refreshIDs), viewerID: viewerID)
    }
}
