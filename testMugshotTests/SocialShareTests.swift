#if DEBUG
import Foundation
import Testing
import UniformTypeIdentifiers
import UIKit
@testable import testMugshot

struct SocialShareTests {
    private let reel = "https://www.instagram.com/reel/Ab_7-d/?igsh=private#fragment"
    private let short = "https://www.tiktok.com/t/ZTY42/?share_id=private"
    private let caption = "Maple latte\n2 shots espresso\n15 ml maple syrup\nStir over ice."

    @Test func recognizedSourcesStripTrackingAndRefuseUnrelatedPages() {
        #expect(SocialPostLink(reel)?.url.absoluteString == "https://www.instagram.com/reel/Ab_7-d")
        #expect(SocialPostLink(short)?.isShort == true)
        #expect(SocialPostLink("https://vm.tiktok.com/Zabcde/")?.platform == .tiktok)
        #expect(SocialPostLink("https://vt.tiktok.com/Zabcde/")?.isShort == true)
        #expect(SocialPostLink("https://tiktok.com/@cup.1/photo/12345")?.isShort == false)
        #expect(SocialPostLink("https://www.instagram.com/share/reel/Abc7")?.isShort == true)
        #expect(SocialPostLink("https://m.instagram.com/p/Abc77/")?.platform == .instagram)
        for link in [
            "http://www.instagram.com/p/hi", "https://reader@instagram.com/p/hi",
            "https://instagram.com:8080/reel/abc", "https://tiktok.com/@cup",
            "https://instagram.com/accounts/login", "https://example.org/tiktok.com/t/Z",
            "https://subdomain.instagram.com/p/hi", "https://www.instagram.com/p/%2Fprivate",
            "https://instagram.com.example.org/reel/abc", "https://www.tiktok.com/t//invalid",
            "https://www.tiktok.com/@joe/video/NaN", "https://instagram.com/reel/abc/extra"
        ] { #expect(SocialPostLink(link) == nil) }
    }

    @MainActor @Test func readsWhatTheHostSuppliesAndKeepsOnlyASafeObservation() async throws {
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: caption)
        item.attachments = [
            NSItemProvider(object: try #require(NSURL(string: reel))),
            NSItemProvider(object: caption as NSString),
            NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier),
            NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier),
            NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier)
        ]
        let intake = await SocialShareInput.read([item])
        #expect(intake.link?.platform == .instagram)
        #expect(intake.caption == caption)
        #expect(intake.observation.attributed)
        #expect(intake.observation.plainText)
        #expect(intake.observation.url)
        #expect(intake.observation.imageCount == 2)
        #expect(intake.observation.movieCount == 1)
        #expect(intake.observation.textSize == .short)
        let encoded = String(decoding: try JSONEncoder().encode(intake.observation), as: UTF8.self)
        for sensitive in ["private","https","Maple","Ab_7","espresso","fragment"] {
            #expect(!encoded.contains(sensitive))
        }
    }

    @MainActor @Test func embeddedLinkAndURLOnlyAreDifferentFromCaptions() async throws {
        let item = NSExtensionItem()
        item.attachments = [NSItemProvider(object: short as NSString)]
        let bare = await SocialShareInput.read([item])
        #expect(bare.link?.platform == .tiktok)
        #expect(bare.observation.textSize == .none)
        #expect(bare.caption.isEmpty)
        item.attributedContentText = NSAttributedString(string: caption + "\n" + short)
        let withText = await SocialShareInput.read([item])
        #expect(withText.caption == caption)
        #expect(withText.observation.textSize == .short)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let ambiguous = await SocialShareInput.read([item])
        #expect(ambiguous.link == nil)
        #expect(ambiguous.observation.multipleLinks)
    }

    @MainActor @Test func aProviderThatNeverReturnsCannotBlockTheSheet() async {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { _ in nil }
        let item = NSExtensionItem()
        item.attachments = [provider]
        let intake = await SocialShareInput.read([item], timeout: 0.05)
        #expect(intake.observation.incomplete)
        #expect(intake.caption.isEmpty)
    }

    @Test func temporaryCheckRequiresOptInAndRejectsLateOrRepeatedCallbacks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SocialShareCheck(root: root)
        let start = Date()
        try store.configure([], now: start)
        #expect(store.active(at: start) == nil)
        try store.configure(["--check-social-shares"], now: start)
        let session = try #require(store.active(at: start))
        let example = SocialShareCheck.Record(observation: .init(platform: .tiktok, url: true))
        let id = UUID()
        let folder = root.appendingPathComponent(session.id.uuidString)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try store.record(example, id: id, session: session, now: start)
        try store.record(example, id: id, session: session, now: start)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files == [id.uuidString + ".json"])
        let data = try Data(contentsOf: folder.appendingPathComponent(files[0]))
        let contents = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(contents["simulator"] as? Bool == example.simulator)
        #expect(Set(contents.keys) == ["simulator", "record"])
        #expect(store.active(at: start.addingTimeInterval(1800)) == nil)
        #expect(store.active(at: start.addingTimeInterval(-100)) == nil)
        #expect(throws: RecipeImportError.self) {
            try store.record(example, id: UUID(), session: session, now: start.addingTimeInterval(1801))
        }
        try store.configure(["--check-social-shares"], now: start)
        #expect(throws: RecipeImportError.self) { try store.record(example, id: UUID(), session: session, now: start) }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        try store.configure(["--end-share-check"], now: start)
        #expect(!FileManager.default.fileExists(atPath: root.path))
        try store.configure(["--check-social-shares"], now: start)
        try store.configure([], now: start.addingTimeInterval(86_400))
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }
}
#endif
