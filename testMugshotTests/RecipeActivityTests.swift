import Foundation
import Testing
@testable import testMugshot

@MainActor
struct RecipeActivityTests {
    private func withLibrary(_ test: (HomeRecipeWorkspaceStore, LocalAccountScope) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        let owner = LocalAccountScope.user(UUID())
        store.activate(owner)
        try test(store, owner)
    }

    @Test func privateBatchResumesSeparatelyAndIsLinkedOnlyByChoice() throws {
        try withLibrary { store, owner in
            let syrup = HomeRecipeContent(name: "Vanilla bean syrup", template: .component)
            let id = try store.saveRecipe(.init(content: syrup))
            let reference = try #require(store.workspace.record(id)?.reference)
            var batch = HomeBatch(recipe: reference, content: syrup, yield: "300 ml", note: "Use half", stepIndex: 2)
            batch.logging = true
            try store.saveBatch(batch, owner: owner, finish: false)
            store.activate(.guest)
            #expect(throws: RecipeImportError.self) { try store.saveBatch(batch, owner: owner, finish: true) }
            #expect(store.workspace.batchDraft(for: id) == nil)
            store.activate(owner)
            #expect(store.workspace.batchDraft(for: id)?.logging == true)
            #expect(store.workspace.batchDraft(for: id)?.stepIndex == 2)
            var cup = HomeRecipeContent.namedCup("Oat latte")
            cup.ingredients = [.init(name: syrup.name, amount: 10, unit: "ml", recipe: reference)]
            var draft = RecipeUse(content: cup, action: .capture, componentBatches: [id: batch.id]).draft(ownerID: owner.userID)
            draft.recipeGuideDuration = 40
            let sip = draft.homeAttempt(content: cup, reference: nil, baseline: nil, photos: [])
            #expect(throws: HomeRecipeWorkspaceError.self) { try store.saveAttempt(sip) }
            try store.saveBatch(batch, owner: owner, finish: true)
            let saved = try #require(store.workspace.batches(for: id).first)
            batch.note = "Stale lifecycle write"
            try store.saveBatch(batch, owner: owner, finish: false)
            try store.saveBatch(batch, owner: owner, finish: true)
            #expect(store.workspace.batches(for: id) == [saved])
            #expect(store.workspace.batchDraft(for: id) == nil)
            #expect(store.workspace.attempts.isEmpty)
            #expect(store.workspace.usualCup == nil)
            try store.saveAttempt(sip)
            #expect(store.workspace.attempts.first?.componentBatches == [id: batch.id])
            #expect(store.workspace.repeatDrink(sip).componentBatches == nil)
            let post = draft.reviewedHomePublication(for: sip.id)
            #expect(post.componentBatches == nil && post.recipeGuideDuration == nil && post.recipeCup == nil)
            let invalid = HomeBatch(recipe: reference, content: cup)
            #expect(throws: HomeRecipeWorkspaceError.self) { try store.saveBatch(invalid, owner: owner, finish: true) }
        }
    }

    @Test func nextUpIsConsumedByOneNewSaveAndNoRetry() throws {
        try withLibrary { store, owner in
            let id = try store.saveRecipe(.init(content: .namedCup("Iced strawberry matcha")))
            try store.setNextUp(id, owner: owner)
            try store.toggleFavorite(id, owner: owner)
            let folder = try store.createFolder("Weekend", owner: owner)
            try store.toggleMember(id, in: folder, owner: owner)
            let record = try #require(store.workspace.record(id))
            var first = HomeAttemptRecord.fresh(from: record)
            first.rating = 4.2
            first.privateNote = "Only me"
            try store.saveAttempt(first)
            #expect(store.workspace.library.nextUp == nil)
            try store.setNextUp(id, owner: owner)
            try store.saveAttempt(first)
            store.activate(.guest)
            #expect(throws: RecipeImportError.self) { try store.toggleFavorite(id, owner: owner) }
            #expect(store.workspace.library.favorites.isEmpty)
            store.activate(owner)
            #expect(store.workspace.library.nextUp == id)
            #expect(store.workspace.library.favorites == [id])
            #expect(store.workspace.library.folders.first?.members == [id])
            #expect(store.workspace.cups(for: id).count == 1)
            #expect(store.workspace.usualCup?.id == first.id)
            let fresh = store.workspace.repeatDrink(first)
            #expect(fresh.id != first.id && fresh.rating == nil && fresh.privateNote.isEmpty)
            let old = #"{"receipts":{},"covers":{},"setups":{},"pendingDefaults":[]}"#
            let legacy = try JSONDecoder().decode(RecipeCollection.self, from: Data(old.utf8))
            #expect(legacy.folders.isEmpty && legacy.favorites.isEmpty && legacy.batches.isEmpty)
            #expect(legacy.merging(store.workspace.library).folders.first?.id == folder)
        }
    }

