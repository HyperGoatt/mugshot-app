import Foundation
import UIKit
import Testing
@testable import testMugshot

struct PrivateCoverTests {
    @Test func choicesArePerOwnerAndCanBeRestoredWithoutAFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = PrivateCoverFiles(root: root.appendingPathComponent("owner-A"))
        let b = PrivateCoverFiles(root: root.appendingPathComponent("owner-B"))
        let id = UUID()
        try a.save(.hidden, for: .recipe(id))
        #expect(a.choice(for: .recipe(id)) == .hidden)
        #expect(b.choice(for: .recipe(id)) == .automatic)
        #expect(a.choice(for: .cafe(id)) == .automatic)
        try a.save(.automatic, for: .recipe(id))
        #expect(a.choice(for: .recipe(id)) == .automatic)
    }

    @Test func chosenPhotoAndDraftRemainScopedThroughRelaunch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let a = PrivateCoverFiles(root: root.appendingPathComponent("owner-A"))
        let b = PrivateCoverFiles(root: root.appendingPathComponent("owner-B"))
        let id = UUID()
        let bytes = Data([10, 23, 54])
        try a.save(.ownerPhoto(bytes), for: .cafe(id))
        try a.saveDraftPhoto(bytes, id: id)
        let again = PrivateCoverFiles(root: a.root)
        #expect(again.choice(for: .cafe(id)) == .ownerPhoto(bytes))
        #expect(again.draftPhoto(id) == bytes)
        #expect(b.draftPhoto(id) == nil)
        #expect(b.choice(for: .cafe(id)) == .automatic)
        #expect(throws: NSError.self) { try again.save(.ownerPhoto(bytes), for: .recipe(id)) }
        #expect(throws: NSError.self) { try again.saveDraftPhoto(Data(count: 1_500_001), id: id) }
        again.removeDraftPhoto(id)
        #expect(a.draftPhoto(id) == nil)
        #expect(again.choice(for: .cafe(id)) == .ownerPhoto(bytes))
    }

    @Test @MainActor func verifiedAdoptionIsNarrowAndPreservesExistingOwnerDrafts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        let owner = UUID()
        let account = PrivateCoverFiles(root: store.directory(.user(owner)))
        let guest = PrivateCoverFiles(root: store.directory(.guest))
        let id = UUID()
        let draft = HomeRecipeEditorDraft(content: .starting(.drink))
        var collision = HomeRecipeEditorDraft(content: .starting(.drink))
        collision.content.name = "Account"
        store.activate(.user(owner))
        try store.saveDraft(collision)
        try account.saveDraftPhoto(Data([5]), id: collision.id)
        store.activate(.guest)
        collision.content.name = "Guest"
        try store.saveDraft(collision)
        try store.saveDraft(draft)
        let saved = try store.saveRecipe(.init(content: .init(name: "Mint matcha")))
        try guest.save(.hidden, for: .recipe(saved))
        try guest.save(.ownerPhoto(Data([4])), for: .cafe(saved))
        try guest.saveDraftPhoto(Data([3]), id: collision.id)
        try guest.saveDraftPhoto(Data([2]), id: draft.id)
        try guest.saveDraftPhoto(Data([1]), id: id)
        #if DEBUG
        try guest.enable(UUID(), for: .recipe(saved))
        #endif
        try store.adoptGuestWorkspace(for: owner)
        try store.adoptGuestWorkspace(for: owner)
        #expect(account.draftPhoto(draft.id) == Data([2]))
        #expect(account.draftPhoto(collision.id) == Data([5]))
        #expect(account.draftPhoto(id) == nil)
        #expect(account.choice(for: .recipe(saved)) == .hidden)
        #expect(account.choice(for: .cafe(saved)) == .automatic)
        #if DEBUG
        #expect(account.receipt(for: .recipe(saved)) == nil)
        #endif
        try store.discardRecipeDraft(id: draft.id)
        #expect(account.draftPhoto(draft.id) == nil)
    }

    @Test func nameAloneIsEnoughAndEmptyEditorRowsDoNotBecomeIngredients() throws {
        var draft = HomeRecipeEditorDraft(content: .starting(.drink))
        draft.content.name = "  Iced oat latte  "
        draft.content.ingredients.append(.init(unit: ""))
        draft.content.steps.append(.init())
        let recipe = try RecipeBuilderModel.prepared(draft)
        #expect(recipe.content.name == "Iced oat latte")
        #expect(recipe.content.ingredients.isEmpty)
        #expect(recipe.content.steps.isEmpty)
        #expect(draft.content.steps.count == 1)
        draft.content.name = " "
        #expect(throws: HomeRecipeWorkspaceError.self) { try RecipeBuilderModel.prepared(draft) }
    }

    @Test func editingPreservesPrivateSourceAndOriginalIngredientLink() throws {
        let ref = HomeRecipeReference(recipeID: UUID(), versionID: UUID())
        var draft = HomeRecipeEditorDraft(recipeID: UUID(), baseVersionID: UUID(), content: .starting(.drink))
        draft.content.name = "Vanilla oat latte"
        draft.content.creatorCredit = "@example"
        draft.content.sourceURL = "https://www.instagram.com/reel/Example"
        draft.content.sourceReuseAllowed = false
        draft.content.hiddenFields = ["grinder"]
        let ingredient = HomeRecipeIngredient(name: "Vanilla syrup", amount: 15, unit: "ml", recipe: ref)
        draft.content.ingredients = [ingredient]
        draft.content.steps = [.init(instruction: "Stir", waitSeconds: 20, ingredientIDs: [ingredient.id]),
                               .init(isHidden: true)]
        let saved = try RecipeBuilderModel.prepared(draft)
        #expect(saved == draft)
        draft.content.sourceVersionID = UUID()
        #expect(throws: HomeRecipeWorkspaceError.self) { try RecipeBuilderModel.prepared(draft) }
    }

    #if DEBUG
    @MainActor private func thumbnail(_ color: UIColor) throws -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 400)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
        }
        let cg = try #require(image.cgImage)
        return try #require(SocialMovieReader.jpeg(cg))
    }

    @MainActor @Test func recipeAndCafePostersReopenOfflineAndStayOutOfSharedStorage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = PrivateCoverFiles(root: root.appendingPathComponent("account-a"))
        let other = PrivateCoverFiles(root: root.appendingPathComponent("account-b"))
        let id = UUID(), receipt = UUID()
        let first = try thumbnail(.brown), second = try thumbnail(.green)
        try files.enable(receipt, for: .recipe(id))
        try files.enable(receipt, for: .cafe(id))
        try files.savePoster(first, ticket: receipt, for: .recipe(id))
        try files.savePoster(second, ticket: receipt, for: .cafe(id))
        SocialPosterGallery.shared.clear()
        let reopened = PrivateCoverFiles(root: files.root)
        #expect(reopened.poster(.recipe(id), ticket: receipt) == first)
        #expect(reopened.poster(.cafe(id), ticket: receipt) == second)
        #expect(reopened.choice(for: .recipe(id)) == .automatic)
        #expect(other.poster(.cafe(id), ticket: receipt) == nil)
        let folder = files.root.appendingPathComponent("private-covers")
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(reopened.draftPhoto(id) == nil)
        try reopened.savePoster(second, ticket: receipt, for: .recipe(id), selected: true)
        #expect(files.poster(.recipe(id), ticket: receipt) == second)
        let all = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(all.filter { $0.pathExtension == "poster" }.count == 2)
        #expect(UIImage(data: second) != nil)
        #expect(second.count <= 196_608)
    }

    @MainActor @Test func replacementAndStaleWorkCannotReviveOrMisattributePosters() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = PrivateCoverFiles(root: root)
        let key = PrivateCoverTarget.cafe(UUID())
        let first = UUID(), second = UUID()
        let photo = try thumbnail(.yellow)
        try files.enable(first, for: key)
        try files.savePoster(photo, ticket: first, for: key)
        try files.enable(second, for: key)
        #expect(files.poster(key, ticket: first) == nil)
        #expect(files.poster(key, ticket: second) == nil)
        #expect(throws: NSError.self) { try files.savePoster(photo, ticket: first, for: key) }
        try files.savePoster(photo, ticket: second, for: key)
        files.retirePoster(for: key, matching: first)
        #expect(files.poster(key, ticket: second) == photo)
        try files.save(.ownerPhoto(photo), for: key)
        #expect(files.poster(key, ticket: second) == nil)
        #expect(throws: NSError.self) { try files.savePoster(photo, ticket: second, for: key) }
        files.retirePoster(for: key, matching: second)
        #expect(files.choice(for: key) == .ownerPhoto(photo))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("private-covers").path)
        #expect(remaining == [key.key])
    }

    @MainActor @Test func recipeArchiveRetiresCoverWithoutChangingPersonalMedia() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let files = PrivateCoverFiles(root: store.directory(.guest))
        let id = try store.saveRecipe(HomeRecipeEditorDraft(content: .namedCup("Matcha")))
        let ticket = UUID()
        try files.enable(ticket, for: .recipe(id))
        try files.savePoster(thumbnail(.green), ticket: ticket, for: .recipe(id))
        #expect(store.workspace.referencedPhotoNames.isEmpty)
        try store.mutate { $0.recipes[0].isArchived = true }
        #expect(files.receipt(for: .recipe(id)) == nil)
        #expect(files.poster(.recipe(id), ticket: ticket) == nil)
    }

    @Test func replacingOrHidingCoverRetiresAutomaticGrant() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = PrivateCoverFiles(root: root)
        let id = UUID()
        try files.enable(UUID(), for: .cafe(id))
        try files.enable(UUID(), for: .recipe(id))
        try files.save(.ownerPhoto(Data([1, 2])), for: .cafe(id))
        try files.save(.hidden, for: .recipe(id))
        #expect(files.receipt(for: .cafe(id)) == nil)
        #expect(files.receipt(for: .recipe(id)) == nil)
    }

    @Test func onlySingleCompletedStandaloneBatchCanSupplyItsOwnImage() {
        let owner = LocalAccountScope.user(UUID())
        let other = LocalAccountScope.user(UUID())
        let id = UUID()
        var recipe = RecipeReader.read("Bean syrup\n60 g sugar\n100 ml water\nStir until dissolved.")
        recipe.asComponent = true
        var ticket = SocialTicket(owner: owner.defaultsComponent, source: "https://www.instagram.com/reel/Example",
                                  findings: .init(recipes: [recipe]))
        ticket.confirm(.whenReady)
        #expect(SocialPosterOrigin(ticket: ticket, owner: owner) == nil)
        ticket.complete(recipe.id, record: id)
        #expect(SocialPosterOrigin(ticket: ticket, owner: owner)?.target == .recipe(id))
        #expect(SocialPosterOrigin(ticket: ticket, owner: other) == nil)
        ticket.excluded.insert(UUID())
        #expect(SocialPosterOrigin(ticket: ticket, owner: owner) == nil)
        var cleared = ticket
        cleared.clearUnfinished()
        #expect(SocialPosterOrigin(ticket: cleared, owner: owner) == nil)
        ticket.excluded = []
        ticket.findings.incomplete = true
        #expect(SocialPosterOrigin(ticket: ticket, owner: owner) == nil)
    }

    @Test func unknownSubjectAndUnverifiedBranchesNeverQualify() {
        let id = UUID()
        let owner = LocalAccountScope.user(UUID())
        let other = LocalAccountScope.user(UUID())
        let item = SocialTicket.SavedItem(id: id, kind: .cafe, name: "Daylight", parts: [])
        let single = SocialPosterOrigin(item: item, branch: "place.1", owner: owner)
        #expect(single.matches(.cafe(id), branch: "place.1", owner: owner))
        #expect(!single.matches(.cafe(id), branch: nil, owner: owner))
        #expect(!single.matches(.cafe(id), branch: "place.2", owner: owner))
        #expect(!single.matches(.cafe(id), branch: "place.1", owner: other))
        #expect(!single.matches(.recipe(id), branch: nil, owner: owner))
        let batch = SocialPosterOrigin(item: .init(id: id, kind: .component, name: "Foam", parts: []),
                                       branch: nil, owner: owner)
        #expect(batch.matches(.recipe(id), branch: nil, owner: owner))
        let mixed = SocialPosterOrigin(item: .init(id: id, kind: .component, name: "Foam", parts: ["Latte"]),
                                       branch: nil, owner: owner)
        #expect(!mixed.matches(.recipe(id), branch: nil, owner: owner))
        #expect(!batch.matches(.recipe(UUID()), branch: nil, owner: owner))
    }

    @Test func linkOnlyTicketsCannotAuthorizeImages() {
        let owner = LocalAccountScope.user(UUID())
        var ticket = SocialTicket(owner: owner.defaultsComponent, source: "https://www.instagram.com/reel/Example", findings: .init())
        ticket.confirm(.linkOnly)
        #expect(SocialPosterOrigin(ticket: ticket, owner: owner) == nil)
    }

    @Test func classifierNeedsSupportingEvidenceForBatchOrInterior() {
        let drink = SocialTicket.SavedItem(id: UUID(), kind: .drink, name: "Iced latte", parts: [])
        let syrup = SocialTicket.SavedItem(id: UUID(), kind: .component, name: "Vanilla syrup", parts: [])
        let foam = SocialTicket.SavedItem(id: UUID(), kind: .component, name: "Lavender foam", parts: [])
        let cafe = SocialTicket.SavedItem(id: UUID(), kind: .cafe, name: "Daylight", parts: [])
        let bottle: [String: Float] = ["bottle": 0.8, "seasonings": 0.12, "drinking_glass": 0.2]
        let jug: [String: Float] = ["jug": 0.1, "smoothie": 0.5, "drink": 0.5]
        let latte: [String: Float] = ["cup": 0.8, "coffee": 0.7]
        let table: [String: Float] = ["table": 0.72, "chair": 0.55]
        #expect(SocialPosterScore.subjectScore(bottle, for: syrup, text: 0) > 0)
        #expect(SocialPosterScore.subjectScore(bottle, for: drink, text: 0) == 0)
        #expect(SocialPosterScore.subjectScore(jug, for: foam, text: 0) > 0)
        #expect(SocialPosterScore.subjectScore(jug, for: syrup, text: 0) == 0)
        #expect(SocialPosterScore.subjectScore(latte, for: foam, text: 0) == 0)
        #expect(SocialPosterScore.subjectScore(latte, for: drink, text: 0) > 0)
        #expect(SocialPosterScore.subjectScore(["mug": 0.8, "illustrations": 0.2], for: drink, text: 0) == 0)
        #expect(SocialPosterScore.subjectScore(table, for: cafe, text: 0) == 0)
        #expect(SocialPosterScore.subjectScore(["table": 0.7, "chair": 0.5, "window": 0.5], for: cafe, text: 0) > 0)
    }

    @Test func rankingRequiresSubjectAndExcludesFacesAndInstructionScreens() {
        var features = SocialPosterScore(subject: 0.9, aesthetic: 0.74, text: 0.03, face: false, utility: false)
        #expect(features.rank != nil)
        features.subject = 0
        #expect(features.rank == nil)
        features.subject = 0.9
        features.face = true
        #expect(features.rank == nil)
        features.face = false
        features.text = 0.4
        #expect(features.rank == nil)
        features.text = 0.01
        features.utility = true
        #expect(features.rank == nil)
    }

    @Test func samplesAreBoundedAndCannotCrossReads() async {
        let first = SocialPosterSamples()
        SocialPosterSamples.$active.withValue(first) {
            for i in 0..<30 { SocialPosterSamples.active?.offer(Data([UInt8(i)]), at: .frame(i)) }
        }
        #expect(SocialPosterSamples.active == nil)
        #expect(first.drain().count <= 4)
        #expect(first.drain().isEmpty)
    }
    #endif
}
