import Testing
import Foundation
import CoreLocation
@testable import testMugshot

#if DEBUG
@MainActor
struct CafePlaceMatchTests {
    private var cafe: Cafe {
        Cafe(name: "Small Cup", location: .init(latitude: 45, longitude: -122),
             address: "12 Elm Street, Salem, OR", appleMapsPlaceID: "branch",
             discoveryNote: "Private text that must not leave this device")
    }

    private let row = #"{"name":"Small Cup","address":"12 Elm St, Salem, OR 97301"}"#

    private func directory(_ json: String) -> CafeLookupDirectory {
        CafeLookupDirectory(Data(json.utf8).base64EncodedString())
    }

    @Test func likelyMatchesShowHoursAndReviewsWithTheProviderName() {
        #expect(!CafeTextSearch.isConfigured)
        #expect(CafePlaces.matchConfiguration.content == CafePlaces.configuration.content.union([.name()]))
        #expect(CafePlaces.matchConfiguration.content.contains(.reviews()))
        #expect(CafePlaces.matchConfiguration.content.contains(.address()))
        #expect(CafePlaces.matchConfiguration.content.contains(.openingHours()))
    }

    @Test func onlyAnIndependentExactBranchSuppliesQueryText() {
        let source = directory("[\(row)]")
        #expect(source.query(for: cafe) == "Small Cup, 12 Elm St, Salem, OR 97301")
        var other = cafe
        other.appleMapsPlaceID = nil
        #expect(source.query(for: other) == nil)
        other = cafe
        for address in ["12 Elm St", "12 Elm St, Portland, OR", "12 Elm St, Salem, MA",
                        "12 Elm St #2, Salem, OR", "120 Elm St, Salem, OR"] {
            other.address = address
            #expect(source.query(for: other) == nil)
        }
        other = cafe
        other.name = "Small Cafe"
        #expect(source.query(for: other) == nil)
        #expect(directory("[\(row),\(row)]").query(for: cafe) == nil)
        #expect(CafeLookupDirectory(nil).query(for: cafe) == nil)
    }

