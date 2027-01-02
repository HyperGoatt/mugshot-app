import Foundation
import Testing
@testable import testMugshot

struct RecipeGuideTests {
    @Test func onlyFamiliarIngredientWordsNarrowAStep() {
        let milk = HomeRecipeIngredient(name: "Oat milk")
        let syrup = HomeRecipeIngredient(name: "Strawberry syrup")
        let ice = HomeRecipeIngredient(name: "Ice")
        let items = [milk, syrup, ice]
        #expect(RecipeGuideLogic.visible(items, for: "Stir syrup into the milk.") == [milk, syrup])
        #expect(RecipeGuideLogic.visible(items, for: "Slice berries.") == items)
        #expect(RecipeGuideLogic.visible(items, for: "Combine everything.") == items)
        let manual = HomePreparationStep(instruction: "Combine everything.", ingredientIDs: [syrup.id])
        #expect(RecipeGuideLogic.visible(items, step: manual) == [syrup])
        #expect(RecipeGuideLogic.visible([ice, milk], step: manual) == [ice, milk])
    }

    @Test func timersSurviveBackgroundTimeAndStopAtZero() {
        let start = Date(timeIntervalSince1970: 100)
        #expect(RecipeGuideLogic.clock(start: start, duration: 45, now: start.addingTimeInterval(44.99)) == "00:01")
        #expect(RecipeGuideLogic.clock(start: start, duration: 45, now: start.addingTimeInterval(165)) == "Time’s up")
        #expect(RecipeGuideLogic.clock(start: start, duration: nil, now: start.addingTimeInterval(3620)) == "1:00:20")
        #expect(RecipeGuideLogic.clock(start: start, duration: nil, now: start.addingTimeInterval(-1)) == "00:00")
    }

    @Test func durationMustHaveARealSource() {
        #expect(RecipeGuideLogic.duration(.init(instruction: "Pour in 45 ml.")) == nil)
        #expect(RecipeGuideLogic.duration(.init(instruction: "Bloom for 45 seconds.")) == 45)
        #expect(RecipeGuideLogic.duration(.init(instruction: "Leave for 1–2 minutes.")) == nil)
        #expect(RecipeGuideLogic.duration(.init(instruction: "Bloom for 45 seconds.", waitSeconds: 30)) == 30)
    }

    @Test func editingARecipeCannotRetargetAnInterruptedBatch() throws {
        let old = HomeRecipeReference(recipeID: UUID(), versionID: UUID())
        let revised = HomeRecipeReference(recipeID: old.recipeID, versionID: UUID())
        var base = HomeRecipeContent(name: "Vanilla", template: .component)
        base.steps = [.init(instruction: "Stir"), .init(instruction: "Steep")]
        var paused = HomeBatch(recipe: old, content: base, note: "Remember", stepIndex: 1, timerStartedAt: .now)
        #expect(RecipeGuideLogic.batchDraft(paused, for: revised, content: base, step: 0, logging: false) == nil)
        let resumed = try #require(RecipeGuideLogic.batchDraft(paused, for: old, content: base, step: nil, logging: false))
        #expect(resumed.stepIndex == 1 && resumed.timerStartedAt == paused.timerStartedAt)
        let logging = try #require(RecipeGuideLogic.batchDraft(paused, for: old, content: base, step: nil, logging: true))
        #expect(logging.note == "Remember" && logging.timerStartedAt == nil && logging.id == paused.id)
        paused.savedAt = .now
        #expect(RecipeGuideLogic.batchDraft(paused, for: old, content: base, step: 0, logging: true) == nil)
    }

    @Test func linkedBatchBelongsToExactComponentVersion() {
        let part = HomeRecipeReference(recipeID: UUID(), versionID: UUID())
        let older = HomeRecipeReference(recipeID: part.recipeID, versionID: UUID())
        let item = HomeRecipeIngredient(name: "Syrup", amount: 15, unit: "ml", recipe: part)
        var batch = HomeBatch(recipe: part, content: .starting(.component))
        let selection = [part.recipeID: batch.id]
        #expect(RecipeGuideLogic.checked(selection, in: [item], batches: [batch]) == nil)
        batch.savedAt = .now
        #expect(RecipeGuideLogic.checked(selection, in: [item], batches: [batch]) == selection)
        #expect(RecipeGuideLogic.checked(selection, in: [], batches: [batch]) == nil)
        let mixed = [item, HomeRecipeIngredient(name: "Syrup", recipe: older)]
        #expect(!RecipeGuideLogic.canSelect(part, in: mixed))
        #expect(RecipeGuideLogic.checked(selection, in: mixed, batches: [batch]) == nil)
        batch.recipe = older
        #expect(RecipeGuideLogic.checked(selection, in: [item], batches: [batch]) == nil)
    }
}