    @Test func exactCupSurvivesRecipeEditAndSuggestionsAreOptIn() throws {
        try withLibrary { store, owner in
            var base = HomeRecipeContent.namedCup("Matcha")
            base.ingredients = [.init(name: "Oat milk", amount: 180, unit: "ml"),
                                .init(name: "Strawberry syrup", amount: 25, unit: "ml")]
            let id = try store.saveRecipe(.init(content: base))
            let record = try #require(store.workspace.record(id))
            var first = HomeAttemptRecord.fresh(from: record)
            first.nextTimeNote = "Try 15 ml next time."
            #expect(first.suggestedCup == nil)
            first.preparation?.ingredients[1].amount = 20
            #expect(first.suggestedCup?.ingredients[1].amount == 15)
            #expect(first.preparation?.ingredients[1].amount == 20)
            for phrase in ["Try 1/2 ml", "Don’t try 15 ml", "Try 15-20 ml", "Try 10 ml less"] {
                first.nextTimeNote = phrase
                #expect(first.suggestedCup == nil)
            }
            try store.setHomePin(recipe: id)
            try store.saveAttempt(first)
            #expect(store.workspace.usualCup?.preparation?.ingredients[1].amount == 25)
            try store.setHomePin(attempt: first.id)
            #expect(store.workspace.usualCup?.preparation?.ingredients[1].amount == 20)
            first.nextTimeNote = "Try 10 ml or 15 ml"
            #expect(first.suggestedCup == nil)
            var reordered = first
            reordered.preparation?.ingredients.reverse()
            #expect(reordered.differences(from: first).isEmpty)
            let version = try #require(record.current)
            base.ingredients[1].amount = 30
            _ = try store.saveRecipe(.init(recipeID: id, baseVersionID: version.id, content: base))
            let repeatCup = store.workspace.repeatDrink(first)
            #expect(repeatCup.recipe?.versionID == version.id)
            #expect(repeatCup.preparation?.ingredients[1].amount == 20)
            #expect(store.workspace.record(id)?.current?.content.ingredients[1].amount == 30)
        }
    }

    @Test func onlyApprovedDirectionsCanTravelToOneAudience() throws {
        try withLibrary { store, owner in
            var cup = HomeRecipeContent.namedCup("My latte")
            cup.ingredients = [.init(name: "Milk", amount: 100, unit: "ml")]
            cup.steps = [.init(instruction: "Pour"), .init(instruction: "Private", isHidden: true)]
            cup.notes = "Private"
            cup.equipment = [.init(role: .grinder, displayName: "Private")]
            let id = try store.saveRecipe(.init(content: cup))
            let original = try #require(store.workspace.record(id)?.reference)
            var draft = RecipeUse(content: cup, reference: original, action: .capture).draft(ownerID: owner.userID)
            draft.visibility = .everyone
            #expect(draft.permittedAttachments(in: store.workspace).isEmpty)
            draft.approvedRecipe = try store.approveDirections(for: draft, audience: .friends)
            let retry = try store.approveDirections(for: draft, audience: .friends)
            #expect(retry == draft.approvedRecipe)
            #expect(store.workspace.recipes.count == 2)
            let attachments = draft.permittedAttachments(in: store.workspace)
            let attachment = try #require(attachments.first)
            #expect(attachment.versionID != original.versionID && attachment.audience == "friends")
            let approved = try #require(draft.approvedRecipe)
            let actual = try #require(store.workspace.version(approved.edition)?.content)
            #expect(actual.steps.count == 1 && actual.notes.isEmpty && actual.equipment.isEmpty)
            #expect(store.workspace.libraryItems.map(\.id) == [id])
            let post = draft.reviewedHomePublication(for: draft.id)
            #expect(post.permittedAttachments(in: store.workspace) == attachments)
            draft.recipeCup?.ingredients[0].amount = 25
            #expect(draft.permittedAttachments(in: store.workspace).isEmpty)
            draft.recipeCup = cup
            draft.visibility = .private
            draft.restrictHomeAudience()
            #expect(draft.approvedRecipe == nil)
            cup.sourceURL = "https://example.com/treat"
            #expect(cup.directionsForPost == nil)
            cup.sourceURL = ""
            cup.sourceVersionID = UUID()
            #expect(cup.directionsForPost == nil)
        }
    }
}
