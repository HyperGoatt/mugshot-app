import Foundation
import CoreFoundation
import CoreGraphics

/// Shared between the native app tests and the isolated service extension.
/// Remote URLs, file paths, user photographs and unreviewed artwork are rejected.
enum MugsyNotificationAttachmentPolicy {
    /// Activity and version-two push artwork share the same family vocabulary.
    /// A family mapping alone does not authorize a remote attachment template.
    private static let poseAssets: [String: String] = [
        "welcomeWave": "MugsyPoseWave",
        "wishlistKeeper": "MugsyNoWishlist",
        "heartKeeper": "MugsyNoFavorites",
        "cafeScout": "MugsyNoCafes",
        "friendsHello": "MugsyNoFriends",
        "carefulBuilder": "MugsyComingSoon",
        "cameraCompanion": "MugsyPoseCamera",
        "journalKeeper": "MugsyPoseJournal",
        "cozyRitual": "MugsyPoseCozy",
        "firstSipCelebration": "MugsyPoseCelebrate",
        "mapExplorer": "MugsyPoseMap",
        "beanKeeper": "MugsyPoseBeans",
        "matchaMaker": "MugsyPoseMatcha",
        "pourOverBarista": "MugsyPosePourOver",
        "takeawayCompanion": "MugsyPoseTakeaway",
        "tasteExplorer": "MugsyPoseTasting",
        "helpfulGuide": "MugsyPoseGuide",
        "quietPause": "MugsyPosePause",
    ]
    private static let familyAssets = [
        "first_memory": "MugsyPoseGuide", "second_memory": "MugsyPoseCelebrate",
        "photo_memory": "MugsyPoseCamera", "repeat_memory": "MugsyPoseCozy",
        "home_memory": "MugsyComingSoon", "weekly_pour": "MugsyPoseJournal",
        "on_this_day": "MugsyNoFavorites", "return_memory": "MugsyPoseWave",
        "nearby": "MugsyPoseMap", "social_digest": "MugsyNoFriends"
    ]
    private static let legacyFamilyAssets = [
        "first_memory": "MugsyPoseWave", "second_memory": "MugsyPoseJournal",
        "photo_memory": "MugsyPoseCamera", "repeat_memory": "MugsyPoseCozy",
        "home_memory": "MugsyPoseBeans", "weekly_pour": "MugsyPoseJournal",
        "on_this_day": "MugsyPoseJournal", "return_memory": "MugsyPoseWave"
    ]
    static let allowedAssets = Set(poseAssets.values)

    static func assetIdentifier(forFamily family: String) -> String? { familyAssets[family] }
    static func assetIdentifier(forPose pose: String) -> String? { poseAssets[pose] }

    static func assetIdentifier(userInfo: [AnyHashable: Any], now: Date = .now,
                                catalog: MugsyNotificationCopyCatalog? = nil) -> String? {
        // Ambiguous mixed envelopes keep the complete original text.
        let mugsy = userInfo["mugshot_mugsy"]
        let reflection = userInfo["mugshot_reflection"]
        guard (mugsy != nil) != (reflection != nil),
              let payload = (mugsy ?? reflection) as? [String: Any],
              isVersion(payload["version"], equalTo: 1),
              let recipient = payload["recipient_id"] as? String, UUID(uuidString: recipient) != nil,
              let occurrence = payload["occurrence_id"] as? String, UUID(uuidString: occurrence) != nil,
              let expires = payload["expires_at"] as? String,
              let expiry = date(from: expires), expiry > now,
              let assetID = payload["asset_id"] as? String, allowedAssets.contains(assetID) else { return nil }
        if isVersion(payload["artwork_version"], equalTo: 3) {
            guard isVersion(payload["copy_version"], equalTo: 2),
                  let id = payload["template_id"] as? String,
                  let bank = catalog ?? MugsyNotificationCopyCatalog.load(version: 2), bank.version == 2,
                  let template = bank.template(id: id), template.asset == assetID else { return nil }
            if reflection != nil {
                let expected = payload["reminder_kind"] as? String == "weekly_reflection" ? "weekly_pour"
                    : payload["reminder_kind"] as? String == "on_this_day" ? "on_this_day" : ""
                guard template.family.rawValue == expected else { return nil }
            }
            return assetID
        }
        if reflection != nil {
            guard isVersion(payload["artwork_version"], equalTo: 2),
                  let kind = payload["reminder_kind"] as? String else { return nil }
            let family: String
            switch kind {
            case "weekly_reflection": family = "weekly_pour"
            case "on_this_day": family = "on_this_day"
            default: return nil
            }
            return assetIdentifier(forFamily: family) == assetID ? assetID : nil
        }
        guard let templateID = payload["template_id"] as? String else { return nil }
        let artworkVersion: Int
        if payload["artwork_version"] == nil {
            artworkVersion = 1
        } else {
            guard isVersion(payload["artwork_version"], equalTo: 2) else { return nil }
            artworkVersion = 2
        }
        guard expectedAsset(for: templateID, artworkVersion: artworkVersion) == assetID else { return nil }
        return assetID
    }

