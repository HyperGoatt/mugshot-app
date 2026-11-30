import Foundation
import XCTest
@testable import testMugshot

final class MugsyNotificationCreativeTests: XCTestCase {
    func testBundledRegistryHasReviewedCopyAndValidNativePoses() throws {
        let catalog = try XCTUnwrap(MugsyNotificationCopyCatalog.load())
        XCTAssertEqual(catalog.templates.count, 32)
        XCTAssertEqual(catalog.version, 1)
        XCTAssertEqual(catalog.locale, "en")
        for template in catalog.templates {
            let pose = try XCTUnwrap(MugsyCatalogPose(rawValue: template.pose))
            XCTAssertEqual(pose.assetName, template.asset)
            XCTAssertTrue(MugsyNotificationAttachmentPolicy.allowedAssets.contains(template.asset))
            XCTAssertEqual(MugsyNotificationAttachmentPolicy.assetIdentifier(forFamily: template.family.rawValue), template.asset)
        }
        XCTAssertTrue(catalog.templates.contains(MugsyNotificationCopyCatalog.previewSecondMemory))
    }

    func testExtensionContainsOnlyApprovedArtworkResources() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let bundle = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("MugshotNotificationService.appex")))
        let extensionInfo = try XCTUnwrap(bundle.infoDictionary?["NSExtension"] as? [String: Any])
        XCTAssertEqual(extensionInfo["NSExtensionPointIdentifier"] as? String, "com.apple.usernotifications.service")
        for asset in MugsyNotificationAttachmentPolicy.allowedAssets {
            let file = try XCTUnwrap(bundle.url(forResource: asset, withExtension: "png"))
            XCTAssertEqual(Array(try Data(contentsOf: file).prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        }
        let pngs = Set((bundle.urls(forResourcesWithExtension: "png", subdirectory: nil) ?? [])
            .map { $0.deletingPathExtension().lastPathComponent })
        XCTAssertEqual(pngs, MugsyNotificationAttachmentPolicy.allowedAssets)
    }

    func testCopyRequiresTruthAndStopsWhenRecentVariantsAreExhausted() throws {
        let catalog = try XCTUnwrap(MugsyNotificationCopyCatalog.load())
        let now = Date(timeIntervalSince1970: 1_795_608_000)
        let recent = catalog.templates.filter { $0.family == .repeatMemory }.map {
            MugsyNotificationCopyUse(templateID: $0.id, usedAt: now.addingTimeInterval(-86400))
        }
        XCTAssertNil(catalog.select(family: .repeatMemory, facts: [], recentUses: [], now: now, rotationKey: "fixture"))
        XCTAssertNil(catalog.select(family: .repeatMemory, facts: ["repeat_available"], recentUses: recent, now: now, rotationKey: "fixture"))
        XCTAssertNotNil(catalog.select(family: .repeatMemory, facts: ["repeat_available"], recentUses: [], now: now, rotationKey: "fixture"))
    }

    func testExpiryAndProcessingCallCompletionOnce() {
        var values: [String] = []
        let completion = MugsyNotificationCompletionGate(fallback: "original") { values.append($0) }
        XCTAssertTrue(completion.finish())
        XCTAssertFalse(completion.finish("artwork"))
        XCTAssertEqual(values, ["original"])
    }
}

