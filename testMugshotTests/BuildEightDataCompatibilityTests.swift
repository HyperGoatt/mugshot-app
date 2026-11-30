import Foundation
import Testing
import UIKit
@testable import testMugshot

/// Synthetic, source-derived build 8 fixtures; no personal data or live services.
/// Schema authority: e07cb5f90e5cdf3313893f2947dc31a0135fd6b9.
/// The initial bytes below are handwritten old-schema JSON, never JSONEncoder
/// output from today's models. Current store writes are exercised only AFTER
/// those original bytes have been loaded and their old values asserted.
@MainActor
struct BuildEightDataCompatibilityTests {
    @Test func scopedJournalPreservesPrivateVisitSessionAndPhotoAfterReload() throws {
        let resources = try Resources()
        defer { resources.cleanup() }
        let bytes = Data(BuildEightFixture.journal.utf8)
        let key = "MugshotUserAppData.v1.\(BuildEightFixture.ownerText)"
        resources.defaults.set(bytes, forKey: key)
        let photos = resources.directory.appendingPathComponent("VisitPhotos")
        let imageURL = photos.appendingPathComponent("v2/users/\(BuildEightFixture.ownerText)/build8-journal.jpg")
        let imageBytes = try resources.writeImage(to: imageURL)

        let manager = DataManager(defaults: resources.defaults)
        manager.preserveAuthenticatedAccountScope(userID: BuildEightFixture.owner)
        let visit = try #require(manager.appData.visits.first)
        #expect(manager.appData.currentUser?.id == BuildEightFixture.owner)
        #expect(manager.appData.personalLibraryCafeIDs == [BuildEightFixture.cafe])
        #expect(manager.appData.cafes.first?.isFavorite == true)
        #expect(visit.id == BuildEightFixture.visit)
        #expect(visit.userId == BuildEightFixture.owner)
        #expect(visit.visibility == .private)
        #expect(visit.notes == "Private build 8 note")
        #expect(visit.photos == ["build8-journal"])
        #expect(visit.cafeSessionID == BuildEightFixture.session)
        #expect(manager.appData.cafeSessions.first?.visitIDs == [visit.id])
        #expect(manager.appData.cafeSessions.first?.visibility == .private)

        let cache = PhotoCache(photosDirectory: photos, initialScope: .user(BuildEightFixture.owner))
        #expect(cache.retrieve(forKey: "build8-journal") != nil)
        manager.save()
        manager.preserveAuthenticatedAccountScope(userID: BuildEightFixture.otherOwner)
        #expect(manager.appData.visits.isEmpty && manager.appData.cafeSessions.isEmpty)
        try cache.activate(scope: .user(BuildEightFixture.otherOwner))
        #expect(cache.retrieve(forKey: "build8-journal") == nil)
        manager.prepareGuestSession()
        #expect(manager.appData.visits.isEmpty)
        try cache.activate(scope: .guest)
        #expect(cache.retrieve(forKey: "build8-journal") == nil)

        let relaunched = DataManager(defaults: resources.defaults)
        relaunched.preserveAuthenticatedAccountScope(userID: BuildEightFixture.owner)
        #expect(relaunched.appData.visits.first?.id == visit.id)
        #expect(relaunched.appData.visits.first?.visibility == .private)
        #expect(relaunched.appData.visits.first?.notes == visit.notes)
        #expect(relaunched.appData.visits.first?.photos == visit.photos)
        #expect(relaunched.appData.cafeSessions.first?.ownerUserID == BuildEightFixture.owner)
        #expect(try Data(contentsOf: imageURL) == imageBytes)
        let relaunchedCache = PhotoCache(photosDirectory: photos, initialScope: .user(BuildEightFixture.owner))
        #expect(relaunchedCache.retrieve(forKey: "build8-journal") != nil)
    }