    @Test func tourIdentityDoesNotBypassBranchChecks() {
        let match = directory(#"[{"name":"Small Cup Downtown","title":"Small Cup","address":"12 Elm St, Salem, OR 97301","appleID":"branch"}]"#)
        #expect(match.query(for: cafe) == "Small Cup Downtown, 12 Elm St, Salem, OR 97301")
        var wrong = cafe
        wrong.address = "12 Elm St, Salem"
        #expect(match.query(for: wrong) != nil)
        #expect(directory("[\(row)]").query(for: wrong) == nil)
        wrong.appleMapsPlaceID = "elsewhere"
        #expect(match.query(for: wrong) == nil)
        wrong = cafe
        wrong.address = "13 Elm St, Salem, OR"
        #expect(match.query(for: wrong) == nil)
    }

    @Test func hiddenIDsStayHiddenAcrossRelaunchNewLocalUUIDAndNewRemoteID() throws {
        let suite = UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let user = UUID()
        let key = try #require(CafePlaceMemory(cafe: cafe, viewer: user, defaults: storage))
        key.remember(.automatic("first"))
        #expect(key.reusable == .automatic("first"))
        key.hide("first")
        var saved = cafe
        saved.remoteCafeId = UUID()
        let reopened = try #require(CafePlaceMemory(cafe: saved, viewer: user, defaults: storage))
        #expect(reopened.isHidden("first"))
        #expect(reopened.reusable == .missing)
        reopened.remember(.automatic("first"))
        #expect(reopened.reusable == .missing)
        reopened.remember(.selection("replacement"))
        #expect(key.reusable == .selection("replacement"))
        #expect(key.isHidden("first"))
        #expect(CafePlaceMemory(cafe: saved, viewer: nil, defaults: storage)?.reusable == nil)
        #expect(CafePlaceMemory(cafe: cafe, viewer: UUID(), defaults: storage)?.reusable == nil)
        var second = cafe
        second.appleMapsPlaceID = "second"
        #expect(CafePlaceMemory(cafe: second, viewer: user, defaults: storage)?.reusable == nil)
        #expect(!String(describing: storage.persistentDomain(forName: suite)).contains("Small Cup"))
    }

    @Test func undoCanRestoreOnlyTheLastLocalChoice() throws {
        let suite = UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let key = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
        key.remember(.automatic("old"))
        key.hide("old")
        key.remember(.selection("pick"))
        let undo = try #require(key.hide("pick"))
        #expect(key.reusable == .missing)
        #expect(undo())
        #expect(key.reusable == .selection("pick"))
        #expect(key.isHidden("old"))
        #expect(!undo())
        let stale = try #require(key.hide("pick"))
        key.remember(.selection("new"))
        #expect(!stale())
        #expect(key.reusable == .selection("new"))
    }

    private func setStoredAutomaticVersion(_ version: Int?, in storage: UserDefaults, suite: String) throws {
        let keys = storage.persistentDomain(forName: suite)?.keys.filter { $0.hasPrefix("cafe.place.v1.") } ?? []
        #expect(keys.count == 1)
        let key = try #require(keys.first)
        let data = try #require(storage.data(forKey: key))
        var record = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        record["automaticVersion"] = version
        storage.set(try JSONSerialization.data(withJSONObject: record), forKey: key)
    }

    @Test func onlyCurrentAutomaticMatchesCanBeReusedEvenAfterUndo() throws {
        for version in [nil, Int.max] {
            let suite = UUID().uuidString
            let storage = try #require(UserDefaults(suiteName: suite))
            defer { storage.removePersistentDomain(forName: suite) }
            let key = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
            let start = Date(timeIntervalSinceReferenceDate: 1_000)
            let rechecked = start.addingTimeInterval(10 * 86400)
            key.remember(.automatic("candidate"), now: start)
            try setStoredAutomaticVersion(version, in: storage, suite: suite)
            #expect(key.reusable(at: rechecked) == nil)
            let undo = try #require(key.hide("candidate"))
            #expect(key.reusable(at: rechecked) == .missing)
            #expect(undo())
            #expect(key.reusable(at: rechecked) == nil)

            key.remember(.automatic("candidate"), now: rechecked)
            #expect(key.reusable(at: rechecked.addingTimeInterval(29 * 86400)) == .automatic("candidate"))
            #expect(key.reusable(at: rechecked.addingTimeInterval(30 * 86400)) == nil)
        }
    }

    @Test func unversionedSelectionsAndFlagsSurviveAutomaticMatchChanges() throws {
        let suite = UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let key = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
        key.hide("rejected")
        key.remember(.selection("chosen"))
        try setStoredAutomaticVersion(nil, in: storage, suite: suite)

        let reopened = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
        reopened.remember(.automatic("late"))
        #expect(reopened.reusable == .selection("chosen"))
        #expect(reopened.isHidden("rejected"))
        let undo = try #require(reopened.hide("chosen"))
        #expect(reopened.reusable == .missing)
        #expect(undo())
        #expect(reopened.reusable == .selection("chosen"))
        #expect(reopened.isHidden("rejected"))
    }

    @Test func lateDetailsCannotOverwriteAnotherSheetsCorrection() throws {
        let suite = UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let key = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
        let oldPick = key.pendingChoice(.selection("older"))
        let oldAutomatic = key.pendingChoice(.automatic("candidate"))
        key.remember(.selection("newer"))
        #expect(oldPick() == .selection("newer"))
        #expect(oldAutomatic() == .selection("newer"))
        #expect(key.reusable == .selection("newer"))

        let pending = key.pendingChoice(.selection("other"))
        key.hide("newer")
        #expect(pending() == .missing)
        #expect(key.reusable == .missing)
        let corrected = key.pendingChoice(.selection("replacement"))
        #expect(key.reusable == .missing)
        #expect(corrected() == .selection("replacement"))
        #expect(key.reusable == .selection("replacement"))
        #expect(key.isHidden("newer"))
    }

    @Test func redisplayDoesNotRenewAnAutomaticMatch() throws {
        let suite = UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let key = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
        let origin = Date()
        key.remember(.automatic("candidate"), now: origin)
        key.remember(.automatic("candidate"), now: origin.addingTimeInterval(29 * 86400))
        #expect(key.reusable(at: origin.addingTimeInterval(29 * 86400)) == .automatic("candidate"))
        #expect(key.reusable(at: origin.addingTimeInterval(30 * 86400)) == nil)
    }

    @Test func staleMatchesCannotFollowReplacedTenantsOrOverrideAnExplicitChoice() throws {
        let suite = UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        let key = try #require(CafePlaceMemory(cafe: cafe, viewer: nil, defaults: storage))
        key.remember(.selection("right"))
        key.remember(.automatic("late"))
        #expect(key.reusable == .selection("right"))
        var other = cafe
        other.name = "Replacement"
        #expect(CafePlaceMemory(cafe: other, viewer: nil, defaults: storage)?.reusable == nil)
        key.hide("right")
        key.remember(.automatic("late"))
        #expect(key.reusable == .missing)
        #expect(CafePlaceLink.automatic("test").submission == nil)
    }
}
#endif