extension MugsyNotificationCreativeTests {
    func testThumbnailFramingPreservesEveryApprovedNativePose() throws {
        for asset in MugsyNotificationAttachmentPolicy.allowedAssets {
            let pose = try XCTUnwrap(MugsyCatalogPose.allCases.first { $0.assetName == asset })
            let rect = try XCTUnwrap(MugsyNotificationAttachmentPolicy.thumbnailClippingRect(for: asset))
            XCTAssertTrue(CGRect(x: 0, y: 0, width: 1, height: 1).contains(rect))
            XCTAssertTrue(rect.contains(pose.artworkBounds), "\(asset) must retain complete alpha bounds")
            XCTAssertEqual(rect.width, rect.height, accuracy: 0.000001)
            XCTAssertLessThan(rect.width, 0.85)
        }
        XCTAssertNil(MugsyNotificationAttachmentPolicy.thumbnailClippingRect(for: "../../private.png"))
        XCTAssertEqual(MugsyNotificationAttachmentPolicy.assetIdentifier(forFamily: "nearby"), "MugsyPoseMap")
        XCTAssertEqual(MugsyNotificationAttachmentPolicy.assetIdentifier(forFamily: "social_digest"), "MugsyNoFriends")
        XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(forFamily: "unknown"))
    }

    func testInvalidPathsTemplatesAndMixedEnvelopesKeepTheTextFallback() {
        for value in ["../../private", "https://example.invalid/art.png", "/tmp/MugsyPoseGuide", "MugsyPoseGuide.png"] {
            let payload = attachmentPayload(template: "first_memory_1", asset: value)
            XCTAssertNil(attachmentAsset(payload))
            XCTAssertNil(MugsyNotificationAttachmentPolicy.fileName(for: value))
        }
        for template in ["first_memory_0", "first_memory_5", "unknown_1", "nearby_1", "social_digest_1"] {
            XCTAssertNil(attachmentAsset(attachmentPayload(template: template, asset: "MugsyPoseGuide")))
        }
        var expired = attachmentPayload(template: "first_memory_1", asset: "MugsyPoseGuide")
        expired["expires_at"] = ISO8601DateFormatter().string(from: attachmentNow)
        XCTAssertNil(attachmentAsset(expired))
        var malformed = attachmentPayload(template: "first_memory_1", asset: "MugsyPoseGuide")
        malformed["version"] = true
        XCTAssertNil(attachmentAsset(malformed))
        let valid = attachmentPayload(template: "weekly_pour_1", asset: "MugsyPoseJournal")
        var reflection = valid; reflection["reminder_kind"] = "weekly_reflection"
        XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(
            userInfo: ["mugshot_mugsy": valid, "mugshot_reflection": reflection], now: attachmentNow))
    }

    func testVersionTwoArtworkMatchesEveryReviewedFamily() {
        let families = [
            "first_memory": "MugsyPoseGuide", "second_memory": "MugsyPoseCelebrate",
            "photo_memory": "MugsyPoseCamera", "repeat_memory": "MugsyPoseCozy",
            "home_memory": "MugsyComingSoon", "weekly_pour": "MugsyPoseJournal",
            "on_this_day": "MugsyNoFavorites", "return_memory": "MugsyPoseWave"
        ]
        for (family, asset) in families {
            for variant in 1...4 {
                let payload = attachmentPayload(template: "\(family)_\(variant)", asset: asset)
                XCTAssertEqual(attachmentAsset(payload), asset, "\(family) variant \(variant)")
                var mismatch = payload
                mismatch["asset_id"] = asset == "MugsyPoseCamera" ? "MugsyPoseWave" : "MugsyPoseCamera"
                XCTAssertNil(attachmentAsset(mismatch))
            }
        }
    }

    func testLegacyArtworkKeepsItsExactMappingAndUnknownVersionsFallBack() {
        var legacy = attachmentPayload(template: "second_memory_1", asset: "MugsyPoseJournal")
        legacy.removeValue(forKey: "artwork_version")
        XCTAssertEqual(attachmentAsset(legacy), "MugsyPoseJournal")
        legacy["asset_id"] = "MugsyPoseCelebrate"
        XCTAssertNil(attachmentAsset(legacy))
        var unknown = attachmentPayload(template: "weekly_pour_1", asset: "MugsyPoseJournal")
        unknown["artwork_version"] = 99
        XCTAssertNil(attachmentAsset(unknown))
        unknown["artwork_version"] = "2"
        XCTAssertNil(attachmentAsset(unknown))
        unknown.removeValue(forKey: "artwork_version")
        XCTAssertEqual(attachmentAsset(unknown), "MugsyPoseJournal")
    }

    func testReflectionArtworkValidatesItsOwnEnvelopeAndFallsBackSafely() {
        for (kind, asset) in ["weekly_reflection": "MugsyPoseJournal", "on_this_day": "MugsyNoFavorites"] {
            var payload = attachmentPayload(template: "unused", asset: asset)
            payload.removeValue(forKey: "template_id")
            payload["reminder_kind"] = kind
            XCTAssertEqual(MugsyNotificationAttachmentPolicy.assetIdentifier(
                userInfo: ["mugshot_reflection": payload], now: attachmentNow), asset)
            payload["asset_id"] = "MugsyPoseCamera"
            XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(
                userInfo: ["mugshot_reflection": payload], now: attachmentNow))
        }
        var payload = attachmentPayload(template: "weekly_pour_1", asset: "MugsyPoseJournal")
        payload["reminder_kind"] = "weekly_reflection"
        payload["expires_at"] = "2020-01-01T00:00:00Z"
        XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(userInfo: ["mugshot_reflection": payload], now: attachmentNow))
        payload["expires_at"] = "invalid"
        XCTAssertNil(MugsyNotificationAttachmentPolicy.assetIdentifier(userInfo: ["mugshot_reflection": payload], now: attachmentNow))
    }

    private var attachmentNow: Date { Date(timeIntervalSince1970: 1_795_608_000) }
    private func attachmentPayload(template: String, asset: String) -> [String: Any] {
        ["version": 1, "artwork_version": 2, "recipient_id": UUID().uuidString,
         "occurrence_id": UUID().uuidString, "template_id": template, "asset_id": asset,
         "expires_at": ISO8601DateFormatter().string(from: attachmentNow.addingTimeInterval(300))]
    }
    private func attachmentAsset(_ payload: [String: Any]) -> String? {
        MugsyNotificationAttachmentPolicy.assetIdentifier(userInfo: ["mugshot_mugsy": payload], now: attachmentNow)
    }
}