    // Fixed build 8 list, deliberately not today's HomeWorkbenchPhase.allCases.
    @Test(arguments: ["workbench", "brew", "actuals", "capture", "sip", "recipe", "publish"])
    func scopedHomeDraftDecodesEveryBuildEightPhaseAndKeepsItsPrivateMedia(phase: String) throws {
        let resources = try Resources()
        defer { resources.cleanup() }
        let root = resources.directory.appendingPathComponent("MugshotSipDraft")
        let ownerDirectory = root.appendingPathComponent("v2/users/\(BuildEightFixture.ownerText)")
        let bundle = ownerDirectory.appendingPathComponent(BuildEightFixture.draftText)
        let metadata = bundle.appendingPathComponent("draft.json")
        try resources.write(BuildEightFixture.homeDraft(phase: phase), to: metadata)
        try resources.write(BuildEightFixture.draftText, to: ownerDirectory.appendingPathComponent("active-draft-id"))
        let imageURL = bundle.appendingPathComponent("photo-0.jpg")
        let imageBytes = try resources.writeImage(to: imageURL)

        let store = SipDraftStore(baseDirectory: root)
        let loaded = try #require(store.load(in: .user(BuildEightFixture.owner)))
        #expect(loaded.draft.id == BuildEightFixture.draft)
        #expect(loaded.draft.ownerUserID == BuildEightFixture.owner)
        #expect(loaded.draft.homeWorkbenchPhase.rawValue == phase)
        #expect(loaded.draft.homeRecipeDecision == .createNewVersion)
        #expect(loaded.draft.homeCoffeeBagID == BuildEightFixture.bag)
        #expect(loaded.draft.brewDetails.coffeeBag?.name == "Build 8 beans")
        #expect(loaded.draft.homeComparisonSource?.drinkName == "Previous private make")
        #expect(loaded.draft.visibility == .private && loaded.draft.rawNoteVisibility == .private)
        #expect(loaded.draft.privateNotes == "Keep this draft note private")
        #expect(loaded.draft.homeSipPath == .guided)
        #expect(loaded.draft.homeNextTimeNote.isEmpty)
        #expect(loaded.draft.homeAttemptActuals == HomeAttemptActuals())
        #expect(loaded.draft.launchContext.homeRecipeVersionID == nil)
        #expect(loaded.draft.launchContext.homePreparationSessionID == nil)
        #expect(loaded.draft.launchContext.homeRecipeAttachmentMode == nil)
        #expect(loaded.images.count == 1)
        #expect(try Data(contentsOf: imageURL) == imageBytes)
        #expect(store.load(id: loaded.draft.id, in: .user(BuildEightFixture.otherOwner)) == nil)
        #expect(store.load(id: loaded.draft.id, in: .guest) == nil)

        _ = try store.save(loaded.draft, images: loaded.images, in: .user(BuildEightFixture.owner))
        // Saving advances updatedAt; the draft codec persists whole ISO8601
        // seconds. Compare the durable timestamp, not Date.now's fractions.
        var expected = loaded.draft
        expected.updatedAt = try #require(store.load(in: .user(BuildEightFixture.owner))).draft.updatedAt
        let relaunched = SipDraftStore(baseDirectory: root)
        let restored = try #require(relaunched.load(in: .user(BuildEightFixture.owner)))
        #expect(restored.draft == expected)
        #expect(restored.draft.localPhotoNames == ["photo-0.jpg"])
        #expect(restored.images.count == 1)
        // Reading and rewriting metadata must leave the original media usable.
        #expect(UIImage(contentsOfFile: imageURL.path) != nil)

        // Even a misplaced old bundle is not proof of a different owner.
        let foreignBundle = root.appendingPathComponent(
            "v2/users/\(BuildEightFixture.otherOwnerText)/\(BuildEightFixture.draftText)"
        )
        try resources.write(BuildEightFixture.homeDraft(phase: phase), to: foreignBundle.appendingPathComponent("draft.json"))
        #expect(relaunched.load(id: BuildEightFixture.draft, in: .user(BuildEightFixture.otherOwner)) == nil)
    }

