import Foundation
import XCTest
@testable import testMugshot

final class MugsySmartReminderTests: XCTestCase {
    func testReviewedV2BankLoadsExactly500LoggingAnd8Reflections() throws {
        let data = try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "mugsy-copy-v2", withExtension: "json")))
        let bank = try MugsyNotificationCopyCatalog(data: data)
        XCTAssertEqual(bank.version, 2)
        XCTAssertEqual(bank.templates.count, 508)
        XCTAssertEqual(bank.templates.filter { $0.family == .weeklyPour || $0.family == .onThisDay }.count, 8)
        XCTAssertEqual(bank.templates.filter { $0.family != .weeklyPour && $0.family != .onThisDay }.count, 500)
    }

    func testAllV2AttachmentsRequireExactReviewedTemplateAndAsset() throws {
        let bank = try loadBank()
        for template in bank.templates {
            var payload: [String: Any] = ["version": 1, "artwork_version": 3, "copy_version": 2,
                "recipient_id": UUID().uuidString, "occurrence_id": UUID().uuidString,
                "expires_at": "2030-01-01T00:00:00Z", "template_id": template.id, "asset_id": template.asset]
            XCTAssertEqual(MugsyNotificationAttachmentPolicy.assetIdentifier(userInfo: ["mugshot_mugsy": payload], catalog: bank), template.asset)
            payload["asset_id"] = template.asset == "MugsyPoseWave" ? "MugsyPoseJournal" : "MugsyPoseWave"
            XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(userInfo: ["mugshot_mugsy": payload], catalog: bank))
            payload["asset_id"] = template.asset; payload["template_id"] = template.id + "_unreviewed"
            XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(userInfo: ["mugshot_mugsy": payload], catalog: bank))
        }
    }

    func testLoggingUsesNinetyDayExactAndThirtyDayAngleCooldowns() throws {
        let source = try bankData()
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: source) as? [String: Any])
        var rows = try XCTUnwrap(object["templates"] as? [[String: Any]])
        let original = try MugsyNotificationCopyCatalog(data: source)
        let first = try XCTUnwrap(original.templates.first { $0.family == .returnMemory && $0.occasionID == nil })
        let second = try XCTUnwrap(original.templates.first { $0.family == .returnMemory && $0.occasionID == nil && $0.angle == first.angle && $0.id != first.id })
        for index in rows.indices where rows[index]["family"] as? String == "return_memory" {
            if rows[index]["id"] as? String != first.id && rows[index]["id"] as? String != second.id {
                rows[index]["requires"] = ["return_eligible", "photo_interest"]
            }
        }
        object["templates"] = rows
        let bank = try MugsyNotificationCopyCatalog(data: JSONSerialization.data(withJSONObject: object))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func choose(_ days: Double, additional: [MugsyNotificationCopyUse] = []) -> MugsyNotificationCopyTemplate? {
            bank.select(family: .returnMemory, facts: ["return_eligible"],
                recentUses: [.init(templateID: first.id, usedAt: now.addingTimeInterval(-days * 86400))] + additional,
                now: now, rotationKey: "fixture")
        }
        XCTAssertNil(choose(29), "A shared angle is unavailable for thirty days")
        XCTAssertEqual(choose(31)?.id, second.id, "An unused exact variant can return after its angle cooldown")
        XCTAssertEqual(choose(90, additional: [.init(templateID: second.id, usedAt: now.addingTimeInterval(-89 * 86400))])?.id, first.id)
        let reflections = bank.templates.filter { $0.family == .weeklyPour }.map {
            MugsyNotificationCopyUse(templateID: $0.id, usedAt: now.addingTimeInterval(-29 * 86400))
        }
        XCTAssertNotNil(bank.select(family: .weeklyPour, facts: ["eligible_week"], recentUses: reflections, now: now, rotationKey: "fixture"))
    }

    func testOccasionSelectionIsExplicitAndPrefersEligibleOccasionCopy() throws {
        let bank = try loadBank()
        let generic = bank.select(family: .returnMemory, facts: ["return_eligible"], recentUses: [], now: .now, rotationKey: "fixture")
        XCTAssertNil(generic?.occasionID)
        let seasonal = bank.select(family: .returnMemory, facts: ["return_eligible"], recentUses: [], now: .now,
            rotationKey: "fixture", activeOccasionIDs: ["new_year"])
        XCTAssertEqual(seasonal?.occasionID, "new_year")
    }

    func testCalendarUsesExplicitRegionAndFourthThursdayWithoutTimezoneInference() throws {
        let data = try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "mugsy-occasions-v1", withExtension: "json")))
        let calendar = try JSONDecoder().decode(MugsyOccasionCatalog.self, from: data)
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-26T12:00:00Z"))
        XCTAssertTrue(calendar.matching(date: date, regionCode: "US").contains { $0.id == "us_thanksgiving" })
        XCTAssertFalse(calendar.matching(date: date, regionCode: nil).contains { $0.id == "us_thanksgiving" })
        let nextYear = try XCTUnwrap(ISO8601DateFormatter().date(from: "2027-11-25T12:00:00Z"))
        XCTAssertTrue(calendar.matching(date: nextYear, regionCode: "US").contains { $0.id == "us_thanksgiving" })
        let wrongThursday = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-19T12:00:00Z"))
        XCTAssertFalse(calendar.matching(date: wrongThursday, regionCode: "US").contains { $0.id == "us_thanksgiving" })
    }

    func testActivityUsesChosenV2ArtworkAndRejectsMismatchedSnapshot() throws {
        let bank = try loadBank(), owner = UUID()
        let template = try XCTUnwrap(bank.templates.first { $0.family == .returnMemory && $0.asset != "MugsyPoseWave" })
        var reminder = ActivityInboxReminder(source: .mugsy, occurrenceID: UUID(), recipientID: owner,
            deepLink: "mugshot://mugsy/log", expiresAt: .distantFuture, family: template.family.rawValue,
            weekEnd: nil, memoryID: nil, inboxKey: "fixture", templateID: template.id,
            copyVersion: 2, catalogVersion: 2, assetID: template.asset)
        XCTAssertEqual(reminder.artworkAsset(catalog: bank), template.asset)
        reminder.assetID = "../../private.png"
        XCTAssertNil(reminder.artworkAsset(catalog: bank))
        reminder.catalogVersion = 1
        XCTAssertEqual(reminder.artworkAsset(catalog: bank), "MugsyPoseWave")
    }

    private func bankData() throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.main.url(forResource: "mugsy-copy-v2", withExtension: "json")))
    }

    func testCustomBundleLoadsRemainUncachedAndRejectChangedInvalidData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MugsyCatalog-" + UUID().uuidString + ".bundle")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let info: [String: String] = ["CFBundleIdentifier": "test.mugsy." + UUID().uuidString,
            "CFBundleName": "MugsyCatalogFixture", "CFBundlePackageType": "BNDL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: directory.appendingPathComponent("Info.plist"))
        let file = directory.appendingPathComponent("mugsy-copy-v2.json")
        try bankData().write(to: file)
        let bundle = try XCTUnwrap(Bundle(url: directory))
        XCTAssertEqual(MugsyNotificationCopyCatalog.load(version: 2, bundle: bundle)?.templates.count, 508)
        try Data("{\"version\":99}".utf8).write(to: file)
        XCTAssertNil(MugsyNotificationCopyCatalog.load(version: 2, bundle: bundle))
        XCTAssertNil(MugsyNotificationCopyCatalog.load(version: 99, bundle: bundle))
    }
    private func loadBank() throws -> MugsyNotificationCopyCatalog { try .init(data: bankData()) }
}
