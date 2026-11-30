import Foundation
import Testing
@testable import testMugshot

@MainActor
@Suite(.serialized)
struct NearbyInboxReceiptOutboxTests {
    @Test func aTransientFailureSurvivesRestartAndRetriesTheSameReceipt() async {
        let owner = UUID(), permit = UUID(), device = UUID(), timestamp = Date()
        let storage = NearbyReceiptMemoryStore()
        var sent: [NearbyInboxReceipt] = []
        let first = NearbyInboxReceiptOutbox(storage: storage, currentOwner: { owner }, send: {
            sent.append($0); throw NearbyReceiptTestError.offline
        })
        let persistence = await first.recordEnqueued(accountID: owner, permitID: permit,
            deviceID: device, enqueuedAt: timestamp)
        #expect(persistence == .durable)
        #expect(storage.rows[owner]?.count == 1)
        let restarted = NearbyInboxReceiptOutbox(storage: storage, currentOwner: { owner }, send: {
            sent.append($0); return true
        })
        await restarted.flush(accountID: owner)
        #expect(sent.count == 2)
        #expect(sent.first == sent.last)
        #expect(sent.last?.enqueuedAt == timestamp)
        #expect(storage.rows[owner]?.isEmpty == true)
    }

    @Test func failedPersistenceRetainsMemoryAndNeverAcknowledgesUnsavedWork() async {
        let owner = UUID(), storage = NearbyReceiptMemoryStore()
        storage.failSaves = true
        var sends = 0
        let outbox = NearbyInboxReceiptOutbox(storage: storage, currentOwner: { owner }, send: { _ in sends += 1; return true })
        let persistence = await outbox.recordEnqueued(accountID: owner, permitID: UUID(),
            deviceID: UUID(), enqueuedAt: .now)
        #expect(persistence == .memoryOnly)
        #expect(outbox.hasPersistenceFailure)
        #expect(sends == 0)
        storage.failSaves = false
        await outbox.flush(accountID: owner)
        #expect(sends == 1)
        #expect(!outbox.hasPersistenceFailure)
        #expect(storage.rows[owner]?.isEmpty == true)
    }

    @Test func ownerSwitchFencesAnInflightAcknowledgementAndPreservesItsRetry() async throws {
        let owner = UUID(), other = UUID(), storage = NearbyReceiptMemoryStore()
        var current = owner
        var continuation: CheckedContinuation<Bool, Never>?
        var sends = 0
        let outbox = NearbyInboxReceiptOutbox(storage: storage, currentOwner: { current }, send: { _ in
            sends += 1
            if sends == 1 { return await withCheckedContinuation { continuation = $0 } }
            return true
        })
        let pending = Task { @MainActor in
            await outbox.recordEnqueued(accountID: owner, permitID: UUID(), deviceID: UUID(), enqueuedAt: .now)
        }
        for _ in 0..<100 where continuation == nil { await Task.yield() }
        let release = try #require(continuation)
        current = other
        await outbox.flush(accountID: other)
        release.resume(returning: true)
        _ = await pending.value
        #expect(storage.rows[owner]?.count == 1)
        #expect(storage.rows[other]?.isEmpty == true)
        current = owner
        await outbox.flush(accountID: owner)
        #expect(sends == 2)
        #expect(storage.rows[owner]?.isEmpty == true)
    }

    @Test func terminalRejectionDropsWithoutRetryAndAccountDeletionErasesOnlyItsOwner() async {
        let owner = UUID(), other = UUID(), storage = NearbyReceiptMemoryStore()
        let foreign = NearbyInboxReceipt(accountID: other, permitID: UUID(), deviceID: UUID(), enqueuedAt: .now)
        storage.rows[other] = [foreign]
        var sends = 0
        let outbox = NearbyInboxReceiptOutbox(storage: storage, currentOwner: { owner }, send: { _ in sends += 1; return false })
        await outbox.recordEnqueued(accountID: owner, permitID: UUID(), deviceID: UUID(), enqueuedAt: .now)
        await outbox.flush(accountID: owner)
        #expect(sends == 1)
        #expect(storage.rows[owner]?.isEmpty == true)
        outbox.removeAll(accountID: owner)
        await outbox.flush(accountID: owner)
        #expect(storage.rows[owner] == nil)
        #expect(storage.rows[other] == [foreign])
    }

    @Test func unreadableStorageDoesNotOverwriteHistoryAndExpiredReceiptsArePruned() async {
        let owner = UUID(), storage = NearbyReceiptMemoryStore(), now = Date()
        let old = NearbyInboxReceipt(accountID: owner, permitID: UUID(), deviceID: UUID(),
            enqueuedAt: now.addingTimeInterval(-91 * 24 * 60 * 60))
        storage.rows[owner] = [old]; storage.failLoads = true
        var sent: [NearbyInboxReceipt] = []
        let outbox = NearbyInboxReceiptOutbox(storage: storage, currentOwner: { owner }, send: { sent.append($0); return true }, now: { now })
        let persistence = await outbox.recordEnqueued(accountID: owner, permitID: UUID(), deviceID: UUID(), enqueuedAt: now)
        #expect(persistence == .memoryOnly)
        #expect(sent.isEmpty)
        #expect(storage.rows[owner] == [old])
        storage.failLoads = false
        await outbox.flush(accountID: owner)
        #expect(sent.count == 1)
        #expect(sent.first?.permitID != old.permitID)
        #expect(storage.rows[owner]?.isEmpty == true)
    }

    @Test func diskRoundTripStoresOnlyMinimalReceiptFieldsAndKeepsOwnersSeparate() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NearbyOutboxTests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = NearbyInboxReceipt(accountID: UUID(), permitID: UUID(), deviceID: UUID(),
            enqueuedAt: Date(timeIntervalSince1970: 1_700_000_000.125))
        let second = NearbyInboxReceipt(accountID: UUID(), permitID: UUID(), deviceID: UUID(), enqueuedAt: first.enqueuedAt)
        let store = NearbyInboxReceiptFileStore(directory: directory)
        try store.save([first], accountID: first.accountID)
        try store.save([second], accountID: second.accountID)
        let restarted = NearbyInboxReceiptFileStore(directory: directory)
        let firstRows = try restarted.load(accountID: first.accountID)
        let secondRows = try restarted.load(accountID: second.accountID)
        #expect(firstRows == [first])
        #expect(secondRows == [second])
        let data = try Data(contentsOf: directory.appendingPathComponent(first.accountID.uuidString.lowercased() + ".json"))
        let rows = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(Set(rows.first?.keys.map { $0 } ?? []) == Set(["accountID", "permitID", "deviceID", "enqueuedAt"]))
        try restarted.remove(accountID: first.accountID)
        let remainingFirst = try restarted.load(accountID: first.accountID)
        let remainingSecond = try restarted.load(accountID: second.accountID)
        #expect(remainingFirst.isEmpty)
        #expect(remainingSecond == [second])
    }
}

private enum NearbyReceiptTestError: Error { case offline }

@MainActor
private final class NearbyReceiptMemoryStore: NearbyInboxReceiptStoring {
    var rows: [UUID: [NearbyInboxReceipt]] = [:]
    var failLoads = false
    var failSaves = false
    func load(accountID: UUID) throws -> [NearbyInboxReceipt] {
        if failLoads { throw NearbyReceiptTestError.offline }; return rows[accountID, default: []]
    }
    func save(_ receipts: [NearbyInboxReceipt], accountID: UUID) throws {
        if failSaves { throw NearbyReceiptTestError.offline }; rows[accountID] = receipts
    }
    func remove(accountID: UUID) throws { rows[accountID] = nil }
}