    @Test func scopedV2OutboxPreservesAmbiguityFinalizationAndIndependentRetryReceipts() throws {
        let resources = try Resources()
        defer { resources.cleanup() }
        let root = resources.directory.appendingPathComponent("MugshotPendingVisits")
        resources.defaults.set(Data(BuildEightFixture.outbox.utf8),
            forKey: "MugshotPendingVisitSubmission.v2.\(BuildEightFixture.ownerText)")
        let pendingImage = root.appendingPathComponent(
            "v2/users/\(BuildEightFixture.ownerText)/\(BuildEightFixture.visitText)/photo-0.jpg"
        )
        let finalizedImage = root.appendingPathComponent(
            "v2/users/\(BuildEightFixture.ownerText)/\(BuildEightFixture.finalizedVisitText)/photo-0.jpg"
        )
        _ = try resources.writeImage(to: pendingImage)
        let finalizedBytes = try resources.writeImage(to: finalizedImage)
        let store = PendingVisitSubmissionStore(defaults: resources.defaults, baseDirectory: root)
        let records = try store.loadAll(userId: BuildEightFixture.owner)
        #expect(records.map(\.id) == [BuildEightFixture.visit, BuildEightFixture.finalizedVisit])
        let pending = try #require(records.first)
        let finalized = try #require(records.last)
        #expect(pending.hasAmbiguousRemoteFinalization && !pending.isRemoteFinalized)
        #expect(finalized.isRemoteFinalized && finalized.isRemotePublicationProtected)
        #expect(pending.completedPhotoObjectPaths == nil && finalized.completedPhotoObjectPaths == nil)
        #expect(finalized.remoteFinalizedAt == Date(timeIntervalSinceReferenceDate: 300))
        #expect(finalized.visibility == .friends)
        #expect(finalized.notes == "Private recovery note")
        #expect(finalized.resolvedRecipePublication == .privateOriginal)
        #expect(finalized.needsVisitTagsCompletion && finalized.needsHomeRecipeAttachmentsCompletion)
        #expect(finalized.taggedCompanions?.first?.userID == BuildEightFixture.otherOwner)
        #expect(finalized.homeRecipeAttachments?.first?.versionID == BuildEightFixture.version)
        #expect(try store.loadImages(for: pending).count == 1)
        #expect(try store.loadImages(for: finalized).count == 1)
        #expect(try store.loadAll(userId: BuildEightFixture.otherOwner).isEmpty)

        let frozenPaths = pending.objectPaths
        try store.recordUploadedPhoto(try #require(frozenPaths.first), visitId: pending.id,
            userId: pending.userId, expectedObjectPaths: frozenPaths)
        let retry = try #require(store.load(visitId: pending.id, userId: pending.userId))
        #expect(retry.id == pending.id && retry.objectPaths == frozenPaths)
        #expect(retry.completedPhotoObjectPaths == frozenPaths)
        #expect(retry.finalizationRequestedAt == pending.finalizationRequestedAt)

        var tagsFinished = finalized
        tagsFinished.visitTagsCompletedAt = Date(timeIntervalSinceReferenceDate: 400)
        try store.save(tagsFinished)
        var attachmentsFinished = finalized
        attachmentsFinished.homeRecipeAttachmentsCompletedAt = Date(timeIntervalSinceReferenceDate: 500)
        try store.save(attachmentsFinished)
        try store.save(finalized) // stale worker cannot erase either new receipt
        store.remove(finalized) // a stale removal cannot discard a published visit
        let relaunched = PendingVisitSubmissionStore(defaults: resources.defaults, baseDirectory: root)
        let restored = try #require(relaunched.load(visitId: finalized.id, userId: finalized.userId))
        #expect(restored.remoteFinalizedAt == finalized.remoteFinalizedAt)
        #expect(restored.visitTagsCompletedAt == tagsFinished.visitTagsCompletedAt)
        #expect(restored.homeRecipeAttachmentsCompletedAt == attachmentsFinished.homeRecipeAttachmentsCompletedAt)
        #expect(restored.isPostPublicationSetupComplete)
        #expect(restored.caption == finalized.caption && restored.notes == finalized.notes)
        #expect(restored.objectPaths == finalized.objectPaths && restored.localPhotoNames == finalized.localPhotoNames)
        #expect(try Data(contentsOf: finalizedImage) == finalizedBytes)
        #expect(try relaunched.loadImages(for: restored).count == 1)
        #expect(relaunched.load(visitId: pending.id, userId: pending.userId)?.completedPhotoObjectPaths == frozenPaths)
    }

