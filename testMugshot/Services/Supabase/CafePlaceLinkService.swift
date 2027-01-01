import Foundation
import Supabase

/// Only the account-bound catalog or Apple storefront identity goes to Mugshot.
/// In particular, neither a local UUID nor a legacy Google ID is evidence.
struct CafePlaceKey: Hashable {
    let viewer: UUID
    let cafeID: UUID?
    let appleID: String?

    init?(cafe: Cafe, viewer: UUID?) {
        guard let viewer else { return nil }
        let apple = cafe.appleMapsPlaceID?.remoteTrimmedNonEmpty
        guard cafe.remoteCafeId != nil || apple != nil else { return nil }
        self.viewer = viewer
        cafeID = cafe.remoteCafeId
        appleID = apple
    }

    // PostgREST expects both named parameters even when one identifier is null.
    var parameters: [String: String?] {
        ["p_cafe_id": cafeID?.uuidString.lowercased(), "p_apple_id": appleID]
    }
}

enum CafePlaceSubmission: Equatable {
    case report(String)
    case suggest(String)

    var googleID: String {
        switch self {
        case .report(let id), .suggest(let id): return id
        }
    }

    var rpc: String {
        switch self {
        case .report: return "report_cafe_place_link_v1"
        case .suggest: return "propose_cafe_place_link_v1"
        }
    }
}

enum CafePlaceLink: Equatable {
    case verified(String)
    case pilot(String)
    case automatic(String)
    case selection(String)
    case missing
    case unavailable

    var googleID: String? {
        switch self {
        case .verified(let id), .pilot(let id), .automatic(let id), .selection(let id): return id
        case .missing, .unavailable: return nil
        }
    }

    var submission: CafePlaceSubmission? {
        switch self {
        case .verified(let id): return .report(id)
        case .selection(let id): return .suggest(id)
        case .pilot, .automatic, .missing, .unavailable: return nil
        }
    }
}

protocol CafePlaceLinkSource {
    var accountID: UUID? { get }
    func read(_ key: CafePlaceKey) async throws -> String?
    func submit(_ change: CafePlaceSubmission, for key: CafePlaceKey) async throws -> Bool
}

struct CafePlaceLinkService {
    private let source: any CafePlaceLinkSource

    init(source: any CafePlaceLinkSource) { self.source = source }

    @MainActor
    static func connected() throws -> Self {
        let client = try SupabaseClientProvider.shared.client()
        return Self(source: SupabaseCafePlaceLinkSource(client: client))
    }

    static func isUndeployed(_ error: Error) -> Bool {
        guard let failure = error as? PostgrestError else { return false }
        return failure.code == "PGRST202" && failure.message.contains("get_cafe_place_link_v1")
    }

    private func check(_ key: CafePlaceKey) throws {
        try Task.checkCancellation()
        guard source.accountID == key.viewer else { throw CancellationError() }
    }

    func lookup(_ key: CafePlaceKey) async throws -> CafePlaceLink {
        try check(key)
        let result = try await source.read(key)
        try check(key)
        // A null reply includes a link the viewer previously reported. Never
        // replace that reply with an old catalog ID or a development seed.
        guard let result, let id = CafePlaceTarget.placeID(result) else { return .missing }
        return .verified(id)
    }

    func submit(_ change: CafePlaceSubmission, for key: CafePlaceKey) async throws -> Bool {
        try check(key)
        guard CafePlaceTarget.placeID(change.googleID) != nil else { return false }
        let accepted = try await source.submit(change, for: key)
        try check(key)
        return accepted
    }
}

private struct SupabaseCafePlaceLinkSource: CafePlaceLinkSource {
    let client: SupabaseClient
    var accountID: UUID? { client.auth.currentUser?.id }

    private struct Reply: Decodable { let google_id: String? }

    func read(_ key: CafePlaceKey) async throws -> String? {
        let reply: Reply = try await client.rpc("get_cafe_place_link_v1", params: key.parameters)
            .setHeader(name: "x-mugshot-account-id", value: key.viewer.uuidString.lowercased())
            .execute().value
        return reply.google_id
    }

    func submit(_ change: CafePlaceSubmission, for key: CafePlaceKey) async throws -> Bool {
        var parameters = key.parameters
        parameters["p_google_id"] = change.googleID
        return try await client.rpc(change.rpc, params: parameters)
            .setHeader(name: "x-mugshot-account-id", value: key.viewer.uuidString.lowercased())
            .execute().value
    }
}
