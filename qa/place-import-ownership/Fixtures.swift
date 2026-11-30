import Combine
import Foundation

struct Cafe: Equatable {
    let id: UUID
    let name: String
    var isFavorite = false
    var wantToTry = true
    var appleMapsPlaceID: String? { id.uuidString }
}

struct PendingPlaceImport: Identifiable, Equatable {
    let commandID: UUID
    let name: String
    let accountContext: UUID?
    var destinationListID: UUID? = nil
    var destinationListTitle: String? = nil
    var retryState: Retry = .queued
    var wantToTry = true
    var note: String? = "Private import note"
    let createdAt = Date()
    var id: UUID { commandID }
    var cafe: Cafe { Cafe(id: commandID, name: name) }
    enum Retry { case queued, needsDestinationRecovery }
}

struct ShareExtensionCafeListCacheEntry: Equatable {
    let id: UUID
    let title: String
}

actor PendingPlaceImportQueue {
    static let shared = PendingPlaceImportQueue()
    private var commands: [PendingPlaceImport] = []
    func imports() -> [PendingPlaceImport] { commands }
    func append(_ command: PendingPlaceImport) { commands.append(command) }
    func remove(_ id: UUID) { commands.removeAll { $0.commandID == id } }
    func update(_ command: PendingPlaceImport) {
        if let index = commands.firstIndex(where: { $0.id == command.id }) {
            commands[index] = command
        }
    }
    func eligibleLists(accountID: UUID?) -> [ShareExtensionCafeListCacheEntry] { [] }
}

enum DiscoveryAttributionSource { case shareImport }
enum DiscoveryInteractionKind { case shareImported }
struct DiscoveryPlaceCandidate { let cafe: Cafe }
struct FixtureUser { let id: UUID }
struct FixtureAppData {
    var currentUser: FixtureUser?
    var cafes: [Cafe] = []
}

@MainActor
final class DataManager {
    var appData = FixtureAppData()
    func switchAccount(_ owner: UUID) {
        appData = FixtureAppData(currentUser: FixtureUser(id: owner))
    }
    func saveDiscoveryCandidate(_ candidate: DiscoveryPlaceCandidate, wantToTry: Bool,
        note: String?, source: DiscoveryAttributionSource) -> Cafe {
        appData.cafes.append(candidate.cafe)
        return candidate.cafe
    }
    func upsertRemoteCafe(_ cafe: Cafe, isFavorite: Bool, wantToTry: Bool) -> Cafe {
        appData.cafes.removeAll { $0.id == cafe.id }
        appData.cafes.append(cafe)
        return cafe
    }
    func updateDiscoveryNote(_ note: String?, for id: UUID) {}
}

struct RemoteCafeStateSummary {
    let cafe: Cafe
    var state: Cafe { cafe }
}

@MainActor
final class FixtureTransport {
    static let shared = FixtureTransport()
    var continuation: CheckedContinuation<RemoteCafeStateSummary, Never>?
    func set(_ cafe: Cafe) async -> RemoteCafeStateSummary {
        await withCheckedContinuation { continuation = $0 }
    }
}

struct FixtureClient {}
struct SupabaseClientProvider {
    static let shared = SupabaseClientProvider()
    func client() throws -> FixtureClient { FixtureClient() }
}

struct CafeStateService {
    let client: FixtureClient
    func setCafeState(userId: UUID, cafe: Cafe, isFavorite: Bool, wantToTry: Bool,
        discoveryNote: String?, discoverySource: DiscoveryAttributionSource,
        discoveredAt: Date) async throws -> RemoteCafeStateSummary {
        await FixtureTransport.shared.set(cafe)
    }
}

struct DiscoveryInteractionService {
    let client: FixtureClient
    func record(id: UUID, cafeID: UUID, appleMapsPlaceID: String?,
        source: DiscoveryAttributionSource, kind: DiscoveryInteractionKind,
        occurredAt: Date) async throws {}
}

struct CollaborativeCafeListService {
    let client: FixtureClient
    func add(cafeID: UUID, to listID: UUID, accountID: UUID) async throws {}
}