    @Test func foreignOwnerV2OutboxIsRejectedWithoutRewritingItsBuildEightBytes() throws {
        let resources = try Resources()
        defer { resources.cleanup() }
        let bytes = Data(BuildEightFixture.outbox.utf8)
        let key = "MugshotPendingVisitSubmission.v2.\(BuildEightFixture.otherOwnerText)"
        resources.defaults.set(bytes, forKey: key)
        let store = PendingVisitSubmissionStore(defaults: resources.defaults,
            baseDirectory: resources.directory.appendingPathComponent("MugshotPendingVisits"))
        #expect(throws: PendingVisitSubmissionStoreError.self) {
            try store.loadAll(userId: BuildEightFixture.otherOwner)
        }
        #expect(resources.defaults.data(forKey: key) == bytes)
        #expect(try store.loadAll(userId: BuildEightFixture.owner).isEmpty)
    }

    @Test func coffeeWorkspacePreservesOldVersionsSessionsAndPrivateAttemptsAcrossRewrite() throws {
        let resources = try Resources()
        defer { resources.cleanup() }
        let root = resources.directory.appendingPathComponent("MugshotHomeRecipes")
        let ownerDirectory = root.appendingPathComponent("users/\(BuildEightFixture.ownerText)")
        try resources.write(BuildEightFixture.workspace, to: ownerDirectory.appendingPathComponent("workspace-v1.json"))
        let photoName = BuildEightFixture.workspacePhotoName(for: BuildEightFixture.attempt)
        let draftPhotoName = BuildEightFixture.workspacePhotoName(for: BuildEightFixture.visit)
        let imageURL = ownerDirectory.appendingPathComponent(photoName)
        let imageBytes = try resources.writeImage(to: imageURL)
        let draftImageURL = ownerDirectory.appendingPathComponent(draftPhotoName)
        let draftImageBytes = try resources.writeImage(to: draftImageURL)
        let store = HomeRecipeWorkspaceStore(root: root, completionRecorder: { _, _, _ in }, removalRecorder: { _, _ in })
        store.activate(.user(BuildEightFixture.owner))
        #expect(store.errorMessage == nil)
        let original = store.workspace
        let recipe = try #require(original.recipes.first)
        #expect(recipe.id == BuildEightFixture.recipe)
        #expect(recipe.versions.map(\.number) == [1, 2])
        #expect(recipe.versions.map(\.content.template) == [.coffee, .coffee])
        #expect(recipe.versions.map(\.content.method) == [.pourOver, .coldBrew])
        #expect(recipe.versions.first?.content.fields.first?.stableKey == nil)
        #expect(recipe.versions.first?.content.fields.first?.value == "60")
        #expect(recipe.versions.first?.content.customMethodName == "")
        #expect(recipe.versions.first?.content.coffee?.name == "Build 8 beans")
        #expect(original.sessions.map(\.currentPhase) == [.preparing, .saved])
        #expect(original.sessions.first?.readyAt == Date(timeIntervalSinceReferenceDate: 58_600))
        let saved = try #require(original.attempts.first)
        #expect(saved.id == BuildEightFixture.attempt && saved.publicationDraftID == BuildEightFixture.draft)
        #expect(saved.privateNote == "Private build 8 reflection" && saved.photoNames == [photoName])
        #expect(original.referencedPhotoNames == [photoName, draftPhotoName])
        #expect(saved.manualRating == nil && saved.ratingCriteria.isEmpty && saved.sensorySnapshot == nil)
        #expect(saved.actuals.customFields.isEmpty && saved.publicationStatus == nil)
        #expect(saved.rating == 4.5 && saved.actuals.output == 300)
        #expect(original.savedReferences?.first?.versionID == BuildEightFixture.version)
        #expect(try store.exportPhoto(name: photoName, ownerID: BuildEightFixture.owner) == imageBytes)

        var draft = try #require(original.attemptDrafts.first)
        draft.nextTimeNote = "New private note after upgrade"
        try store.saveAttemptDraft(draft)
        let rewritten = store.workspace
        #expect(rewritten.recipes == original.recipes)
        #expect(rewritten.attempts == original.attempts && rewritten.sessions == original.sessions)
        store.activate(.user(BuildEightFixture.otherOwner))
        #expect(store.workspace.recipes.isEmpty && store.workspace.attempts.isEmpty)
        #expect(throws: (any Error).self) {
            try store.exportPhoto(name: photoName, ownerID: BuildEightFixture.otherOwner)
        }
        store.activate(.guest)
        #expect(store.workspace.attemptDrafts.isEmpty && store.workspace.sessions.isEmpty)
        let relaunched = HomeRecipeWorkspaceStore(root: root, completionRecorder: { _, _, _ in }, removalRecorder: { _, _ in })
        relaunched.activate(.user(BuildEightFixture.owner))
        #expect(relaunched.workspace == rewritten)
        #expect(try Data(contentsOf: imageURL) == imageBytes)
        #expect(try Data(contentsOf: draftImageURL) == draftImageBytes)
    }

    @Test func homeLibraryKeepsBuildEightISO8601InventoryEquipmentAndPhotoOwnership() throws {
        let resources = try Resources()
        defer { resources.cleanup() }
        let root = resources.directory.appendingPathComponent("MugshotHomeLibrary")
        let directory = root.appendingPathComponent("users/\(BuildEightFixture.ownerText)")
        let metadata = directory.appendingPathComponent("library-v1.json")
        try resources.write(BuildEightFixture.library, to: metadata)
        let imagePath = "bag-photos/\(BuildEightFixture.bagText).jpg"
        let imageURL = directory.appendingPathComponent(imagePath)
        let imageBytes = try resources.writeImage(to: imageURL)
        let store = HomeLibraryStore(baseDirectory: root)
        let first = store.load(in: .user(BuildEightFixture.owner))
        let bag = try #require(first.bags.first)
        #expect(bag.id == BuildEightFixture.bag && bag.ownerUserID == BuildEightFixture.owner)
        #expect(bag.status == .open && bag.remainingWeightGrams == 175)
        #expect(bag.localPhotoPath == imagePath)
        #expect(bag.privatePhotoPath == "\(BuildEightFixture.ownerText)/bags/\(BuildEightFixture.bagText).jpg")
        #expect(first.equipment.first?.ownerUserID == BuildEightFixture.owner)
        #expect(first.equipment.first?.nickname == "Private grinder")
        #expect(first.recentSetups.first?.brewDetails.coffeeBag?.name == bag.name)
        #expect(first.recentSetups.first?.brewDetails.equipmentSnapshots?.first?.displayName == "Private grinder")
        #expect(store.bagPhoto(relativePath: imagePath, in: .user(BuildEightFixture.owner)) != nil)
        #expect(store.load(in: .user(BuildEightFixture.otherOwner)).bags.isEmpty)
        #expect(store.load(in: .guest).bags.isEmpty)
        #expect(store.bagPhoto(relativePath: imagePath, in: .user(BuildEightFixture.otherOwner)) == nil)
        let relaunched = HomeLibraryStore(baseDirectory: root)
        #expect(relaunched.load(in: .user(BuildEightFixture.owner)) == first)
        #expect(try Data(contentsOf: metadata) == Data(BuildEightFixture.library.utf8))
        #expect(try Data(contentsOf: imageURL) == imageBytes)
    }

    private struct Resources {
        let directory: URL
        let defaults: UserDefaults
        let suiteName: String

        init() throws {
            suiteName = "BuildEightDataCompatibility.\(UUID())"
            defaults = try #require(UserDefaults(suiteName: suiteName))
            directory = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName)
        }

        func cleanup() {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: directory)
        }

        func write(_ contents: String, to url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url, options: .atomic)
        }

        @MainActor
        func writeImage(to url: URL) throws -> Data {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
                UIColor.brown.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            }
            let bytes = try #require(image.jpegData(compressionQuality: 0.8))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: url, options: .atomic)
            return bytes
        }
    }
}

