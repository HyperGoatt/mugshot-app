import Foundation
import Testing
@testable import testMugshot

@MainActor
struct LinkedOrderStoreTests {
    @Test func friendsCollapseOnlyTheVisibleMatchesAndKeepTheFirstPost() {
        let first = UUID(), second = UUID(), third = UUID(), solo = UUID()
        let group = LinkedOrderGroup(id: UUID(), visitIDs: [second, first, third])
        let all = [first, solo, second, third]
        #expect(LinkedOrderGroup.representatives(all, groups: [group]) == [first, solo])
        #expect(LinkedOrderGroup.representatives([third], groups: [group]) == [third])
        #expect(LinkedOrderGroup.representatives(all, groups: []) == all)
    }
}

@MainActor
private final class OrderTransportStub: LinkedOrderTransport {
    var account = UUID()
    var state = LinkedOrderSnapshot(groups: [], invitations: [])
    var changes: [LinkedOrderChange] = []
    var reads: [[UUID]] = []
    var reject = false
    var failRead = false
    var suspendNext = false
    var waiting: CheckedContinuation<LinkedOrderSnapshot, Never>?

    func matches(_ id: UUID) -> Bool { id == account }

    func read(_ ids: [UUID], viewerID: UUID) async throws -> LinkedOrderSnapshot {
        reads.append(ids)
        if failRead { throw LinkedOrderError.unavailable }
        if suspendNext {
            suspendNext = false
            return await withCheckedContinuation { waiting = $0 }
        }
        return state
    }

    func change(_ action: LinkedOrderChange, viewerID: UUID) throws {
        guard matches(viewerID), !reject else { throw LinkedOrderError.unavailable }
        changes.append(action)
    }
}

extension LinkedOrderStoreTests {
    @Test func staleResponseCannotRestoreGroupedOrdersAfterUnlink() async throws {
        let client = OrderTransportStub()
        let store = LinkedOrderStore(transport: client)
        let viewer = client.account, sip = UUID(), friend = UUID()
        let group = LinkedOrderGroup(id: UUID(), visitIDs: [sip, friend])
        client.state = LinkedOrderSnapshot(groups: [group], invitations: [])
        try await store.refresh(visitIDs: [sip, friend], viewerID: viewer)
        #expect(store.group(for: sip, viewerID: viewer) == group)
        client.suspendNext = true
        let pending = Task { try await store.refresh(visitIDs: [sip], viewerID: viewer) }
        while client.waiting == nil { await Task.yield() }
        let previous = client.state
        client.state = LinkedOrderSnapshot(groups: [], invitations: [])
        try await store.leave(visitID: sip, groupID: group.id, viewerID: viewer)
        client.waiting?.resume(returning: previous)
        try await pending.value
        #expect(client.changes == [.leave(sip, group.id)])
        #expect(store.group(for: sip, viewerID: viewer) == nil)
        #expect(store.group(for: friend, viewerID: viewer) == nil)
    }

    @Test func changingAccountHidesOldInvitationsRejectsLateWorkAndDeniesWrites() async throws {
        let client = OrderTransportStub()
        let store = LinkedOrderStore(transport: client)
        let owner = client.account, other = UUID(), sip = UUID()
        let invite = LinkedOrderInvitation(id: UUID(), groupID: UUID(), sourceVisitID: sip,
            senderID: UUID(), recipientID: owner, expiresAt: Date().addingTimeInterval(1000))
        client.state = LinkedOrderSnapshot(groups: [], invitations: [invite])
        try await store.refresh(visitIDs: [], viewerID: owner)
        #expect(store.invitations(for: owner) == [invite])
        client.account = other
        #expect(store.invitations(for: owner).isEmpty)
        #expect(store.invitations(for: other).isEmpty)
        try await store.refresh(visitIDs: [], viewerID: other)
        #expect(store.invitations(for: other).isEmpty)
        await #expect(throws: LinkedOrderError.self) {
            try await store.accept(invitationID: invite.id, visitID: sip, viewerID: owner)
        }
        #expect(client.changes.isEmpty)
    }

    @Test func staleOrUnrelatedInvitationsNeverDisplayAndRefreshFailureDoesNotUndoSuccess() async throws {
        let client = OrderTransportStub()
        let store = LinkedOrderStore(transport: client)
        let owner = client.account, sip = UUID(), friend = UUID()
        func invitation(_ recipient: UUID, valid: Bool) -> LinkedOrderInvitation {
            .init(id: UUID(), groupID: UUID(), sourceVisitID: UUID(), senderID: friend,
                  recipientID: recipient, expiresAt: Date().addingTimeInterval(valid ? 600 : -60))
        }
        let valid = invitation(owner, valid: true)
        client.state = .init(groups: [], invitations: [valid, invitation(owner, valid: false), invitation(UUID(), valid: true)])
        try await store.refresh(visitIDs: [], viewerID: owner)
        #expect(store.invitations(for: owner) == [valid])
        client.reject = true
        await #expect(throws: LinkedOrderError.self) {
            try await store.accept(invitationID: valid.id, visitID: sip, viewerID: owner)
        }
        #expect(store.invitations(for: owner) == [valid])
        client.reject = false
        client.failRead = true
        try await store.accept(invitationID: valid.id, visitID: sip, viewerID: owner)
        #expect(store.invitations(for: owner).isEmpty)
        #expect(client.changes == [.accept(valid.id, sip)])
    }

    @Test func delayedReadFromPriorLoginCannotRegroupTheSameAccount() async throws {
        let client = OrderTransportStub()
        let store = LinkedOrderStore(transport: client)
        let owner = client.account, id = UUID()
        client.suspendNext = true
        let pending = Task { try? await store.refresh(visitIDs: [id], viewerID: owner) }
        while client.waiting == nil { await Task.yield() }
        store.reset()
        try await store.refresh(visitIDs: [], viewerID: owner)
        client.waiting?.resume(returning: .init(groups: [.init(id: UUID(), visitIDs: [id, UUID()])], invitations: []))
        await pending.value
        #expect(store.group(for: id, viewerID: owner) == nil)
    }

    @Test func membershipCheckFailureShowsIndividualPosts() async throws {
        let client = OrderTransportStub()
        let store = LinkedOrderStore(transport: client)
        let id = UUID(), friend = UUID(), owner = client.account
        client.state = .init(groups: [.init(id: UUID(), visitIDs: [id, friend])], invitations: [])
        try await store.refresh(visitIDs: [id, friend], viewerID: owner)
        #expect(store.visibleRepresentatives([id, friend], viewerID: owner) == [id])
        client.failRead = true
        await #expect(throws: LinkedOrderError.self) {
            try await store.refresh(visitIDs: [friend], viewerID: owner)
        }
        #expect(store.visibleRepresentatives([id, friend], viewerID: owner) == [id, friend])
    }

    @Test func requestsAreBatchedAndMutationPreservesRetryIdentity() async throws {
        let client = OrderTransportStub()
        let store = LinkedOrderStore(transport: client)
        let owner = client.account, id = UUID(), recipient = UUID()
        let ids = (0..<171).map { _ in UUID() }
        try await store.refresh(visitIDs: ids + ids, viewerID: owner)
        #expect(client.reads.map(\.count) == [80, 80, 11])
        #expect(Set(client.reads.flatMap { $0 }) == Set(ids))
        try await store.invite(visitID: id, recipientIDs: [recipient, recipient], viewerID: owner, operationID: id)
        #expect(client.changes == [.invite(id, [recipient], id)])
        await #expect(throws: LinkedOrderError.self) {
            try await store.invite(visitID: id, recipientIDs: [owner], viewerID: owner)
        }
    }
}
