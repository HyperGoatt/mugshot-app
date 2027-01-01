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

    @MainActor @Test func doneCanLeaveAsSoonAsTheRequestIsOnDiskAndOnlyItsOwnSheetCanUndo() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let item = NSExtensionItem()
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: short)))]
        let input = await SocialShareInput.read([item])
        let direct = try #require(input.freshPost())
        let first = try SocialShareHandoff.begin(direct.link, host: direct.host, owner: "guest", inbox: inbox)
        #expect(first.ownsRequest && first.ticket.media == .preview)
        #expect(first.ticket.action == .whenReady && first.ticket.readOnDevice == true)
        #expect(first.ticket.source == "https://www.tiktok.com/t/ZTY42")
        // Done closes the extension without another write. Reopen from a fresh inbox.
        let reopened = RecipeInbox(root: inbox.root)
        #expect(try reopened.socialReport(owner: "guest").tickets == [first.ticket])
        let duplicate = try SocialShareHandoff.begin(direct.link, host: nil, owner: "guest", inbox: inbox)
        #expect(duplicate.ticket == first.ticket && !duplicate.ownsRequest)
        #expect(throws: RecipeImportError.self) { try duplicate.undo(in: inbox) }
        try first.undo(in: inbox)
        #expect(try reopened.socialReport(owner: "guest").tickets.isEmpty)
        #expect(throws: RecipeImportError.self) {
            _ = try first.record(.init(findings: .init(), stage: .video), in: inbox)
        }
        #expect(try reopened.socialReport(owner: "guest").tickets.isEmpty)
    }

    @Test func aCaptionSurvivesImmediateDoneAndStaleUndoCannotClearNewerWork() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/421"
        let link = try #require(SocialPostLink(source))
        let first = try SocialShareHandoff.begin(link, host: nil, owner: "guest", inbox: inbox)
        var findings = SocialReader.read(source: source, caption: caption)
        findings.credit = SocialPreviewCredit(request: link, original: source, resolved: source)
        let early = try first.record(.init(findings: findings, stage: .caption), in: inbox)
        #expect(early.ownsRequest && early.ticket.media == .preview)
        #expect(early.ticket.findings.recipes.first?.drink.name == "Maple latte")
        #expect(early.ticket.findings.recipes.first?.sourceText == "")
        #expect(throws: RecipeImportError.self) { try first.undo(in: inbox) }
        let full = try early.record(.init(findings: findings, stage: .video), in: inbox)
        #expect(full.ticket.media == nil && full.ticket.action == .whenReady)
        #expect(full.ticket.completed.isEmpty && !full.ticket.isFinished)
        #expect(try inbox.socialReport(owner: "guest").tickets == [full.ticket])
        try inbox.activate("user." + UUID().uuidString)
        #expect(throws: RecipeImportError.self) { try full.undo(in: inbox) }
        try inbox.activate("guest")
        try full.undo(in: inbox)
        #expect(try inbox.socialReport(owner: "guest").tickets.isEmpty)
    }

    @Test func automaticHandoffPreservesAnEarlierBookmarkAndNeverOffersToUndoIt() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let link = try #require(SocialPostLink(reel))
        var bookmark = SocialTicket(owner: "guest", source: reel, findings: .init())
        bookmark.confirm(.linkOnly)
        let saved = try inbox.submitSocial(bookmark)
        let repeated = try SocialShareHandoff.begin(link, host: nil, owner: "guest", inbox: inbox)
        #expect(!repeated.ownsRequest && repeated.ticket == saved)
        #expect(throws: RecipeImportError.self) { try repeated.undo(in: inbox) }
        #expect(try inbox.socialReport(owner: "guest").tickets == [saved])
    }

    @Test func aliasCannotTakeOwnershipOfAnEarlierReviewOrDeleteIt() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/823"
        var original = SocialTicket(owner: "guest", source: source,
                                    findings: SocialReader.read(source: source, caption: caption))
        original.confirm(.review)
        let prior = try inbox.submitSocial(original)
        let alias = try #require(SocialPostLink(short))
        let created = try SocialShareHandoff.begin(alias, host: nil, owner: "guest", inbox: inbox)
        var facts = SocialReader.read(source: created.ticket.source, caption: caption)
        facts.credit = SocialPreviewCredit(request: alias, original: short, resolved: source)
        let reused = try created.record(.init(findings: facts, stage: .caption), in: inbox)
        #expect(!reused.ownsRequest && reused.ticket == prior)
        #expect(throws: RecipeImportError.self) { try reused.undo(in: inbox) }
        #expect(throws: RecipeImportError.self) {
            _ = try created.record(.init(findings: facts, stage: .video), in: inbox)
        }
        #expect(try inbox.socialReport(owner: "guest").tickets == [prior])
    }

    @Test func shortLinkCanFinishAStillPendingOriginalWithoutStartingAnotherDraft() throws {
        guard SocialDeviceReader.enabled else { return }
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/844"
        let canonical = try #require(SocialPostLink(source))
        let first = try SocialShareHandoff.begin(canonical, host: nil, owner: "guest", inbox: inbox)
        var facts = SocialReader.read(source: source, caption: caption)
        facts.credit = SocialPreviewCredit(request: canonical, original: source, resolved: source)
        let preview = try first.record(.init(findings: facts, stage: .caption), in: inbox)
        let alias = try #require(SocialPostLink(short))
        let repeatShare = try SocialShareHandoff.begin(alias, host: nil, owner: "guest", inbox: inbox)
        let credit = try #require(SocialPreviewCredit(request: alias, original: short, resolved: source))
        let pending = try repeatShare.record(.init(findings: .init(credit: credit), stage: .caption), in: inbox)
        #expect(!pending.ownsRequest && pending.ticket.id == preview.ticket.id)
        #expect(pending.pendingRead(in: inbox)?.link == canonical)
        let result = try pending.record(.init(findings: facts, stage: .video), in: inbox)
        #expect(!result.ownsRequest && result.pendingRead(in: inbox) == nil)
        let choice = try #require(result.ticket.sheetSelection(offering: false))
        let saved = try result.commit(choice, in: inbox)
        #expect(saved.ticket.confirmed.count == 1)
        #expect(try inbox.socialReport(owner: "guest").tickets == [saved.ticket])
    }

    @Test func senderWarningSurvivesDoneWithoutStoringTheOriginalCaption() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/741"
        let link = try #require(SocialPostLink(source))
        let host = SocialHostEvidence(caption: "External use only\nPRIVATE_SAMPLE_NOTE", evidence: [], incomplete: false)
        let queued = try SocialShareHandoff.begin(link, host: host, owner: "guest", inbox: inbox)
        #expect(queued.ticket.senderRejections.recipes)
        let data = try JSONEncoder().encode(queued.ticket)
        #expect(!String(decoding: data, as: UTF8.self).contains("PRIVATE_SAMPLE_NOTE"))
        var facts = SocialReader.read(source: source, caption: caption)
        facts.credit = SocialPreviewCredit(request: link, original: source, resolved: source)
        let final = try queued.record(.init(findings: facts, stage: .video), in: inbox)
        #expect(final.ticket.findings.recipes.isEmpty)
        #expect(final.ticket.readyIDs(automatic: true).isEmpty)
        #expect(final.ticket.media == nil && final.ticket.action == .linkOnly)
    }

    @MainActor @Test func optionalTextCannotHoldARecognizedLinkForTheFullProviderTimeout() async throws {
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        provider.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { _ in nil }
        let item = NSExtensionItem()
        item.attachments = [provider]
        let began = ProcessInfo.processInfo.systemUptime
        let input = await SocialShareInput.read([item], quickReceipt: true)
        #expect(ProcessInfo.processInfo.systemUptime - began < 1.5)
        #expect(input.freshPost()?.link == SocialPostLink(reel))
        #expect(input.observation.incomplete)
    }

    @Test func assistedSheetStagesOnlyForAnOptedInOwnerAndUndoRemovesStagedEvidence() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let owner = "user." + UUID().uuidString
        let version = UUID()
        try inbox.activate(owner)
        let source = "https://www.tiktok.com/@fixture/video/754"
        let link = try #require(SocialPostLink(source))
        let local = try SocialShareHandoff.begin(link, host: nil, owner: owner, inbox: inbox)
        #expect(local.ticket.assistVersion == nil)
        try inbox.setAssist(.init(version: version), owner: owner)
        #expect(inbox.evidenceDelivery(for: local.ticket) == nil)
        try local.undo(in: inbox)
        let fresh = try SocialShareHandoff.begin(link, host: nil, owner: owner, inbox: inbox)
        guard SocialTicket.analysisPilot else {
            #expect(fresh.ticket.assistVersion == nil)
            try fresh.undo(in: inbox)
            return
        }
        #expect(fresh.ticket.assistVersion == version)
        var facts = SocialReader.read(source: source, caption: caption)
        facts.credit = SocialPreviewCredit(request: link, original: source, resolved: source)
        var result = SocialPostReader.Reading(findings: facts, stage: .video)
        let pending = try fresh.record(result, in: inbox)
        #expect(pending.ticket.media == .preview && !pending.ticket.awaitingAssist)
        let packet = [SocialReadingInput(kind: "caption", position: 0, text: "Synthetic excerpt")]
        let credit = try #require(facts.credit)
        result.packetProof = try SocialAssistState.proof(packet)
        try inbox.stageEvidence(packet, for: pending.ticket, credit: credit)
        let queued = try pending.record(result, in: inbox)
        #expect(queued.ticket.media == nil && queued.ticket.assistState == .ready)
        #expect(queued.ticket.readyIDs(automatic: true).isEmpty)
        let (staged, url) = try inbox.assistPacket(queued.ticket)
        #expect(staged.evidence == packet && staged.job == queued.ticket.assistJob)
        #expect(FileManager.default.fileExists(atPath: url.path))
        try queued.undo(in: inbox)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(throws: RecipeImportError.self) { try inbox.stageEvidence(packet, for: pending.ticket, credit: credit) }
        #expect(try inbox.socialReport(owner: owner).tickets.isEmpty)
    }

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

    @MainActor @Test func readsAPreviewSuppliedByTheHostEvenWithoutAnImageAttachment() async throws {
        let item = NSExtensionItem()
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }
        provider.previewImageHandler = { finish, _, _ in finish?(image as NSData, nil) }
        item.attachments = [provider]
        let input = await SocialShareInput.read([item])
        #expect(input.images.isEmpty && input.observation.imageCount == 0)
        let preview = try #require(await input.hostPreview())
        #expect(UIImage(data: preview) != nil)
        item.attributedContentText = NSAttributedString(string: short)
        let ambiguous = await SocialShareInput.read([item])
        #expect(await ambiguous.hostPreview() == nil)
    }

    @MainActor @Test func droppedSlidesAndMultipleFilmsCannotAppearComplete() async {
        let item = NSExtensionItem()
        let slides = (0..<11).map { _ in NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier) }
        item.attachments = Array(slides.prefix(10))
        let complete = await SocialShareInput.read([item])
        #expect(!complete.observation.incomplete)
        item.attachments = slides
        let overLimit = await SocialShareInput.read([item])
        #expect(overLimit.observation.imageCount == 11)
        #expect(overLimit.observation.incomplete)
        item.attachments = (0..<2).map { _ in NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier) }
        let twoMovies = await SocialShareInput.read([item])
        #expect(twoMovies.observation.movieCount == 2)
        #expect(twoMovies.observation.incomplete)
    }

    @MainActor @Test func slideLoadingIsBoundedEvenIfAHostNeverResponds() async throws {
        let provider = NSItemProvider()
        provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier, fileOptions: [], visibility: .all) { _ in nil }
        let start = ProcessInfo.processInfo.systemUptime
        let stalled = await SocialShareInput.image(provider, until: start + 0.05)
        #expect(stalled == nil)
        #expect(ProcessInfo.processInfo.systemUptime - start < 1)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        let available = NSItemProvider(object: image)
        let bytes = await SocialShareInput.image(available, until: ProcessInfo.processInfo.systemUptime + 2)
        #expect(UIImage(data: try #require(bytes)) != nil)
        let expired = await SocialShareInput.image(available, until: start)
        #expect(expired == nil)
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

    @MainActor @Test func aMissingURLDoesNotTurnASiblingIntoAStandalonePlace() async throws {
        let note = "Personal note for next week"
        let text = NSItemProvider(object: note as NSString)
        let missing = NSItemProvider()
        missing.suggestedName = "Private document"
        missing.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        let picture = NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier)
        let item = NSExtensionItem()
        for attachments in [[text, missing], [missing, text, picture]] {
            item.attachments = attachments
            item.attributedTitle = NSAttributedString(string: "Private title")
            let input = await SocialShareInput.read([item])
            #expect(input.observation.incomplete && input.observation.urlOffered && !input.observation.url)
            #expect(input.needsURLRetry)
            #expect(input.link == nil && input.firstURL == nil)
            #expect(input.texts.isEmpty && input.caption.isEmpty && input.title.isEmpty)
            #expect(input.images.isEmpty && input.suggestedName == nil)
            #expect(input.observation.imageCount == attachments.count - 2)
        }
        let stalled = NSItemProvider()
        stalled.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { _ in nil }
        item.attributedContentText = NSAttributedString(string: note)
        item.attachments = [stalled]
        let timeout = await SocialShareInput.read([item], timeout: 0.05)
        #expect(timeout.needsURLRetry && timeout.observation.incomplete && timeout.texts.isEmpty && timeout.caption.isEmpty)

        item.attributedTitle = nil
        item.attributedContentText = nil
        item.attachments = [text]
        let standalone = await SocialShareInput.read([item])
        #expect(!standalone.needsURLRetry && standalone.texts == [note] && standalone.caption == note)
        item.attachments = [picture]
        let screenshot = await SocialShareInput.read([item])
        #expect(!screenshot.needsURLRetry && screenshot.images.count == 1)
        let place = try #require(NSURL(string: "https://maps.apple.com/?q=Corner"))
        item.attachments = [NSItemProvider(object: place), text]
        let resolved = await SocialShareInput.read([item])
        #expect(!resolved.needsURLRetry && resolved.firstURL == place as URL && resolved.texts.contains(note))
    }

    @MainActor @Test func aCancelledShareCannotLeaveStandaloneInputsForSearch() async {
        let task = Task { @MainActor in
            let item = NSExtensionItem()
            item.attributedContentText = NSAttributedString(string: "Personal note")
            item.attachments = [NSItemProvider(object: "Any text" as NSString)]
            return await SocialShareInput.read([item])
        }
        task.cancel()
        let input = await task.value
        #expect(input.texts.isEmpty && input.caption.isEmpty && input.images.isEmpty)
    }

    @MainActor @Test func aShareCanEnrichTheHostsPartialCaptionWithoutPersistingIt() async throws {
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: "📍 Elm Coffee, North Bay\n" + short)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: short)))]
        let input = await SocialShareInput.read([item])
        let fresh = try #require(input.freshPost())
        #expect(fresh.link == SocialPostLink(short))
        #expect(fresh.host?.caption == "📍 Elm Coffee, North Bay")
        #expect(fresh.host?.incomplete == false && fresh.host?.evidence.isEmpty == true)
        let report = String(decoding: try JSONEncoder().encode(input.observation), as: UTF8.self)
        #expect(!report.contains("Elm") && !report.contains("private"))
        #expect(SocialShareInput.pasted(short).freshPost() == nil)
    }

    @MainActor @Test func onlyAnOptionalTextFailureOnTheVerifiedURLProviderCanBeIgnored() async throws {
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        provider.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: caption)
        item.attachments = [provider]
        let input = await SocialShareInput.read([item])
        #expect(input.observation.incomplete)
        let fresh = try #require(input.freshPost())
        #expect(fresh.link == SocialPostLink(reel))
        #expect(fresh.host?.caption == caption && fresh.host?.incomplete == true)

        let missing = NSItemProvider()
        missing.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        item.attachments = [provider, missing]
        let unresolved = await SocialShareInput.read([item])
        #expect(unresolved.freshPost() == nil)
    }

    @MainActor @Test func aShareThumbnailCannotEraseTheTimedMethodOrSupplyAMissingStep() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/125"
        let link = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: link, original: source, resolved: source))
        let drink = "Cinnamon latte\n2 shots espresso\n15 ml cinnamon syrup\nStir over ice."
        let page = SocialPublicPost(page: link, credit: credit, caption: drink, movie: link.url, subtitles: link.url)
        let track = ["For cinnamon syrup:", "80 g sugar", "100 ml water", "Simmer until dissolved."].enumerated().map {
            SocialEvidence(kind: .speech, position: $0.offset * 2, text: $0.element)
        }
        func read(_ extra: String?, cues: [SocialEvidence]) async throws -> SocialPostReader.Reading {
            let host = extra.map { text in
                SocialHostEvidence(caption: "", evidence: [.init(kind: .slide, position: 1, text: text)], incomplete: false)
            }
            let reader = SocialDeviceReader(load: { _ in page }, host: host, subtitles: { _ in cues },
                                            inspect: { _ in .init(framesDecoded: 1) })
            return try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        let plain = try await read(nil, cues: track)
        let original = try #require(plain.findings.recipes.first?.selected.first)
        #expect(original.name.lowercased() == "cinnamon syrup" && original.items.count == 2 && original.hasMethod)
        let shared = try await read("Song: Copper Valley Cafe", cues: track)
        #expect(shared.rejected.excludes("Copper Valley Cafe") && shared.findings.cafes.isEmpty)
        let recipe = try #require(shared.findings.recipes.first)
        let batch = try #require(recipe.selected.first)
        #expect(batch.name == original.name && batch.steps == original.steps)
        #expect(batch.items.map(\.quantity) == original.items.map(\.quantity))
        #expect(recipe.drink.items.contains { $0.componentID == batch.id && $0.amount == 15 })
        #expect(shared.signs.isEmpty)
        let partial = try await read("Simmer until dissolved.", cues: Array(track.dropLast()))
        #expect(partial.findings.recipes.allSatisfy { $0.selected.isEmpty })
        let denied = try await read("External use only", cues: track)
        #expect(denied.rejected.recipes && denied.findings.recipes.isEmpty)
    }

    @MainActor @Test func aTextlessThumbnailOnTheVerifiedURLCannotPreventReadingThatPost() async throws {
        let item = NSExtensionItem()
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        provider.registerDataRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        item.attachments = [provider]
        let input = await SocialShareInput.read([item])
        #expect(input.images.count == 1)
        // An existing review can be retried before OCR. A failed thumbnail
        // read adds no evidence to the first share either.
        #expect(input.freshPost()?.link == SocialPostLink(reel))
        let fresh = try #require(input.freshPost(incomplete: true))
        #expect(fresh.link == SocialPostLink(reel) && fresh.host == nil)

        item.attributedContentText = NSAttributedString(string: caption)
        let withText = await SocialShareInput.read([item])
        #expect(withText.freshPost()?.host?.incomplete == true)
        let host = try #require(withText.freshPost(incomplete: true)?.host)
        #expect(host.caption == caption && host.incomplete && host.evidence.isEmpty)
        let thumbnail = SocialEvidence(kind: .slide, position: 1, text: "Sift the cocoa.")
        #expect(withText.freshPost(evidence: [thumbnail])?.host?.evidence.count == 1)
        #expect(withText.freshPost(evidence: [thumbnail, thumbnail]) == nil)

        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let textOnly = await SocialShareInput.read([item])
        #expect(textOnly.freshPost(evidence: [thumbnail]) == nil)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel))),
                            NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier)]
        let otherProvider = await SocialShareInput.read([item])
        #expect(otherProvider.freshPost(evidence: [thumbnail]) == nil)
        item.attachments = [provider, NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier)]
        let independentImage = await SocialShareInput.read([item])
        #expect(independentImage.freshPost(incomplete: true) == nil)
    }

    @MainActor @Test func aHostThumbnailPreservesThePublicRecipeCardAndSpokenTitle() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let source = "https://www.tiktok.com/@fixture/video/852"
        let link = try #require(SocialPostLink(source))
        let credit = try #require(SocialPreviewCredit(request: link, original: source, resolved: source))
        func read(_ caption: String, frame: String? = nil, narration: [String] = [],
                  image: String? = nil) async throws -> SocialPostReader.Reading {
            let page = SocialPublicPost(page: link, credit: credit, caption: caption, movie: link.url,
                                        subtitles: narration.isEmpty ? nil : link.url)
            let host = image.map {
                SocialHostEvidence(caption: "", evidence: [.init(kind: .slide, position: 1, text: $0)], incomplete: false)
            }
            let cues = narration.enumerated().map { SocialEvidence(kind: .speech, position: 2 * $0.offset, text: $0.element) }
            let reader = SocialDeviceReader(load: { _ in page }, host: host, subtitles: { _ in cues }, inspect: { _ in
                var movie = SocialMovieReader.Result(framesDecoded: 1)
                if let frame { movie.evidence = [.init(kind: .frame, position: 1, text: frame)] }
                return movie
            })
            return try await reader.read(link, owner: "guest", inbox: inbox, finalOnly: true)
        }
        let title = "Song: Copper Valley Cafe"
        let caption = "Maple latte\n2 shots espresso\n120 ml milk\nStir over ice."
        let card = "Maple latte\n2 shots espresso\n120 ml milk\n15 ml maple syrup"
        let plain = try await read(caption, frame: card)
        let printed = try #require(plain.findings.recipes.first)
        #expect(printed.drink.items.contains { $0.name.placeWords == "maple syrup" && $0.amount == 15 })
        let shared = try await read(caption, frame: card, image: title)
        #expect(shared.rejected.excludes("Copper Valley Cafe") && shared.signs.isEmpty)
        let retained = try #require(shared.findings.recipes.first)
        #expect(retained.drink.items.map(\.quantity) == printed.drink.items.map(\.quantity))
        #expect(retained.drink.steps == printed.drink.steps && !retained.isCompleteForSocialSave)
        let changed = try await read(caption, frame: card, image: "30 ml maple syrup")
        let disputed = try #require(changed.findings.recipes.first)
        #expect(disputed.drink.items.map(\.quantity) == printed.drink.items.map(\.quantity))
        #expect(disputed.warnings.contains { $0.contains("15") && $0.contains("30") })
        #expect(changed.findings.captionRecipe == nil && changed.findings.draftSource == nil)
        let shortCard = "Maple latte\n2 shots espresso\n120 ml milk"
        let competing = try await read(caption, frame: shortCard, image: "Recipe: Honey latte\nServes one")
        let uncertain = try #require(competing.findings.recipes.first)
        #expect(!uncertain.isCompleteForSocialSave && competing.findings.incomplete)
        #expect(competing.findings.recipes.map { $0.drink.name.placeWords } == ["maple latte"])
        #expect(competing.findings.captionRecipe == nil && competing.findings.draftSource == nil)
        let secondRecipe = "Recipe: Winter tea\n150 ml water\n8 g ginger\nSteep for three minutes."
        let both = try await read(caption, frame: shortCard, image: secondRecipe)
        #expect(both.findings.incomplete && both.findings.recipes.count == 2)
        #expect(both.findings.recipes.allSatisfy { $0.hasMeasuredParts && !$0.isCompleteForSocialSave })
        #expect(both.findings.recipes.map { $0.drink.items.map(\.name) } == [["espresso", "milk"], ["water", "ginger"]])
        let thumbnail = try await read(caption, frame: shortCard, image: card)
        let separate = try #require(thumbnail.findings.recipes.first)
        #expect(!separate.drink.items.contains { $0.name.placeWords == "maple syrup" })
        #expect(!separate.isCompleteForSocialSave)
        let privatePlace = try await read(caption, frame: card,
                                          image: "📍 Willow Coffee | South Bay\nDo not share the address.")
        #expect(privatePlace.rejected.cafes && privatePlace.findings.cafes.isEmpty && privatePlace.signs.isEmpty)
        #expect(privatePlace.findings.recipes.first?.drink.items.count == printed.drink.items.count)
        let track = ["Make a cinnamon latte with me!", "2 shots espresso", "120 ml oat milk", "Stir over ice."]
        let spoken = try await read("Coffee time", narration: track)
        let named = try #require(spoken.findings.recipes.first)
        #expect(named.drink.name.placeWords == "cinnamon latte" && named.hasMeasuredParts)
        let again = try await read("Coffee time", narration: track, image: title)
        let served = try #require(again.findings.recipes.first)
        #expect(served.drink.name == named.drink.name && served.drink.steps == named.drink.steps)
        #expect(served.drink.items.map(\.quantity) == named.drink.items.map(\.quantity))
        let other = "Recipe: Mint tea\n200 ml water\n5 g mint\nSteep for three minutes."
        let competingCard = try await read("Coffee time", narration: track, image: other)
        #expect(competingCard.findings.incomplete && !competingCard.findings.recipes.isEmpty)
        #expect(competingCard.findings.recipes.allSatisfy { !$0.isCompleteForSocialSave })
        #expect(competingCard.findings.captionRecipe == nil && competingCard.findings.draftSource == nil)
        for draft in competingCard.findings.recipes {
            let names = Set(draft.drink.items.map { $0.name.placeWords })
            #expect(!(names.contains("mint") && names.contains("espresso")))
        }
        let withheld = try await read("Coffee time", narration: track, image: "External use only")
        #expect(withheld.rejected.recipes && withheld.findings.recipes.isEmpty)
    }

    @MainActor @Test func aRepeatRetainsTheLabelledWarningUsedByTheFirstShare() async throws {
        let item = NSExtensionItem()
        let warning = "Recipe: Cinnamon cloud\nExternal use only"
        item.attributedTitle = NSAttributedString(string: warning)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let input = await SocialShareInput.read([item])
        let label = SocialEvidence(kind: .slide, position: 0, text: SocialReader.labelledTitle(input.title))
        let first = try #require(input.freshPost(evidence: [label], incomplete: true)?.host)
        #expect(first.caption.isEmpty && SocialReader.rejections(first.caption, first.evidence).recipes)

        let again = try #require(input.freshPost(forRepeat: true))
        var prior = SocialTicket(owner: "guest", source: reel, findings: .init())
        prior.requestPreview()
        prior.readOnDevice = true
        prior.revision = 1
        #expect(prior.valid && prior.senderRejections.isEmpty)
        let update = try #require(SocialPostRequest.pendingCorrection(prior, owner: prior.owner,
                                                                      link: again.link, host: again.host))
        #expect(again.host?.evidence.map(\.position) == [0])
        #expect(update.senderRejections.recipes && !update.senderRejections.cafes)
        #expect(update.findings.incomplete && update.findings.isEmpty)
        #expect(update.id == prior.id && update.revision == prior.revision)
        #expect(SocialPostRequest.pendingCorrection(update, owner: prior.owner, link: again.link, host: again.host) == nil)

        item.attributedContentText = NSAttributedString(string: warning)
        let repeated = await SocialShareInput.read([item])
        #expect(repeated.freshPost(forRepeat: true)?.host?.evidence.isEmpty == true)
        item.attributedContentText = nil
        item.attributedTitle = NSAttributedString(string: "External use only")
        let unlabelled = await SocialShareInput.read([item])
        #expect(unlabelled.freshPost(forRepeat: true)?.host == nil)
    }

    @MainActor private func pendingThumbnail(in inbox: RecipeInbox, allowImage: Bool)
        throws -> (SocialTicket, NSExtensionItem) {
        try inbox.activate("guest")
        var prior = SocialTicket(owner: "guest", source: reel, findings: .init())
        prior.requestPreview()
        prior.readOnDevice = true
        let provider = NSItemProvider(object: try #require(NSURL(string: reel)))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 24, height: 24))
        }
        let file = inbox.root.appendingPathComponent("attachment.png")
        provider.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier,
                                            fileOptions: [], visibility: .all) { reply in
            guard allowImage else {
                Issue.record("An ineligible repeat requested the image.")
                reply(nil, false, nil)
                return nil
            }
            do {
                try image.write(to: file)
                reply(file, false, nil)
            } catch { reply(nil, false, error) }
            return nil
        }
        provider.previewImageHandler = { reply, _, _ in
            Issue.record("A repeat requested a separate preview.")
            reply?(nil, nil)
        }
        let item = NSExtensionItem()
        item.attachments = [provider]
        return (try inbox.submitSocial(prior), item)
    }

    @MainActor @Test func aRepeatUsesOneLinkedThumbnailAndOnlyOffersItsExclusions() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let (prior, item) = try pendingThumbnail(in: inbox, allowImage: true)
        item.attributedTitle = NSAttributedString(string: "Recipe: Cinnamon cloud\nExternal use only")
        let input = await SocialShareInput.read([item])
        let source = try #require(input.link)
        let song = "Song: Copper Valley Cafe"
        let slide = SocialEvidence(kind: .slide, position: 1, text: song)
        let label = try #require(input.titleEvidence)
        let first = try #require(input.freshPost(evidence: [slide, label], incomplete: true)?.host)
        let original = SocialReader.rejections(first.caption, first.evidence)
        #expect(original.recipes && original.excludes("Copper Valley Cafe") && !original.cafes)
        var reads = 0
        let offered = try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox) { bytes in
            reads += 1
            #expect(UIImage(data: bytes) != nil)
            return song
        }
        let proposal = try #require(offered)
        #expect(reads == 1 && proposal.findings.isEmpty && proposal.findings.incomplete)
        #expect(proposal.senderRejections.recipes && proposal.senderRejections.excludes("Copper Valley Cafe"))
        #expect(!proposal.senderRejections.excludes("Copper Valley Cafe Annex"))
        item.attributedTitle = nil
        let thumbnailOnly = await SocialShareInput.read([item])
        let single = try await thumbnailOnly.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox) { _ in song }
        #expect(single?.senderRejections.excludes("Copper Valley Cafe") == true && single?.senderRejections.recipes == false)
        #expect(try inbox.sharedPost(owner: prior.owner, link: source) == prior)
        let accepted = try inbox.replaceSocial(proposal)
        #expect(accepted.id == prior.id && accepted.revision == prior.revision + 1)
        let encoded = String(decoding: try JSONEncoder().encode(accepted), as: UTF8.self).lowercased()
        #expect(!encoded.contains("copper") && !encoded.contains("cinnamon") && !encoded.contains("external"))
        #expect(throws: RecipeImportError.self) { try inbox.replaceSocial(proposal) }
    }

    @MainActor @Test func aRepeatDiscardsRecognitionWhenTheAccountOrRevisionChanges() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let (prior, item) = try pendingThumbnail(in: inbox, allowImage: true)
        item.attributedContentText = NSAttributedString(string: "External use only")
        let input = await SocialShareInput.read([item])
        let source = try #require(input.link)
        let partial = try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox) { _ in
            "Song: Copper Valley Cafe\n" + String(repeating: "a", count: 3201)
        }
        #expect(partial?.senderRejections.recipes == true && partial?.senderRejections.hasTitles == false)
        #expect(partial?.findings.incomplete == true)
        await #expect(throws: RecipeImportError.self) {
            try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox) { _ in
                try inbox.activate("user." + UUID().uuidString.lowercased())
                return "Song: Copper Valley Cafe"
            }
        }
        try inbox.activate(prior.owner)
        #expect(try inbox.sharedPost(owner: prior.owner, link: source) == prior)
        await #expect(throws: RecipeImportError.self) {
            try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox) { _ in
                _ = try inbox.replaceSocial(prior)
                return "Song: Copper Valley Cafe"
            }
        }
        let changed = try #require(try inbox.sharedPost(owner: prior.owner, link: source))
        #expect(changed.revision == prior.revision + 1 && changed.senderRejections.isEmpty)
    }

    @MainActor @Test func anIneligibleRepeatNeverLoadsTheThumbnail() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let (prior, item) = try pendingThumbnail(in: inbox, allowImage: false)
        item.attributedTitle = NSAttributedString(string: "Recipe: Cinnamon cloud\nExternal use only")
        let input = await SocialShareInput.read([item])
        #expect(input.images.count == 1 && input.freshPost(forRepeat: true) != nil)
        var reviewed = prior
        reviewed.reviewed.insert(UUID())
        var excluded = prior
        excluded.excluded.insert(UUID())
        var paired = prior
        paired.readOnDevice = nil
        paired.sharedReadSession = UUID()
        var completed = prior
        let cafe = SocialCafe(name: "Hazel Coffee")
        completed.findings.cafes = [cafe]
        completed.complete(cafe.id, record: UUID())
        completed.media = nil
        completed.readOnDevice = nil
        #expect(completed.isFinished)
        func other(_ link: String, created: Date = Date()) -> SocialTicket {
            var ticket = SocialTicket(owner: prior.owner, source: link, findings: .init(), created: created)
            ticket.requestPreview()
            ticket.readOnDevice = true
            ticket.revision = 1
            return ticket
        }
        for ticket in [reviewed, excluded, paired, completed, other(reel, created: .distantPast), other(short)] {
            let update = try await input.repeatCorrection(for: ticket, owner: prior.owner, inbox: inbox)
            #expect(update == nil)
        }
        let wrongOwner = try await input.repeatCorrection(for: prior, owner: "different", inbox: inbox)
        #expect(wrongOwner == nil)
        item.attributedContentText = NSAttributedString(string: "https://www.instagram.com/another/reel/Ab_7-d/")
        let alias = await SocialShareInput.read([item])
        item.attributedContentText = nil
        item.attachments?.append(NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier))
        let unrelated = await SocialShareInput.read([item])
        for share in [alias, unrelated, SocialShareInput.pasted(reel)] {
            let update = try await share.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox)
            #expect(update == nil)
        }
        let cancelled = Task { @MainActor in
            try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox)
        }
        cancelled.cancel()
        let result = try await cancelled.value
        #expect(result == nil)
        try inbox.activate(prior.owner, sharesEnabled: false)
        await #expect(throws: RecipeImportError.self) {
            try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox)
        }
        try inbox.activate(prior.owner)
        _ = try inbox.replaceSocial(prior)
        await #expect(throws: RecipeImportError.self) {
            try await input.repeatCorrection(for: prior, owner: prior.owner, inbox: inbox)
        }
    }

    @MainActor @Test func trimmingATitleCannotMoveANewPlaceInsideTheSearchBoundary() async throws {
        let item = NSExtensionItem()
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let place = "Cafe: Juniper Coffee, North Bay"
        for padding in [190, 205] {
            let title = String(repeating: " ", count: padding) + place + "\nDo not share the address."
            item.attributedTitle = NSAttributedString(string: title)
            let read = await SocialShareInput.read([item])
            let label = try #require(read.titleEvidence)
            let host = try #require(read.freshPost(evidence: [label])?.host)
            #expect(host.placeEvidence.isEmpty)
            #expect(SocialReader.rejections(host.caption, host.evidence).cafes)
        }
        item.attributedTitle = NSAttributedString(string: " \n" + place + "\n" + String(repeating: "Text. ", count: 35))
        let pinned = await SocialShareInput.read([item])
        let host = try #require(pinned.freshPost(forRepeat: true)?.host)
        #expect(host.placeEvidence.map(\.text) == [place])
        item.attributedTitle = NSAttributedString(string: place + "\n" + String(repeating: "🎨", count: 300))
        let large = await SocialShareInput.read([item])
        #expect(large.observation.incomplete && large.titleEvidence == nil)
        #expect(large.freshPost() == nil && large.freshPost(forRepeat: true) == nil)
    }

    @MainActor @Test func aRepeatWarningRequiresAnExactPostPathFromEveryRepresentation() async throws {
        let item = NSExtensionItem()
        let warning = "External use only\nSong: Harbor Lantern Cafe"
        item.attributedContentText = NSAttributedString(string: warning)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let exact = await SocialShareInput.read([item])
        #expect(exact.freshPost(forRepeat: true)?.host?.caption == warning)
        let other = "https://www.instagram.com/another/reel/Ab_7-d/"
        item.attributedContentText = NSAttributedString(string: warning + "\n" + other)
        let mixed = await SocialShareInput.read([item])
        #expect(mixed.freshPost()?.link == SocialPostLink(reel))
        #expect(mixed.freshPost(forRepeat: true) == nil)
        item.attributedContentText = NSAttributedString(string: warning)
        item.attributedTitle = NSAttributedString(string: other)
        let attributed = await SocialShareInput.read([item])
        #expect(attributed.freshPost(forRepeat: true) == nil)
        item.attributedTitle = nil
        item.attributedContentText = nil
        item.attachments = [NSItemProvider(object: (warning + "\n" + other) as NSString)]
        let named = await SocialShareInput.read([item])
        #expect(named.freshPost()?.link == SocialPostLink(reel))
        #expect(named.freshPost(forRepeat: true) == nil)
        item.attachments = [NSItemProvider(object: (warning + "\n" + short) as NSString)]
        let embedded = await SocialShareInput.read([item])
        #expect(embedded.freshPost(forRepeat: true)?.host?.caption == warning)
    }

    @MainActor @Test func plainTextMustBelongToTheSharedPostBeforeItCanSupplyEvidence() async throws {
        let item = NSExtensionItem()
        let unrelated = "📍 River Coffee | Lake Town"
        let note = NSItemProvider(object: unrelated as NSString)
        let url = NSItemProvider(object: try #require(NSURL(string: reel)))
        for providers in [[note, url], [url, note]] {
            item.attachments = providers
            let input = await SocialShareInput.read([item])
            let fresh = try #require(input.freshPost())
            #expect(fresh.link == SocialPostLink(reel) && fresh.host == nil)
            #expect(input.caption.isEmpty)
        }

        // The item caption, a representation of the URL itself, and text
        // containing the same post are all still useful for this share.
        item.attributedContentText = NSAttributedString(string: caption)
        let attributed = await SocialShareInput.read([item])
        #expect(attributed.freshPost()?.host?.caption == caption)
        item.attributedContentText = nil
        let embedded = NSItemProvider(object: (caption + "\n" + reel) as NSString)
        item.attachments = [note, embedded]
        let inText = await SocialShareInput.read([item])
        #expect(inText.freshPost()?.host?.caption == caption)
        let bytes = Data(caption.utf8)
        url.registerDataRepresentation(forTypeIdentifier: UTType.plainText.identifier, visibility: .all) { reply in
            reply(bytes, nil)
            return nil
        }
        item.attachments = [note, url]
        let sameProvider = await SocialShareInput.read([item])
        #expect(sameProvider.freshPost()?.host?.caption == caption)
        item.attachments = [note]
        let standalone = await SocialShareInput.read([item])
        #expect(standalone.link == nil && standalone.caption == unrelated)
    }

    @MainActor @Test func aSecondOrUnresolvedAttachmentCannotAuthorizeAPublicRead() async throws {
        let source = NSItemProvider(object: try #require(NSURL(string: short)))
        let missing = NSItemProvider()
        missing.registerDataRepresentation(forTypeIdentifier: UTType.url.identifier, visibility: .all) { reply in
            reply(nil, URLError(.cannotDecodeContentData))
            return nil
        }
        let item = NSExtensionItem()
        for other in [missing, NSItemProvider(object: try #require(NSURL(string: reel))),
                      NSItemProvider(object: try #require(NSURL(string: "https://example.org/other"))),
                      NSItemProvider(item: NSData(), typeIdentifier: UTType.pdf.identifier),
                      NSItemProvider(item: NSData(), typeIdentifier: UTType.png.identifier),
                      NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier)] {
            item.attachments = [source, other]
            let input = await SocialShareInput.read([item], timeout: 0.35)
            #expect(input.freshPost() == nil)
        }
        item.attachments = [source]
        item.attributedContentText = NSAttributedString(string: "More at https://example.org")
        let secondAddress = await SocialShareInput.read([item])
        #expect(secondAddress.freshPost() == nil)
        item.attributedContentText = NSAttributedString(string: String(repeating: "x", count: 8193))
        let tooMuch = await SocialShareInput.read([item])
        #expect(tooMuch.freshPost() == nil)
    }

    @MainActor @Test func anUnrelatedShareItemCannotSupplyPostMediaOrATitle() async throws {
        let note = NSExtensionItem()
        note.attributedTitle = NSAttributedString(string: "Cafe: Harbor, West Bay")
        note.attributedContentText = NSAttributedString(string: caption)
        let photo = NSItemProvider(item: NSData(), typeIdentifier: UTType.jpeg.identifier)
        let movie = NSItemProvider(item: NSData(), typeIdentifier: UTType.mpeg4Movie.identifier)
        note.attachments = [photo, movie]
        let target = NSExtensionItem()
        let url = NSItemProvider(object: try #require(NSURL(string: reel)))
        target.attachments = [url]
        for items in [[target, note], [note, target]] {
            let value = await SocialShareInput.read(items)
            #expect(value.link == SocialPostLink(reel))
            #expect(value.caption.isEmpty && value.title.isEmpty)
            #expect(value.images.isEmpty && value.movies.isEmpty)
            #expect(value.observation.imageCount == 1 && value.observation.movieCount == 1)
            #expect(value.observation.incomplete && value.freshPost() == nil)
        }
        for other in [photo, movie] {
            target.attachments = [other, url]
            let value = await SocialShareInput.read([target])
            #expect(value.images.isEmpty && value.movies.isEmpty)
            #expect(value.observation.incomplete && value.freshPost() == nil)
        }
        let second = NSExtensionItem()
        second.attachments = [photo]
        note.attachments = [photo]
        let album = await SocialShareInput.read([note, second])
        #expect(album.link == nil && album.images.count == 2 && album.caption == caption)
    }

    @MainActor @Test func aStructuredTitleKeepsItsFinalExclusionsOnFirstAndRepeatShares() async throws {
        let item = NSExtensionItem()
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let header = "Recipe: Velvet mocha\n120 ml milk\n" + String(repeating: "Fine print. ", count: 17)
        let title = header + "\nExternal use only\nSong: Copper Valley Cafe"
        #expect(header.count > 200 && title.utf8.count <= 1024)
        item.attributedTitle = NSAttributedString(string: title)
        let input = await SocialShareInput.read([item])
        let label = try #require(input.titleEvidence)
        let first = try #require(input.freshPost(evidence: [label])?.host)
        let notices = SocialReader.rejections(first.caption, first.evidence)
        #expect(notices.recipes && notices.excludes("Copper Valley Cafe") && !notices.cafes)
        var prior = SocialTicket(owner: "guest", source: reel, findings: .init())
        prior.requestPreview()
        prior.readOnDevice = true
        prior.revision = 1
        let again = try #require(input.freshPost(forRepeat: true))
        let changed = try #require(SocialPostRequest.pendingCorrection(prior, owner: prior.owner,
                                                                       link: again.link, host: again.host))
        #expect(changed.senderRejections.recipes && changed.senderRejections.excludes("Copper Valley Cafe"))
        let saved = String(decoding: try JSONEncoder().encode(changed), as: UTF8.self).lowercased()
        #expect(!saved.contains("copper") && !saved.contains("velvet") && !saved.contains("external"))
        item.attributedTitle = NSAttributedString(string: header + "\nDo not share the address.")
        let withheld = await SocialShareInput.read([item])
        let privateHost = try #require(withheld.freshPost(forRepeat: true)?.host)
        #expect(SocialReader.rejections(privateHost.caption, privateHost.evidence).cafes)
        item.attributedTitle = NSAttributedString(string: header + "\n" + short)
        let mixed = await SocialShareInput.read([item])
        #expect(mixed.freshPost() == nil && mixed.freshPost(forRepeat: true) == nil)
    }

    @MainActor @Test func aLongRecipeTitleCanFinishItsMethodWithoutExtendingThePlaceSearch() async throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let item = NSExtensionItem()
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: reel)))]
        let rows = "Recipe: Maple latte\n2 shots espresso\n15 ml maple syrup\n" + String(repeating: " ", count: 205)
        item.attributedTitle = NSAttributedString(string: rows + "\nStir over ice.\n📍 Foxglove Coffee | West Bay")
        let input = await SocialShareInput.read([item])
        let label = try #require(input.titleEvidence)
        let offered = try #require(input.freshPost(evidence: [label]))
        let reader = SocialDeviceReader(load: { _ in throw RecipeImportError.unavailable }, host: offered.host,
                                        searchVenue: { _ in
                                            Issue.record("Sent a title to Maps.")
                                            return []
                                        },
                                        inspect: { _ in throw RecipeImportError.unavailable })
        let result = try await reader.read(offered.link, owner: "guest", inbox: inbox, finalOnly: false)
        #expect(result.findings.incomplete && result.findings.cafes.isEmpty)
        let recipe = try #require(result.findings.recipes.first)
        #expect(recipe.hasMeasuredParts && recipe.drink.steps.contains("Stir over ice."))
        #expect(!recipe.isCompleteForSocialSave)

        // A cafe found in the original caption must not hide a separate,
        // complete serving in the title. A veto still takes precedence.
        let source = offered.link.url.absoluteString
        let credited = source.replacingOccurrences(of: "/reel/", with: "/guestbaker/reel/")
        let credit = try #require(SocialPreviewCredit(request: offered.link, original: source, resolved: credited))
        for (notice, count) in [("", 1), ("\nExternal use only.", 0)] {
            let page = SocialPublicPost(page: offered.link, credit: credit,
                                        caption: "📍 Juniper Coffee | Austin\nTry their oat latte." + notice,
                                        movie: offered.link.url)
            let loaded = SocialDeviceReader(load: { _ in page }, host: offered.host, searchVenue: { query in
                #expect(!query.contains("Foxglove"))
                return []
            }, inspect: { _ in .init(framesDecoded: 4) })
            for final in [false, true] {
                let read = try await loaded.read(offered.link, owner: "guest", inbox: inbox, finalOnly: final)
                #expect(read.findings.cafes.map(\.name) == ["Juniper Coffee"])
                #expect(read.findings.recipes.count == count)
                if count == 1, let serving = read.findings.recipes.first {
                    #expect(serving.hasMeasuredParts && serving.drink.steps.contains("Stir over ice."))
                    #expect(!serving.isCompleteForSocialSave && read.findings.incomplete)
                    #expect(serving.sourceText.isEmpty && serving.pendingText == nil)
                }
            }
        }
    }

    @MainActor @Test func aHostTitleMustReferToTheSameSharedPost() async throws {
        let item = NSExtensionItem()
        let title = "Cafe: Juniper, North Bay"
        item.attributedTitle = NSAttributedString(string: title)
        item.attachments = [NSItemProvider(object: try #require(NSURL(string: short)))]
        let input = await SocialShareInput.read([item])
        let titleText = SocialEvidence(kind: .slide, position: 0, text: title)
        #expect(input.freshPost(evidence: [titleText])?.host?.evidence.first?.text == title)
        let unrelated = SocialEvidence(kind: .slide, position: 0, text: "Cafe: Another, South Bay")
        #expect(input.freshPost(evidence: [unrelated]) == nil)
        item.attributedTitle = NSAttributedString(string: title + "\n" + short)
        let repeated = await SocialShareInput.read([item])
        #expect(repeated.title == title)
        #expect(repeated.freshPost(evidence: [titleText])?.host?.evidence.first?.text == title)
        item.attributedTitle = NSAttributedString(string: title + " " + reel)
        let mixed = await SocialShareInput.read([item])
        #expect(mixed.title.isEmpty && mixed.freshPost() == nil)
    }

    @Test func finishTheCheckRestoresNormalSharingAndRetainsOnlyTemporaryCounts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SocialShareCheck(root: root)
        let now = Date()
        try store.configure(["--check-social-shares"], now: now)
        let current = try #require(store.active(at: now))
        var entry = SocialShareCheck.Record(observation: .init(platform: .instagram, url: true))
        entry.origin = .instagram
        entry.example = .caption
        try store.record(entry, id: UUID(), session: current, now: now)
        try store.finish(current)
        #expect(store.active(at: now) == nil)
        #expect(throws: RecipeImportError.self) { try store.record(entry, id: UUID(), session: current, now: now) }
        let report = try #require(try store.summary(at: now))
        #expect(report.session.id == current.id)
        #expect(report.entries == 1 && report.linkOnly == 1)
        #expect(report.active == false && report.nativeCount == (entry.simulator ? 0 : 1))
        try store.configure([], now: now.addingTimeInterval(86_400))
        #expect(try store.summary(at: now.addingTimeInterval(86_400)) == nil)
        #expect(!FileManager.default.fileExists(atPath: root.path))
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