/// Primitive-only fixture authoring prevents current model defaults/encoders
/// from silently turning these into modern roundtrip tests.
private enum BuildEightFixture {
    static let owner = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    static let otherOwner = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    static let cafe = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    static let visit = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
    static let session = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
    static let draft = UUID(uuidString: "66666666-6666-4666-8666-666666666666")!
    static let bag = UUID(uuidString: "77777777-7777-4777-8777-777777777777")!
    static let recipe = UUID(uuidString: "88888888-8888-4888-8888-888888888888")!
    static let version = UUID(uuidString: "99999999-9999-4999-8999-999999999999")!
    static let attempt = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa")!
    static let finalizedVisit = UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")!
    static var ownerText: String { owner.uuidString.lowercased() }
    static var otherOwnerText: String { otherOwner.uuidString.lowercased() }
    static var visitText: String { visit.uuidString.lowercased() }
    static var finalizedVisitText: String { finalizedVisit.uuidString.lowercased() }
    static var draftText: String { draft.uuidString.lowercased() }
    static var bagText: String { bag.uuidString.lowercased() }

    // Build 8 savePhoto emitted <attempt UUID>-<photo UUID>.jpg. Its media
    // validator already required this 77-character, two-UUID filename.
    static func workspacePhotoName(for attemptID: UUID) -> String {
        "\(attemptID.uuidString.lowercased())-eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.jpg"
    }

