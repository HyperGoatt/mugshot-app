import Combine
import Foundation

enum DiscoveryAttributionSource: String, Codable { case shareImport }
enum DiscoveryInteractionKind { case shareImported }
struct DiscoveryPlaceCandidate { let cafe: Cafe }
struct FixtureUser { let id: UUID }
struct FixtureAppData {
    var currentUser: FixtureUser?
    var cafes: [Cafe] = []
}

@MainActor
final class DataManager: ObservableObject {
    @Published var appData = FixtureAppData()
    func switchAccount(_ owner: UUID) {
        appData = FixtureAppData(currentUser: FixtureUser(id: owner))
    }
    func saveDiscoveryCandidate(_ candidate: DiscoveryPlaceCandidate, wantToTry: Bool,
        note: String?, source: DiscoveryAttributionSource) -> Cafe {
        appData.cafes.append(candidate.cafe)
        return candidate.cafe
    }
    func upsertRemoteCafe(_ cafe: SupabaseCafeSummary, isFavorite: Bool, wantToTry: Bool) -> Cafe {
        let local = cafe.localCafe(isFavorite: isFavorite, wantToTry: wantToTry)
        appData.cafes.removeAll { $0.id == local.id }
        appData.cafes.append(local)
        return local
    }
    func updateDiscoveryNote(_ note: String?, for id: UUID) {}
}

@MainActor
final class FixtureTransport {
    var continuation: CheckedContinuation<RemoteCafeStateSummary, Never>?
    func set() async -> RemoteCafeStateSummary {
        await withCheckedContinuation { continuation = $0 }
    }
}

extension String {
    var remoteTrimmedNonEmpty: String? {
        let result = trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}

// These signatures typecheck the live adapter, which this harness never calls.
// Any accidental live invocation fails immediately without opening a connection.
struct SupabaseConfiguration {
    let url: URL
    let publishableKey: String
    static func load() throws -> Self { fatalError("Live configuration is forbidden") }
}
struct SupabaseClientProvider {
    static let shared = Self()
    func client() throws -> SupabaseClient { fatalError("Live client is forbidden") }
    static func requestConfiguration() -> URLSessionConfiguration { .ephemeral }
}
struct FixtureSession {
    let user: FixtureUser
    let isExpired: Bool
    let accessToken: String
}
struct FixtureAuth {
    var currentUser: FixtureUser? { nil }
    var session: FixtureSession {
        get async throws { fatalError("Live session is forbidden") }
    }
}
struct FixtureClientOptions {
    struct Auth {
        init(autoRefreshToken: Bool, accessToken: @escaping @Sendable () async throws -> String?) {}
    }
    struct Global { let session: URLSession }
    let auth: Auth
    let global: Global
}
struct FixtureRPC {
    func execute() async throws { fatalError("Live RPC is forbidden") }
}
struct SupabaseClient {
    let auth = FixtureAuth()
    init(supabaseURL: URL, supabaseKey: String, options: FixtureClientOptions) {}
    func rpc<T: Encodable>(_ name: String, params: T) -> FixtureRPC { FixtureRPC() }
}
struct CafeStateService {
    let client: SupabaseClient
    func setCafeState(userId: UUID, cafe: Cafe, isFavorite: Bool, wantToTry: Bool,
        discoveryNote: String?, discoverySource: DiscoveryAttributionSource,
        discoveredAt: Date) async throws -> RemoteCafeStateSummary {
        fatalError("Live state is forbidden")
    }
}
struct DiscoveryInteractionService {
    let client: SupabaseClient
    func record(id: UUID, cafeID: UUID, appleMapsPlaceID: String?,
        source: DiscoveryAttributionSource, kind: DiscoveryInteractionKind,
        occurredAt: Date) async throws { fatalError("Live interaction is forbidden") }
}
