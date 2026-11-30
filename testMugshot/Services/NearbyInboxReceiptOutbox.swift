import Foundation
#if canImport(Supabase)
import Supabase
#endif

struct NearbyInboxReceipt: Codable, Equatable, Sendable {
    let accountID: UUID
    let permitID: UUID
    let deviceID: UUID
    let enqueuedAt: Date
}

@MainActor
protocol NearbyInboxReceiptStoring {
    func load(accountID: UUID) throws -> [NearbyInboxReceipt]
    func save(_ receipts: [NearbyInboxReceipt], accountID: UUID) throws
    func remove(accountID: UUID) throws
}

/// Stores only proof-of-enqueue identifiers. It never schedules notifications.
@MainActor
final class NearbyInboxReceiptOutbox {
    enum Persistence: Equatable { case durable, memoryOnly }
    private let storage: any NearbyInboxReceiptStoring
    private let currentOwner: () -> UUID?
    private let send: (NearbyInboxReceipt) async throws -> Bool
    private let didAcknowledge: (UUID) async -> Void
    private let now: () -> Date
    private var pending: [UUID: [NearbyInboxReceipt]] = [:]
    private var loaded: Set<UUID> = []
    private var removed: Set<UUID> = []
    private var activeOwner: UUID?
    private var generation = UUID()
    private var flushID: UUID?
    private(set) var hasPersistenceFailure = false

    init(storage: any NearbyInboxReceiptStoring,
         currentOwner: @escaping () -> UUID?,
         send: @escaping (NearbyInboxReceipt) async throws -> Bool,
         didAcknowledge: @escaping (UUID) async -> Void = { _ in },
         now: @escaping () -> Date = Date.init) {
        self.storage = storage; self.currentOwner = currentOwner
        self.send = send; self.didAcknowledge = didAcknowledge; self.now = now
    }

    /// Call only after UNUserNotificationCenter accepted the local request.
    /// A failed disk write retains the real receipt in memory and reports that
    /// durability failed; a later foreground flush retries storage first.
    @discardableResult
    func recordEnqueued(accountID: UUID, permitID: UUID, deviceID: UUID,
                        enqueuedAt: Date) async -> Persistence {
        guard !removed.contains(accountID) else { return .memoryOnly }
        let readSucceeded = loadIfNeeded(accountID)
        let receipt = NearbyInboxReceipt(accountID: accountID, permitID: permitID,
            deviceID: deviceID, enqueuedAt: enqueuedAt)
        if pending[accountID, default: []].allSatisfy({ $0.permitID != permitID }) {
            pending[accountID, default: []].append(receipt)
        }
        let durable = readSucceeded && persist(accountID)
        await flush(accountID: accountID)
        return durable ? .durable : .memoryOnly
    }

    func flush(accountID owner: UUID?) async {
        guard owner == nil || currentOwner() == owner else { return }
        if activeOwner != owner {
            activeOwner = owner; generation = UUID(); flushID = nil
        }
        guard let owner, !removed.contains(owner), flushID == nil,
              loadIfNeeded(owner), persist(owner) else { return }
        let expected = generation, operation = UUID()
        flushID = operation
        defer { if generation == expected, flushID == operation { flushID = nil } }
        while let receipt = pending[owner]?.first {
            guard currentOwner() == owner, activeOwner == owner, generation == expected else { return }
            do {
                // True is an accepted/idempotent receipt; false is a terminal
                // ineligible receipt. Only thrown failures need another retry.
                let acknowledged = try await send(receipt)
                guard currentOwner() == owner, activeOwner == owner, generation == expected else { return }
                pending[owner]?.removeAll { $0.permitID == receipt.permitID }
                _ = persist(owner)
                if acknowledged { await didAcknowledge(owner) }
            } catch { return }
        }
    }

    func removeAll(accountID owner: UUID) {
        removed.insert(owner); pending[owner] = nil; loaded.remove(owner)
        if activeOwner == owner { activeOwner = nil; generation = UUID(); flushID = nil }
        do { try storage.remove(accountID: owner) }
        catch { hasPersistenceFailure = true }
    }

    private func loadIfNeeded(_ owner: UUID) -> Bool {
        guard !loaded.contains(owner) else { return true }
        do {
            let saved = try storage.load(accountID: owner)
            var merged = pending[owner, default: []]
            for receipt in saved where receipt.accountID == owner {
                if merged.allSatisfy({ $0.permitID != receipt.permitID }) { merged.append(receipt) }
            }
            pending[owner] = merged
            loaded.insert(owner)
            return true
        } catch { hasPersistenceFailure = true; return false }
    }

    private func persist(_ owner: UUID) -> Bool {
        let earliest = now().addingTimeInterval(-90 * 24 * 60 * 60)
        pending[owner]?.removeAll { $0.enqueuedAt < earliest }
        do {
            try storage.save(pending[owner, default: []], accountID: owner)
            hasPersistenceFailure = false
            return true
        } catch { hasPersistenceFailure = true; return false }
    }
}

@MainActor
final class NearbyInboxReceiptFileStore: NearbyInboxReceiptStoring {
    private let directory: URL
    init(directory: URL? = nil) {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        self.directory = directory ?? support.appendingPathComponent("Mugshot/NearbyInboxReceipts", isDirectory: true)
    }
    private func url(_ owner: UUID) -> URL { directory.appendingPathComponent(owner.uuidString.lowercased() + ".json") }
    func load(accountID: UUID) throws -> [NearbyInboxReceipt] {
        guard FileManager.default.fileExists(atPath: url(accountID).path) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .millisecondsSince1970
        return try decoder.decode([NearbyInboxReceipt].self, from: Data(contentsOf: url(accountID)))
    }
    func save(_ receipts: [NearbyInboxReceipt], accountID: UUID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        var options: Data.WritingOptions = [.atomic]
#if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
#endif
        try encoder.encode(receipts).write(to: url(accountID), options: options)
    }
    func remove(accountID: UUID) throws {
        if FileManager.default.fileExists(atPath: url(accountID).path) {
            try FileManager.default.removeItem(at: url(accountID))
        }
    }
}

#if canImport(Supabase)
extension NearbyInboxReceiptOutbox {
    static let shared = NearbyInboxReceiptOutbox(storage: NearbyInboxReceiptFileStore(),
        currentOwner: { (try? SupabaseClientProvider.shared.client())?.auth.currentUser?.id },
        send: { receipt in
            let client = try SupabaseClientProvider.shared.client()
            return try await ActivityService(client: client).recordNearbyInboxReceipt(
                permitID: receipt.permitID, deviceID: receipt.deviceID,
                accountID: receipt.accountID, enqueuedAt: receipt.enqueuedAt)
        }, didAcknowledge: { owner in
            _ = await AccountBoundActivityUpdateSignal.shared.refresh(accountID: owner)
        })
}
#endif