    // Build 8: DataManager.swift keys; AppData/User/Cafe/Visit/CafeExperienceModels
    // Codable fields. JSONEncoder's default Date format is seconds since 2001.
    static var journal: String { """
    {
      "currentUser":{"id":"\(owner)","username":"build8_owner","displayName":"Build 8 owner","location":"","bio":""},
      "cafes":[{"id":"\(cafe)","name":"Build 8 cafe","address":"Fixture lane","isFavorite":true,"wantToTry":false,"averageRating":4.5,"visitCount":1}],
      "personalLibraryCafeIDs":["\(cafe)"],
      "visits":[{"id":"\(visit)","cafeId":"\(cafe)","userId":"\(owner)","createdAt":1000,
        "drinkType":"Coffee","caption":"Build 8 memory","notes":"Private build 8 note","context":"Cafe",
        "photos":["build8-journal"],"posterPhotoIndex":0,"ratings":{},"ratingCriteria":[],"overallScore":4.5,
        "cafeSessionID":"\(session)","cafeSessionSipOrder":1,"cafeSessionSipRole":"primary",
        "visibility":"Private","likeCount":0,"likedByUserIds":[],"comments":[],"mentions":[]}],
      "cafeSessions":[{"id":"\(session)","ownerUserID":"\(owner)","cafeID":"\(cafe)","startedAt":900,
        "status":"complete","visibility":"Private","primaryVisitID":"\(visit)","visitIDs":["\(visit)"]}],
      "ratingTemplate":{"categories":[]}
    }
    """ }

