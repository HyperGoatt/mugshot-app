import Foundation
import Testing
import Supabase
@testable import testMugshot

private final class LinkSource: CafePlaceLinkSource {
    var accountID: UUID? = UUID()
    var link: String?
    var fail = false
    var changeViewer = false
    var result = true
    var reads = 0
    var writes: [CafePlaceSubmission] = []

    func read(_ key: CafePlaceKey) async throws -> String? {
        reads += 1
        if fail { throw URLError(.notConnectedToInternet) }
        if changeViewer { accountID = UUID() }
        return link
    }

    func submit(_ change: CafePlaceSubmission, for key: CafePlaceKey) async throws -> Bool {
        writes.append(change)
        if changeViewer { accountID = UUID() }
        if fail { throw URLError(.notConnectedToInternet) }
        return result
    }
}

struct CafePlaceLinkTests {
    private var cafe: Cafe {
        Cafe(name: "Coffee", location: .init(latitude: 48, longitude: -122),
             address: "One Street", appleMapsPlaceID: "apple",
             googlePlaceID: "unverified", discoveryNote: "Private note")
    }

    @Test func lookupContainsNoCoordinatesNotesOrLegacyGoogleID() throws {
        let viewer = UUID()
        let key = try #require(CafePlaceKey(cafe: cafe, viewer: viewer))
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(key.parameters))
        let object = try #require(json as? [String: Any])
        #expect(Set(object.keys) == ["p_cafe_id", "p_apple_id"])
        #expect(object["p_cafe_id"] is NSNull)
        #expect(object["p_apple_id"] as? String == "apple")
        #expect(CafePlaceKey(cafe: cafe, viewer: nil) == nil)
        var local = cafe
        local.appleMapsPlaceID = nil
        #expect(CafePlaceKey(cafe: local, viewer: viewer) == nil)
        local.remoteCafeId = UUID()
        local.googlePlaceID = nil
        #expect(CafePlaceTarget(cafe: local) == nil)
        let catalog = try #require(CafePlaceKey(cafe: local, viewer: viewer))
        #expect(catalog.cafeID == local.remoteCafeId)
        #expect(catalog.appleID == nil)
    }

    @Test func presentationChangesOnlyWithAccountOrStorefront() throws {
        let viewer = UUID()
        var place = cafe
        let original = try #require(CafePlaceTarget(cafe: place))
        let scope = CafePlaceScope(cafe: place, target: original, viewer: viewer)
        place.isFavorite.toggle()
        place.discoveryNote = "Another private note"
        #expect(CafePlaceScope(cafe: place, target: original, viewer: viewer) == scope)
        #expect(CafePlaceScope(cafe: place, target: original, viewer: UUID()) != scope)
        #expect(CafePlaceScope(cafe: place, target: original, viewer: nil) != scope)
        place.appleMapsPlaceID = "another"
        #expect(CafePlaceScope(cafe: place, target: original, viewer: viewer) != scope)
        place.appleMapsPlaceID = nil
        place.googlePlaceID = nil
        let personal = CafePlaceScope(cafe: place, target: original, viewer: viewer)
        #expect(personal.target == nil)
        #expect(personal.key == nil)
    }

    @Test func unverifiedCatalogIDNeverDirectsTheExternalLink() throws {
        let target = try #require(CafePlaceTarget(cafe: cafe))
        let unverified = try #require(target.listingURL(verifiedID: nil))
        #expect(!unverified.absoluteString.contains("query_place_id"))
        let verified = try #require(target.listingURL(verifiedID: "matched"))
        #expect(verified.absoluteString.contains("query_place_id=matched"))
    }

    @Test func activeServerLinkWinsAndMissingIsAuthoritative() async throws {
        let source = LinkSource()
        let key = try #require(CafePlaceKey(cafe: cafe, viewer: source.accountID))
        let service = CafePlaceLinkService(source: source)
        let missing = try await service.lookup(key)
        #expect(missing == .missing)
        source.link = "verified"
        let resolved = try await service.lookup(key)
        #expect(resolved == .verified("verified"))
        source.link = "malformed id"
        let invalid = try await service.lookup(key)
        #expect(invalid == .missing)
        #expect(source.writes.isEmpty)
    }

    @Test func onlyTheReviewedBranchCanBeReportedOrSuggested() {
        #expect(CafePlaceLink.verified("a").submission == .report("a"))
        #expect(CafePlaceLink.selection("b").submission == .suggest("b"))
        #expect(CafePlaceLink.pilot("a").submission == nil)
        #expect(CafePlaceLink.missing.submission == nil)
        #expect(CafePlaceLink.unavailable.submission == nil)
    }

    @Test func viewerSwitchBeforeAndDuringRequestsCancels() async throws {
        let source = LinkSource()
        let key = try #require(CafePlaceKey(cafe: cafe, viewer: source.accountID))
        let service = CafePlaceLinkService(source: source)
        source.link = "confirmed"
        source.changeViewer = true
        await #expect(throws: CancellationError.self) { try await service.lookup(key) }
        await #expect(throws: CancellationError.self) { try await service.submit(.report("confirmed"), for: key) }
        #expect(source.writes.isEmpty)
        source.accountID = key.viewer
        await #expect(throws: CancellationError.self) { try await service.submit(.suggest("new"), for: key) }
        #expect(source.writes == [.suggest("new")])
    }

    @Test func anOfflineOrUnauthorizedServerNeverRestoresAPilot() {
        let message = "Could not find the function public.get_cafe_place_link_v1"
        #expect(CafePlaceLinkService.isUndeployed(PostgrestError(code: "PGRST202", message: message)))
        #expect(!CafePlaceLinkService.isUndeployed(PostgrestError(code: "42501", message: message)))
        #expect(!CafePlaceLinkService.isUndeployed(PostgrestError(code: "PGRST202", message: "Other")))
        #expect(!CafePlaceLinkService.isUndeployed(URLError(.notConnectedToInternet)))
    }

    @Test func explicitRetryDoesNotConvertFailureIntoSuccess() async throws {
        let source = LinkSource()
        let key = try #require(CafePlaceKey(cafe: cafe, viewer: source.accountID))
        let service = CafePlaceLinkService(source: source)
        source.fail = true
        await #expect(throws: URLError.self) { try await service.submit(.report("branch"), for: key) }
        #expect(source.writes.count == 1)
        source.fail = false
        source.result = false
        let rejected = try await service.submit(.report("branch"), for: key)
        #expect(!rejected)
        source.result = true
        let accepted = try await service.submit(.report("branch"), for: key)
        #expect(accepted)
        let invalid = try await service.submit(.report("bad id"), for: key)
        #expect(!invalid)
        #expect(source.writes.count == 3)
    }
}