    static func fileName(for assetID: String) -> String? {
        allowedAssets.contains(assetID) ? "\(assetID).png" : nil
    }

    private static func expectedAsset(for templateID: String, artworkVersion: Int) -> String? {
        guard let separator = templateID.lastIndex(of: "_"),
              ["1", "2", "3", "4"].contains(String(templateID[templateID.index(after: separator)...])) else {
            return nil
        }
        let family = String(templateID[..<separator])
        guard legacyFamilyAssets[family] != nil else { return nil }
        return artworkVersion == 2 ? familyAssets[family] : legacyFamilyAssets[family]
    }

    private static func isVersion(_ value: Any?, equalTo expected: Int) -> Bool {
        guard let number = value as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        return number == NSNumber(value: expected)
    }

    /// Alpha registration copied from the immutable native pose catalog. The
    /// square thumbnail keeps all artwork plus a small transparent margin;
    /// the original bundled PNG and expanded notification remain unchanged.
    static func thumbnailClippingRect(for assetID: String) -> CGRect? {
        guard allowedAssets.contains(assetID), let bounds = artworkBounds[assetID] else { return nil }
        let side = min(max(bounds.width, bounds.height) + 0.06, 1)
        return CGRect(x: min(max(bounds.midX - side / 2, 0), 1 - side),
            y: min(max(bounds.midY - side / 2, 0), 1 - side), width: side, height: side)
    }

    private static let artworkBounds: [String: CGRect] = [
        "MugsyPoseWave": CGRect(x: 0.212121, y: 0.300638, width: 0.597289, height: 0.535885),
        "MugsyNoWishlist": CGRect(x: 0.284689, y: 0.300638, width: 0.527113, height: 0.533493),
        "MugsyNoFavorites": CGRect(x: 0.285486, y: 0.302233, width: 0.527911, height: 0.531898),
        "MugsyNoCafes": CGRect(x: 0.283094, y: 0.176236, width: 0.529506, height: 0.658692),
        "MugsyNoFriends": CGRect(x: 0.283094, y: 0.301435, width: 0.528708, height: 0.535088),
        "MugsyComingSoon": CGRect(x: 0.283892, y: 0.200159, width: 0.527113, height: 0.637161),
        "MugsyPoseCamera": CGRect(x: 0.282297, y: 0.299841, width: 0.530303, height: 0.535088),
        "MugsyPoseJournal": CGRect(x: 0.284689, y: 0.301435, width: 0.527911, height: 0.533493),
        "MugsyPoseCozy": CGRect(x: 0.278309, y: 0.169059, width: 0.53429, height: 0.665869),
        "MugsyPoseCelebrate": CGRect(x: 0.246411, y: 0.302233, width: 0.566188, height: 0.524721),
        "MugsyPoseMap": CGRect(x: 0.283892, y: 0.300638, width: 0.529506, height: 0.535088),
        "MugsyPoseBeans": CGRect(x: 0.283094, y: 0.300638, width: 0.522329, height: 0.535885),
        "MugsyPoseMatcha": CGRect(x: 0.284689, y: 0.301435, width: 0.527911, height: 0.533493),
        "MugsyPosePourOver": CGRect(x: 0.271132, y: 0.300638, width: 0.541467, height: 0.535088),
        "MugsyPoseTakeaway": CGRect(x: 0.284689, y: 0.302233, width: 0.527113, height: 0.532695),
        "MugsyPoseTasting": CGRect(x: 0.283892, y: 0.301435, width: 0.528708, height: 0.53429),
        "MugsyPoseGuide": CGRect(x: 0.282297, y: 0.299841, width: 0.527911, height: 0.535088),
        "MugsyPosePause": CGRect(x: 0.282297, y: 0.301435, width: 0.530303, height: 0.531898),
    ]

    private static func date(from value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let result = formatter.date(from: value) { return result }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: value)
    }
}

/// The extension and expiry callback can race. Whichever completes first owns
/// the handler. No lock is held while invoking system code.
final class MugsyNotificationCompletionGate<Content> {
    private let lock = NSLock()
    private let fallback: Content
    private var handler: ((Content) -> Void)?

    init(fallback: Content, handler: @escaping (Content) -> Void) {
        self.fallback = fallback
        self.handler = handler
    }

    @discardableResult
    func finish(_ content: Content? = nil) -> Bool {
        lock.lock()
        let completion = handler
        handler = nil
        lock.unlock()
        guard let completion else { return false }
        completion(content ?? fallback)
        return true
    }
}