    // Build 8: SipDraft.swift:296, private stored v3 keys; SipDraftStore ISO8601.
    // All nonoptional old fields are present; new Home V3 fields are absent.
    static func homeDraft(phase: String) -> String { """
    {
      "id":"\(draft)","ownerUserID":"\(owner)","createdAt":"2026-09-16T12:00:00Z","updatedAt":"2026-09-16T12:01:00Z",
      "captureMode":"addDetails","launchContext":{"source":"brewAgain","sourceRecipeIdentityID":"\(recipe)","sourceRecipeVersion":"1","returnTab":4},
      "context":"Home","locationName":"Home Brew","drinkType":"Coffee","customDrinkType":"","drinkName":"Build 8 private make",
      "overallScore":4.5,"socialCaption":"","privateNotes":"Keep this draft note private","visibility":"Private",
      "ratingCriteria":[],"orderNotes":"","tags":[],"companions":[],"brewMethod":"Espresso","equipment":"Private grinder",
      "brewDetails":{"beans":"Build 8 beans","doseGrams":18,"yieldGrams":36,"brewTimeSeconds":28,"coffeeBag":{"name":"Build 8 beans","roaster":"Fixture roaster"}},
      "localPhotoNames":["photo-0.jpg"],"posterPhotoIndex":0,"uploadState":"local","v3Step":"setup",
      "v3RawNoteVisibility":"Private","v3HomeCoffeeBagID":"\(bag)","v3HomeWorkbenchPhase":"\(phase)","v3HomeRecipeDecision":"create_new_version",
      "v3HomeComparisonSource":{"id":"\(attempt)","capturedAt":"2026-09-15T12:00:00Z","drinkName":"Previous private make","brewMethod":"Espresso","equipment":"Private grinder","brewDetails":{"doseGrams":18,"yieldGrams":36}}
    }
    """ }

    // Build 8 already wrote PendingVisitSubmissionOutbox(version:2). Phase is
    // its Int raw value; completedPhotoObjectPaths did not exist in this source.
    static var outbox: String { """
    {"version":2,"records":[\(outboxRecord(finalized: false)),\(outboxRecord(finalized: true))]}
    """ }

    private static func outboxRecord(finalized: Bool) -> String {
        let id = finalized ? finalizedVisitText : visitText
        let receipts = finalized ? ",\"remoteFinalizedAt\":300,\"uploadedPhotoURLs\":[\"https://example.invalid/build8-photo.jpg\"]" : ""
        return """
        {"id":"\(id)","userId":"\(owner)","entryContext":"Home","drinkType":"Coffee","drinkSubtype":"Build 8 make",
          "caption":"Build 8 frozen publication","notes":"Private recovery note","visibility":"Friends","ratings":{},"overallScore":4.5,
          "ratingTemplate":{"categories":[]},"posterPhotoIndex":0,"localPhotoNames":["photo-0.jpg"],
          "objectPaths":["\(ownerText)/\(id)/eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.jpg"],"createdAt":\(finalized ? 200 : 100),
          "phase":\(finalized ? 2 : 1),"finalizationRequestedAt":\(finalized ? 250 : 150)\(receipts),
          "taggedCompanions":[{"userID":"\(otherOwner)","displayName":"Fixture friend","username":"fixture_friend"}],
          "homeAttemptID":"\(attempt)","homeRecipeAttachments":[{"versionID":"\(version)","audience":"friends","acknowledgesSharing":true}]}
        """
    }

    // Build 8 HomeRecipeWorkspace.swift:1/308/338/378/410. Default numeric Date
    // codec; old .coffee, custom fields without stableKey, and no phase/actual
    // customFields/manualRating/ratingCriteria/sensorySnapshot/publicationStatus.
    static var workspace: String { """
    {"schemaVersion":1,"remoteRevision":7,
      "recipes":[{"id":"\(recipe)","isPinned":true,"isArchived":false,"nextTimeNote":"Keep the original recipe",
        "versions":[{"id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","number":1,"createdAt":100,"content":\(recipeContent(method: "pour_over"))},
          {"id":"\(version)","number":2,"createdAt":200,"content":\(recipeContent(method: "cold_brew"))}]}],
      "attempts":[\(homeAttempt(id: attempt.uuidString, saved: true))],
      "attemptDrafts":[\(homeAttempt(id: visitText, saved: false))],"recipeDrafts":[],
      "sessions":[{"id":"\(session)","attempt":\(homeAttempt(id: visitText, saved: false)),"startedAt":1000,"stepIndex":1,
        "completedIngredientIDs":[],"preparedRecipeIDs":[],"reminderEnabled":true},
        {"id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd","attempt":\(homeAttempt(id: attempt.uuidString, saved: true)),"startedAt":100,
          "stepIndex":2,"completedIngredientIDs":[],"preparedRecipeIDs":[],"reminderEnabled":false,"finishedAt":400}],
      "savedReferences":[{"recipeID":"\(recipe)","versionID":"\(version)","name":"Build 8 coffee recipe"}]}
    """ }

    private static func recipeContent(method: String) -> String { """
    {"name":"Build 8 coffee recipe","template":"coffee","method":"\(method)",
      "targets":{"dose":20,"ratio":15,"calculation":"ratio","grind":"12","dilution":"","steepSeconds":57600},
      "ingredients":[{"id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","name":"Water","amount":300,"unit":"g"}],
      "steps":[{"id":"ffffffff-ffff-4fff-8fff-ffffffffffff","instruction":"Prepare with care","waterMode":"cumulative"}],
      "fields":[{"id":"12121212-1212-4212-8212-121212121212","label":"Bloom target","kind":"number","value":"60","unit":"g","choices":[],"isVisible":true}],
      "hiddenFields":[],"servings":1,"yieldDescription":"","sourceURL":"","creatorCredit":"","tags":["build8"],"notes":"Original instructions",
      "coffee":{"name":"Build 8 beans","roaster":"Fixture roaster"},"equipment":[]}
    """ }

    private static func homeAttempt(id: String, saved: Bool) -> String {
        let savedFields = saved ? ",\"savedAt\":400,\"publicationDraftID\":\"\(draft)\"" : ""
        return """
        {"id":"\(id)","createdAt":300,"name":"Build 8 private make","recipe":{"recipeID":"\(recipe)","versionID":"\(version)"},
          "targets":\(recipeContent(method: "cold_brew")),"preparation":\(recipeContent(method: "cold_brew")),
          "actuals":{"dose":20,"output":300,"grind":"12","dilution":"1:1"},"rating":4.5,"reaction":"Balanced",
          "privateNote":"Private build 8 reflection","nextTimeNote":"Try a little finer","makeAgain":"with_a_tweak","photoNames":["\(id.lowercased())-eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee.jpg"]\(savedFields)}
        """
    }

    // Build 8 HomeLibraryStore.swift uses ISO8601, unlike workspace-v1.json.
    static var library: String { """
    {"bags":[{"id":"\(bag)","ownerUserID":"\(owner)","roaster":"Fixture roaster","name":"Build 8 beans","producer":"Fixture producer",
      "origin":"Colombia","process":"Washed","variety":"Caturra","roastLevel":"Light","tastingNotes":"Citrus","startingWeightGrams":250,
      "remainingWeightGrams":175,"status":"open","localPhotoPath":"bag-photos/\(bagText).jpg","privatePhotoPath":"\(ownerText)/bags/\(bagText).jpg",
      "createdAt":"2026-09-16T12:00:00Z","updatedAt":"2026-09-16T12:01:00Z"}],
      "equipment":[{"id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd","ownerUserID":"\(owner)","role":"grinder","nickname":"Private grinder",
        "brand":"Fixture brand","model":"Fixture model","notes":"Private setting","createdAt":"2026-09-16T12:00:00Z","updatedAt":"2026-09-16T12:01:00Z"}],
      "recentSetups":[{"id":"\(attempt)","capturedAt":"2026-09-16T12:00:00Z","drinkName":"Build 8 private make","brewMethod":"Espresso","equipment":"Private grinder",
        "brewDetails":{"doseGrams":18,"yieldGrams":36,"coffeeBag":{"name":"Build 8 beans","roaster":"Fixture roaster"},
          "equipmentSnapshots":[{"role":"grinder","displayName":"Private grinder","brand":"Fixture brand","model":"Fixture model"}]}}],
      "updatedAt":"2026-09-16T12:01:00Z"}
    """ }
}
