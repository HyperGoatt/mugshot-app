import Foundation
import Testing
import UIKit
@testable import testMugshot

struct RecipeCollectionTests {
    static let caption = """
    Pumpkin latte
    2 shots espresso
    150 ml oat milk
    20 ml pumpkin syrup
    2 tbsp cream cheese cold foam
    Ice to fill
    1. Stir in the syrup.
    2. Add milk and top with foam.
    Pumpkin syrup:
    2 tbsp pumpkin puree
    ½ cup brown sugar
    ½ cup water
    ½ tsp cinnamon
    Simmer until smooth.
    Cream cheese cold foam:
    1 tbsp cream cheese
    3 tbsp heavy cream
    1 tbsp milk
    ¼ tsp vanilla
    Whisk until smooth.
    """

    @Test func isolateServingAmountsFromTwoComponentRecipes() throws {
        let recipe = RecipeReader.read(Self.caption)
        #expect(recipe.drink.name == "Pumpkin latte")
        #expect(recipe.drink.items.count == 5)
        #expect(recipe.drink.steps.count == 2)
        #expect(recipe.components.count == 2)
        let syrup = try #require(recipe.components.first)
        let foam = try #require(recipe.components.last)
        #expect(syrup.items.last?.amount == 0.5)
        #expect(syrup.items.last?.unit == "tsp")
        #expect(foam.items.last?.amount == 0.25)
        #expect(recipe.drink.items.first { $0.componentID == syrup.id }?.amount == 20)
        #expect(recipe.drink.items.first { $0.componentID == foam.id }?.amount == 2)
        #expect(recipe.drink.items.last?.amount == nil)
        #expect(recipe.drink.items.last?.name == "Ice")
        #expect(recipe.drink.items.last?.unit == "to fill")
    }

    @Test func linksAreNotRecipesAndMentionsAreNotComponents() throws {
        let url = try #require(URL(string: "https://www.tiktok.com/@sample/video/123456789?tracking=1"))
        let link = RecipeReader.read("Watch this \(url.absoluteString)")
        #expect(!link.canSave)
        #expect(link.source == "https://www.tiktok.com/@sample/video/123456789")
        #expect(link.creator == "@sample")
        let r = RecipeReader.read("Oat latte\n1 shot espresso\n20 ml store-bought syrup\nA splash of oat milk\nStir over ice.")
        #expect(r.components.isEmpty)
        #expect(r.drink.items.last?.name == "A splash of oat milk")
        #expect(RecipePortion.parse("1–2 pumps syrup").amount == nil)
        #expect(RecipePortion.parse("2½ tbsp sugar").amount == 2.5)
        #expect(RecipePortion.parse("cinnamon · ½ tsp").amount == 0.5)
    }

    @Test func structuredWebsiteKeepsSeparateRecipes() {
        let html = """
        <script type="application/ld+json">{"@graph":[{"@type":"WebSite"},{"@type":"Recipe","name":"Oat latte","recipeIngredient":["150 ml oat milk","2 shots espresso"],"recipeInstructions":[{"@type":"HowToSection","name":"To serve","itemListElement":[{"@type":"HowToStep","text":"Stir over ice."}]}]},{"@type":"Recipe","name":"Tea","recipeIngredient":["1 tea bag"],"recipeInstructions":"Steep in hot water."}]}</script>
        """
        let recipes = RecipeReader.website(html, source: "https://example.org/iced")
        #expect(recipes.map(\.drink.name) == ["Oat latte", "Tea"])
        #expect(recipes.first?.drink.steps == ["Stir over ice."])
        #expect(recipes.first?.components.isEmpty == true)
    }
}

extension RecipeCollectionTests {
    @Test func twoAccountsNeverConsumeEachOthersImports() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let joe = "user." + UUID().uuidString.lowercased()
        let draft = RecipeReader.read(Self.caption)
        let queued = RecipeInboxEntry(draft: draft, owner: joe, confirmed: true)
        try inbox.activate(joe)
        try inbox.put(queued)
        try inbox.put(queued)
        try inbox.activate("guest")
        #expect(try inbox.entries(for: "guest").isEmpty)
        #expect(throws: RecipeImportError.self) { try inbox.put(queued) }
        #expect(throws: RecipeImportError.self) { try inbox.acknowledge(draft.id, owner: joe) }
        try inbox.activate(joe)
        #expect(try inbox.entries(for: joe) == [queued])
        try inbox.acknowledge(draft.id, owner: joe)
        #expect(try inbox.entries(for: joe).isEmpty)
    }

    @MainActor @Test func oneWriteReplaysAfterRelaunchAndNeverSplitsTheDrink() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        let owner = LocalAccountScope.user(UUID())
        store.activate(owner)
        let draft = RecipeReader.read(Self.caption, source: "https://example.org/drink")
        var bad = draft
        bad.drink.items[0].amount = -1
        #expect(throws: HomeRecipeWorkspaceError.self) { try store.accept(bad, owner: owner) }
        #expect(store.workspace.recipes.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.accept(draft, owner: .guest) }
        let drink = try store.accept(draft, owner: owner)
        #expect(store.workspace.recipes.count == 3)
        #expect(store.workspace.attempts.isEmpty)
        let restored = HomeRecipeWorkspaceStore(root: root)
        restored.activate(owner)
        let pending = restored.workspace.pendingOperationID
        #expect(try restored.accept(draft, owner: owner) == drink)
        #expect(restored.workspace.pendingOperationID == pending)
        let latte = try #require(restored.workspace.recipes.first { $0.id == drink })
        let index = RecipeIngredientIndex(restored.workspace)
        #expect(index.uses("cinnamon", in: latte.id))
        #expect(index.via("Cinnamon", in: latte.id) == "Pumpkin syrup")
        #expect(index.uses("oat milk", in: latte.id))
        #expect(index.via("oat milk", in: latte.id) == nil)
        #expect(index.via("milk", in: latte.id) == "Cream cheese cold foam")
        let foam = try #require(latte.current?.content.ingredients.last(where: { $0.recipe != nil })?.recipe)
        #expect(restored.workspace.drinksUsing(foam).map(\.id) == [latte.id])
        #expect(restored.workspace.recipes.count == 3)
    }

    @MainActor @Test func omitComponentKeepPortionAndMatchIngredientByExactVersion() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        var draft = RecipeReader.read(Self.caption)
        draft.components[1].included = false
        let drink = try store.accept(draft, owner: .guest)
        #expect(store.workspace.recipes.count == 2)
        let latte = try #require(store.workspace.recipes.first { $0.id == drink }?.current?.content)
        let foam = try #require(latte.ingredients.first { $0.name == "cream cheese cold foam" })
        #expect(foam.recipe == nil && foam.amount == 2)
        let syrup = try #require(latte.ingredients.compactMap(\.recipe).first)
        var updated = try #require(store.workspace.version(syrup)?.content)
        updated.ingredients.removeAll { $0.name == "cinnamon" }
        _ = try store.saveRecipe(.init(recipeID: syrup.recipeID, baseVersionID: syrup.versionID, content: updated))
        let index = RecipeIngredientIndex(store.workspace)
        #expect(index.uses("Cinnamon", in: drink))
        #expect(!index.uses("Cinnamon", in: syrup.recipeID))
        #expect(!index.uses("Vanilla", in: drink))
        #expect(!index.uses("milk", in: drink))
        #expect(index.uses("oat milk", in: drink))
    }
}

extension RecipeCollectionTests {
    @MainActor @Test func optionalPortionsSurviveInterruptionsWithoutRewritingTheSourceOrAnotherCup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        let owner = LocalAccountScope.user(UUID())
        store.activate(owner)
        let draft = RecipeReader.read(Self.caption, source: "https://example.org/recipe")
        let id = try store.accept(draft, owner: owner)
        let recipe = try #require(store.workspace.record(id))
        let original = try #require(recipe.current?.content)
        #expect(original.method == .espresso)
        let index = try #require(original.ingredients.firstIndex { $0.name.ingredientKey == "pumpkin syrup" })
        var cup = original
        cup.ingredients[index].amount = 15
        cup.coffee = .init(name: "For this cup")
        cup.equipment = [.init(role: .grinder, displayName: "Borrowed")]
        cup.ingredients.append(.init(name: "Topping", unit: ""))
        let oneTime = HomeAttemptRecord.fresh(from: recipe, setup: cup)
        try store.saveAttempt(oneTime)
        #expect(store.workspace.record(id)?.versions.count == 1)
        #expect(store.workspace.library.pendingDefaults.isEmpty)
        #expect(store.workspace.repeatDrink(oneTime).preparation?.ingredients[index].amount == 15)
        var kept = HomeAttemptRecord.fresh(from: recipe, setup: cup)
        kept.rating = 8
        #expect(throws: HomeRecipeWorkspaceError.self) { try store.saveAttempt(kept, keepPortions: true) }
        #expect(store.workspace.library.pendingDefaults.isEmpty)
        kept.rating = 4
        try store.saveAttempt(kept, keepPortions: true)
        let restored = HomeRecipeWorkspaceStore(root: root)
        restored.activate(owner)
        #expect(restored.workspace.library.pendingDefaults == [kept.id])
        #expect(restored.workspace.attempts.count == 2)
        #expect(restored.workspace.record(id)?.versions.count == 1)
        try restored.keepPortions(from: kept.id)
        try restored.keepPortions(from: kept.id)
        try restored.saveAttempt(kept, keepPortions: true)
        #expect(restored.workspace.library.pendingDefaults.isEmpty)
        #expect(restored.workspace.record(id)?.versions.count == 2)
        let latest = try #require(restored.workspace.record(id)?.current?.content)
        #expect(latest.ingredients[index].amount == 15)
        #expect(latest.ingredients.count == original.ingredients.count)
        #expect(latest.coffee == nil && latest.equipment.isEmpty)
        #expect(restored.workspace.record(id)?.original?.content == original)
        #expect(restored.workspace.attempts.first?.targets == original)
        #expect(restored.workspace.attempts.first?.preparation == cup)
        try restored.saveAttempt(.fresh(from: recipe))
        let repeatUse = RecipeUse.repeatSip(try #require(restored.workspace.attempts.last), in: restored.workspace)
        #expect(repeatUse.content.ingredients[index].amount == 20)
        let adjusted = RecipeUse.repeatSip(kept, in: restored.workspace)
        #expect(adjusted.content.ingredients[index].amount == 15)
        #expect(restored.workspace.record(id)?.versions.count == 2)
    }

    @MainActor @Test func staleChangeNeverOverwritesANewerRecipeAndCanBeDismissedSeparately() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let id = try store.accept(RecipeReader.read(Self.caption), owner: .guest)
        let recipe = try #require(store.workspace.record(id))
        var cup = try #require(recipe.current?.content)
        cup.ingredients[0].amount = 3
        let attempt = HomeAttemptRecord.fresh(from: recipe, setup: cup)
        try store.saveAttempt(attempt, keepPortions: true)
        cup.ingredients[0].amount = 4
        _ = try store.saveRecipe(.init(recipeID: id, baseVersionID: recipe.current?.id, content: cup))
        #expect(throws: HomeRecipeWorkspaceError.self) { try store.keepPortions(from: attempt.id) }
        #expect(store.workspace.attempts.count == 1)
        #expect(store.workspace.library.pendingDefaults == [attempt.id])
        try store.forgetPortions(from: attempt.id)
        #expect(store.workspace.record(id)?.current?.content.ingredients[0].amount == 4)
        #expect(store.workspace.library.pendingDefaults.isEmpty)
    }

    @MainActor @Test func oneTimeAndSavedUsesKeepOneFoamAndTwoDrinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let latte = try store.accept(RecipeReader.read(Self.caption), owner: .guest)
        let foam = try #require(store.workspace.record(latte)?.current?.content.ingredients.compactMap(\.recipe).last)
        var drink = RecipeImport()
        drink.drink.name = "Cold brew with foam"
        drink.drink.items = [.init(name: "Cold brew"), .init(name: "Cream cheese cold foam", amount: 1, unit: "tbsp",
            componentID: foam.recipeID, savedVersionID: foam.versionID), .init(name: "Ice")]
        let cup = try drink.drink.content(in: store.workspace, type: .drink, source: "", creator: "")
        let setup = RecipeUse(content: cup, action: .setup).draft(ownerID: nil)
        #expect(setup.recipeCup?.ingredients[1].amount == 1)
        #expect(store.workspace.recipes.count == 3)
        #expect(store.workspace.attempts.isEmpty)
        let cold = try store.accept(drink, owner: .guest)
        #expect(store.workspace.recipes.count == 4)
        #expect(Set(store.workspace.drinksUsing(foam).map(\.id)) == [latte, cold])
        let index = RecipeIngredientIndex(store.workspace)
        #expect(index.uses("Vanilla", in: latte) && index.uses("Vanilla", in: cold))
        #expect(store.workspace.record(latte)?.current?.content.ingredients.first { $0.recipe == foam }?.amount == 2)
    }

    @MainActor @Test func pinAndRecentChooseTwoDistinctDrinksAndRefreshSetup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let tea = HomeAttemptRecord(name: "Tea", preparation: .namedCup("Tea"))
        try store.saveAttempt(tea)
        try store.setHomePin(attempt: tea.id)
        try store.saveAttempt(.init(name: "Iced matcha"))
        try store.saveAttempt(.init(name: "Cortado"))
        try store.saveAttempt(.init(name: "Cortado"))
        #expect(store.workspace.homeShortcuts.map(\.name) == ["Cortado", "Tea"])
        try store.setHomePin(attempt: tea.id)
        #expect(store.workspace.homeShortcuts.map(\.name) == ["Cortado", "Iced matcha"])
        let id = try store.accept(RecipeReader.read(Self.caption), owner: .guest)
        try store.setHomePin(recipe: id)
        let record = try #require(store.workspace.record(id))
        try store.saveAttempt(.fresh(from: record))
        let first = try #require(store.workspace.homeShortcuts.first)
        #expect(store.workspace.homeShortcuts.map(\.name) == ["Pumpkin latte", "Cortado"])
        try store.mutate { state in
            state.library.setups["espresso"] = .init(coffee: .init(name: "Coffee A"),
                equipment: [.init(role: .grinder, displayName: "Burr")])
        }
        #expect(store.workspace.repeatDrink(first).preparation?.coffee?.name == "Coffee A")
        var special = try #require(record.current?.content)
        special.coffee = .init(name: "Coffee B")
        #expect(store.workspace.setup(for: special).coffee?.name == "Coffee B")
        #expect(store.workspace.setup(for: special).equipment.first?.displayName == "Burr")
        #expect(first.preparation?.coffee == nil)
    }

    @MainActor @Test func recipeDraftResumesAtTheSameStepAndReviewOmitsPrivateRecipeDetails() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let id = try store.accept(RecipeReader.read(Self.caption, source: "https://example.org/source"), owner: .guest)
        let record = try #require(store.workspace.record(id))
        let cup = try #require(record.current?.content)
        var draft = RecipeUse(content: cup, reference: record.reference, action: .make).draft(ownerID: nil)
        #expect(draft.recipeGuideStep == 0 && draft.recipeGuideStarted == nil)
        draft.recipeGuideStep = 1
        draft.recipeGuideStarted = Date(timeIntervalSince1970: 10)
        let resumed = try JSONDecoder().decode(SipDraft.self, from: JSONEncoder().encode(draft))
        #expect(resumed.recipeGuideStep == 1 && resumed.recipeGuideStarted == draft.recipeGuideStarted)
        #expect(resumed.recipeCup == cup && resumed.visibility == .private)
        draft.homeNextTimeNote = "Less syrup"
        draft.repeatReminder = "Try the frother"
        draft.privateNotes = "What I liked"
        draft.socialCaption = "Finally tried this"
        draft.visibility = .friends
        draft.rawNoteVisibility = .everyone
        let post = draft.reviewedHomePublication(for: draft.id)
        #expect(post.rawNoteVisibility == .friends)
        #expect(post.homeNextTimeNote.isEmpty && post.repeatReminder == nil)
        #expect(post.launchContext.homeRecipeAttachmentMode == .doNotAttach)
        #expect(!post.includesRecipeBlueprint && !post.brewDetails.hasStructuredData)
        #expect(post.socialCaption == draft.socialCaption)
        var hidden = post
        hidden.visibility = .private
        hidden.restrictHomeAudience()
        #expect(hidden.rawNoteVisibility == .private && hidden.taggedCompanions?.isEmpty == true)
        var other = draft
        other.selectV3Context(.elsewhere)
        #expect(other.recipeCup == nil && other.repeatReminder == nil && other.recipeGuideStarted == nil)
        #expect(other.launchContext.sourceRecipeIdentityID == nil)
    }
}

extension RecipeCollectionTests {
    @Test func finishWithColdFoamIsAnInstructionEvenWithoutAPeriod() {
        let recipe = RecipeReader.read("Maple latte\n2 shots espresso\n150 ml milk\nFinish with cold foam")
        #expect(recipe.drink.items.map(\.name) == ["espresso", "milk"])
        #expect(recipe.drink.steps == ["Finish with cold foam"])
        #expect(recipe.components.isEmpty)
    }

    @Test func oneLineCaptionAndFinalAssemblyDoNotBecomeSyrupInstructions() throws {
        let caption = "Oat latte: 2 shots espresso, 150 ml oat milk, 20 ml pumpkin syrup. Stir over ice."
        let first = RecipeReader.read(caption)
        #expect(first.drink.name == "Oat latte")
        #expect(first.drink.items.map(\.name) == ["espresso", "oat milk", "pumpkin syrup"])
        #expect(first.drink.steps == ["Stir over ice."])
        #expect(first.components.isEmpty)
        let text = "Pumpkin latte\n2 shots espresso\n20 ml pumpkin syrup\nPumpkin syrup:\n1 tsp cinnamon\n1 cup water\nSimmer until smooth.\nTo serve:\nPour over ice."
        let result = RecipeReader.read(text)
        #expect(result.drink.steps == ["Pour over ice."])
        #expect(result.components.first?.steps == ["Simmer until smooth."])
        let uncertain = RecipeReader.read("Latte\n1 shot espresso\n2 shots espresso\nIce to fill\nStir the milk.")
        #expect(uncertain.warnings.count == 1)
        #expect(uncertain.drink.items.map(\.amount) == [1, 2, nil])
        #expect(uncertain.drink.items.last?.name == "Ice")
        #expect(uncertain.drink.items.last?.unit == "to fill")
        let corrected = first.adding("An unrelated title\n5 oz milk")
        #expect(corrected.drink == first.drink)
    }

    @Test func recipeAndMapLinksTakeDifferentRoutesAndInvalidURLsAreNotFetched() {
        let place = URL(string: "https://maps.apple.com/?q=Matcha+Latte")
        #expect(RecipeShareDestination.decide(RecipeReader.read("Recipe"), offeredURL: place, screenshot: false) == .place)
        let source = URL(string: "https://vm.tiktok.com/abc123")
        let urlOnly = RecipeReader.read("https://vm.tiktok.com/abc123?share=1")
        #expect(RecipeShareDestination.decide(urlOnly, offeredURL: source, screenshot: false) == .ask)
        #expect(!urlOnly.canSave && urlOnly.source == "https://vm.tiktok.com/abc123")
        #expect(RecipeShareDestination.decide(RecipeReader.read(Self.caption), offeredURL: source, screenshot: false) == .recipe)
        #expect(RecipeShareDestination.decide(RecipeReader.read(""), offeredURL: nil, screenshot: true) == .ask)
        #expect(RecipeShareDestination.decide(RecipeReader.read(Self.caption), offeredURL: nil, screenshot: true) == .recipe)
        for value in ["https://www.tiktok.com/@a/video/10", "https://instagram.com/p/12/", "https://localhost",
                      "https://something.local/r", "http://example.org", "file:///photo", "https://127.0.0.1/",
                      "https://a:b@example.org", "https://example.org:4000"] {
            #expect(RecipeSourceLoader.readablePage(value) == nil)
        }
        #expect(RecipeSourceLoader.readablePage("https://example.org/recipes/latte?utm_source=friend")?.query == nil)
    }

    @Test func shareSwitchPreservesTheManualInboxAndExistingDrafts() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("NO", forKey: RoadmapFeatureFlags.recipeLibrary)
        #expect(!RoadmapFeatureFlags.isLibraryEnabled(in: defaults))
        defaults.set(true, forKey: RoadmapFeatureFlags.recipeLibrary)
        defaults.set(false, forKey: RoadmapFeatureFlags.recipeShare)
        #expect(RoadmapFeatureFlags.isLibraryEnabled(in: defaults))
        #expect(!RoadmapFeatureFlags.areRecipeSharesEnabled(in: defaults))
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(name))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        let first = RecipeInboxEntry(draft: RecipeReader.read(Self.caption), owner: "guest")
        try inbox.activate("guest")
        try inbox.put(first, fromShare: true)
        try inbox.activate("guest", sharesEnabled: false)
        #expect(throws: RecipeImportError.self) { try inbox.activeOwner() }
        #expect(throws: RecipeImportError.self) { try inbox.put(first, fromShare: true) }
        let second = RecipeInboxEntry(draft: RecipeReader.read("Tea\n1 tea bag"), owner: "guest")
        try inbox.put(second)
        #expect(try inbox.entries(for: "guest").count == 2)
        try inbox.activate("guest")
        #expect(try inbox.activeOwner() == "guest")
        #expect(try inbox.entries(for: "guest").count == 2)
    }
}

extension RecipeCollectionTests {
    @MainActor @Test func privateReviewPreservesOptionalCaptionAndReminderAfterRelaunch() throws {
        var draft = RecipeUse(content: .namedCup("Tea"), action: .capture).draft(ownerID: nil)
        draft.socialCaption = "My morning drink"
        draft.homeMakeAgain = .withATweak
        draft.homeNextTimeNote = "A little less milk"
        draft.privateNotes = "Quiet moment"
        let saved = draft.homeAttempt(content: .namedCup("Tea"), reference: nil, baseline: nil, photos: [])
        #expect(saved.caption == draft.socialCaption)
        #expect(saved.nextTimeNote == draft.homeNextTimeNote && saved.privateNote == draft.privateNotes)
        draft.homeMakeAgain = .yes
        let changed = draft.homeAttempt(content: .namedCup("Tea"), reference: nil, baseline: nil, photos: [])
        #expect(changed.nextTimeNote.isEmpty)
        let restored = try JSONDecoder().decode(HomeAttemptRecord.self, from: JSONEncoder().encode(saved))
        #expect(restored.caption == saved.caption)
        #expect(restored.nextTimeNote == saved.nextTimeNote && restored.privateNote == saved.privateNote)
    }

    @Test func firstCupWithPhotoOrBatchRequiresWriterEvenWithoutCollection() {
        var state = HomeRecipeWorkspace()
        var sip = HomeAttemptRecord(name: "Oat latte")
        sip.coverPhoto = "cover.jpg"
        state.attempts = [sip]
        #expect(state.documentForSync.collection?.supportsRecipeActivity == true)
        sip.coverPhoto = nil
        sip.componentBatches = [UUID(): UUID()]
        state.attempts = [sip]
        #expect(state.documentForSync.collection?.supportsRecipeActivity == true)
        #expect(state.collection == nil)
    }

    @Test func firstLinkedStepInDraftRequiresWriter() {
        var state = HomeRecipeWorkspace()
        var editor = HomeRecipeEditorDraft()
        editor.content.steps = [HomePreparationStep(instruction: "Add milk", ingredientIDs: [UUID()])]
        state.recipeDrafts = [editor]
        #expect(state.documentForSync.collection?.supportsRecipeActivity == true)
        #expect(state.collection == nil)
    }

    @Test func oldWriterOnlyUsedForLegacyFields() throws {
        var state = HomeRecipeWorkspace()
        #expect(!state.requiresLibrarySync)
        var sip = HomeAttemptRecord(name: "Tea")
        sip.caption = "A quiet morning"
        state.attempts = [sip]
        #expect(state.requiresLibrarySync)
        #expect(state.documentForSync.collection?.supportsRecipeActivity == true)
        #expect(state.collection?.supportsRecipeActivity == nil)
        state.attempts.removeAll()
        state.library.pin = .init(attempt: sip.id)
        state.library.pin = nil
        #expect(state.requiresLibrarySync)
        let json = try JSONEncoder().encode(state.documentForSync)
        #expect(try JSONDecoder().decode(HomeRecipeWorkspace.self, from: json).library.pin == nil)
    }

    @MainActor @Test func publicationRetryCannotReplaceAnExistingDraftOrReopenAPublishedPost() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let attempt = HomeAttemptRecord(name: "Tea")
        let publication = UUID()
        try store.saveAttempt(attempt)
        try store.setPublicationDraft(publication, for: attempt.id)
        try store.setPublicationStatus(.failed, for: attempt.id)
        #expect(throws: HomeRecipeWorkspaceError.self) { try store.setPublicationDraft(UUID(), for: attempt.id) }
        try store.setPublicationDraft(publication, for: attempt.id)
        #expect(store.workspace.attempts.first?.publicationStatus == .failed)
        try store.setPublicationStatus(.published, for: attempt.id)
        let restored = HomeRecipeWorkspaceStore(root: root)
        restored.activate(.guest)
        try restored.setPublicationDraft(publication, for: attempt.id)
        try restored.setPublicationStatus(.failed, for: attempt.id)
        #expect(restored.workspace.attempts.count == 1)
        #expect(restored.workspace.attempts.first?.publicationStatus == .published)
        #expect(restored.workspace.attempts.first?.publicationDraftID == publication)
    }

    @MainActor @Test func nameOnlySipBecomesOnePinnedDrinkEvenAfterRelaunch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let tea = HomeAttemptRecord(name: "Tea", privateNote: "Private")
        try store.saveAttempt(tea)
        try store.setHomePin(attempt: tea.id)
        #expect(store.workspace.recipes.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.saveDrink(from: tea.id, owner: .user(UUID())) }
        let id = try store.saveDrink(from: tea.id, owner: .guest)
        let saved = HomeRecipeWorkspaceStore(root: root)
        saved.activate(.guest)
        #expect(try saved.saveDrink(from: tea.id, owner: .guest) == id)
        #expect(saved.workspace.library.pin?.attempt == tea.id)
        #expect(saved.workspace.attempts.count == 1)
        #expect(saved.workspace.recipes.count == 1)
        let record = try #require(saved.workspace.record(id))
        #expect(record.current?.content.template == .drink)
        #expect(record.current?.content.notes == "")
        #expect(saved.workspace.attempts.first?.privateNote == "Private")
        #expect(saved.workspace.attempts.first?.recipe == record.reference)
        #expect(saved.workspace.homeShortcuts.count == 1)
    }

    @Test func keepingTheSameLinkTwiceDoesNotDuplicateOrEraseEdits() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let queue = RecipeInbox(root: root)
        try queue.activate("guest")
        let link = "https://www.tiktok.com/@test/video/124?share=1"
        var initial = RecipeReader.read("", source: link)
        initial.drink.name = "Finish my latte"
        try queue.put(.init(draft: initial, owner: "guest"), fromShare: true)
        let sharedAgain = RecipeReader.read("", source: "https://tiktok.com/@test/video/124/")
        try queue.put(.init(draft: sharedAgain, owner: "guest"), fromShare: true)
        let entries = try queue.entries(for: "guest")
        #expect(entries.count == 1)
        #expect(entries.first?.draft.drink.name == "Finish my latte")
        #expect(entries.first?.id == initial.id)
    }

    @MainActor @Test func chosenScreenshotRecognizesServingAndBatchAsDistinct() async throws {
        let lines = Self.caption.replacingOccurrences(of: "½", with: "1/2")
            .replacingOccurrences(of: "¼", with: "1/4")
            .replacingOccurrences(of: "1. Stir", with: "Stir")
            .replacingOccurrences(of: "2. Add", with: "Add")
            .split(separator: "\n")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let card = UIGraphicsImageRenderer(size: CGSize(width: 860, height: 1440), format: format).image { canvas in
            UIColor.white.setFill()
            canvas.fill(CGRect(x: 0, y: 0, width: 860, height: 1440))
            for (i, line) in lines.enumerated() {
                (String(line) as NSString).draw(at: CGPoint(x: 40, y: 42 + i * 62),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 35), .foregroundColor: UIColor.black])
            }
        }
        let image = try #require(card.jpegData(compressionQuality: 0.92))
        let recognized = try await RecipeSourceLoader.text(in: image)
        let draft = RecipeReader.read(recognized)
        #expect(draft.drink.items.count == 5)
        #expect(draft.components.count == 2)
        let syrup = try #require(draft.components.first { $0.name.ingredientKey == "pumpkin syrup" })
        let foam = try #require(draft.components.first { $0.name.ingredientKey == "cream cheese cold foam" })
        #expect(draft.drink.items.first { $0.componentID == syrup.id }?.quantity == "20 ml")
        #expect(draft.drink.items.first { $0.componentID == foam.id }?.quantity == "2 tbsp")
        #expect(syrup.items.last?.quantity == "0.5 tsp")
        #expect(foam.items.last?.quantity == "0.25 tsp")
    }

    @MainActor @Test func ingredientMatchOnlyLinksAfterChoosingAndCanBeUndone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        try store.accept(RecipeReader.read(Self.caption), owner: .guest)
        var drink = RecipeReader.read("Chai latte\n1 cup milk\n10 ml pumpkin syrup\nStir together.")
        let choice = try #require(store.workspace.availableComponents.first { $0.matches(drink.drink.items[1]) })
        let row = drink.drink.items[1]
        #expect(row.componentID == nil)
        choice.toggle(&drink.drink.items[1])
        #expect(drink.drink.items[1].savedVersionID == choice.version)
        #expect(drink.drink.items[1].quantity == row.quantity)
        choice.toggle(&drink.drink.items[1])
        #expect(drink.drink.items[1] == row)
        choice.toggle(&drink.drink.items[1])
        let id = try store.accept(drink, owner: .guest)
        #expect(store.workspace.recipes.count == 4)
        #expect(store.workspace.record(id)?.current?.content.ingredients.last?.recipe?.recipeID == choice.id)
        #expect(RecipeIngredientIndex(store.workspace).uses("cinnamon", in: id))
    }

    @MainActor @Test func backWithinOneSipPreservesItsEvidenceAndClearsOldRecipeChoices() throws {
        let old = RecipeUse(content: .namedCup("Latte"), reference: .init(recipeID: UUID(), versionID: UUID()),
                            action: .capture, reminder: "Try another coffee")
        var draft = old.draft(ownerID: nil)
        draft.privateNotes = "My sip note"
        draft.socialCaption = "A draft caption"
        draft.localPhotoNames = ["private.jpg"]
        draft.keepRecipeChanges = true
        draft.visibility = .everyone
        let pick = draft.selectingForCurrentSip(nil)
        #expect(pick.recipeCup == nil && pick.launchContext.sourceRecipeIdentityID == nil)
        #expect(pick.repeatReminder == nil && pick.keepRecipeChanges == nil)
        let tea = RecipeUse(content: .namedCup("Tea"), action: .capture)
        let next = pick.selectingForCurrentSip(tea)
        #expect(next.id == draft.id && next.drinkName == "Tea")
        #expect(next.visibility == .private && next.rawNoteVisibility == .private)
        #expect(next.privateNotes == draft.privateNotes && next.socialCaption == draft.socialCaption)
        #expect(next.localPhotoNames == draft.localPhotoNames)
        let fresh = tea.draft(ownerID: nil)
        #expect(fresh.id != draft.id && fresh.privateNotes.isEmpty && fresh.localPhotoNames.isEmpty)
    }

    @Test func addsOnlyMissingFactsWithoutReversingCorrectionsOrRemovals() throws {
        var draft = RecipeReader.read("Pumpkin latte\n2 shots espresso\n150 ml oat milk\n20 ml pumpkin syrup")
        draft.drink.items[2].amount = 15
        draft.drink.items.remove(at: 1)
        draft.drink.name = "My latte"
        let completed = draft.adding(Self.caption)
        #expect(completed.drink.name == "My latte")
        #expect(completed.drink.items.first { $0.name == "pumpkin syrup" }?.amount == 15)
        #expect(!completed.drink.items.contains { $0.name == "oat milk" })
        #expect(completed.components.count == 2)
        #expect(completed.drink.steps.count == 2)
        #expect(completed.drink.items.filter { $0.componentID != nil }.count == 2)
        #expect(completed.drink.items.count == 4)
        #expect(completed.adding(Self.caption) == completed)
        let extra = RecipeReader.read("Iced mocha\n1 shot espresso\n120 ml milk").adding("Steps:\nPour over ice.")
        #expect(extra.drink.steps == ["Pour over ice."])
        #expect(extra.drink.items.count == 2)
    }

    @Test func nonRecipeSharesKeepTheLinkWithoutTurningSocialBoilerplateIntoFood() {
        let url = "https://www.tiktok.com/@sample/video/123"
        for text in ["Try this!\nWatch on TikTok", "Pumpkin latte\nFollow for more", "My new morning favorite\nGet the recipe in my bio!"] {
            let draft = RecipeReader.read(text, source: url)
            #expect(!draft.canSave)
            #expect(!draft.hasEvidence)
            #expect(draft.source == url)
        }
        #expect(RecipeReader.read("Latte\nIngredients:\nMilk\nEspresso", source: url).canSave)
        #expect(RecipeReader.read("Latte\nMilk\nEspresso\nStir over ice.", source: url).canSave)
    }

    @Test func pausedShareNeverRoutesAnIdentifiableRecipeToPlaceSearch() throws {
        let source = try #require(URL(string: "https://www.tiktok.com/@x/video/1"))
        let map = try #require(URL(string: "https://maps.apple.com/?q=coffee"))
        let social = RecipeShareDestination.decide(RecipeReader.read(Self.caption), offeredURL: source, screenshot: false)
        let location = RecipeShareDestination.decide(RecipeReader.read(""), offeredURL: map, screenshot: false)
        #expect(social.whenPaused(hasImage: false) == .recipe)
        #expect(location.whenPaused(hasImage: false) == .place)
        #expect(RecipeShareDestination.ask.whenPaused(hasImage: true) == .recipe)
    }

    @Test func oneUnreadableReviewDoesNotHideAConfirmedShareOrAdoptTheWrongOwner() throws {
        let inbox = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: inbox.root) }
        try inbox.activate("guest")
        let valid = RecipeInboxEntry(draft: RecipeReader.read(Self.caption), owner: "guest", confirmed: true)
        try inbox.put(valid, fromShare: true)
        let folder = inbox.root.appendingPathComponent("guest")
        let broken = folder.appendingPathComponent(UUID().uuidString + ".json")
        try Data("truncated".utf8).write(to: broken)
        let owner = LocalAccountScope.user(UUID()).defaultsComponent
        let foreign = RecipeInboxEntry(draft: RecipeReader.read(Self.caption), owner: owner)
        let foreignURL = folder.appendingPathComponent(foreign.id.uuidString + ".json")
        try JSONEncoder().encode(foreign).write(to: foreignURL)
        let report = try inbox.report(for: "guest")
        #expect(report.entries == [valid])
        #expect(report.unreadable == 2)
        #expect(throws: RecipeImportError.self) { try inbox.adoptGuest(into: owner) }
        #expect(try inbox.entries(for: owner).isEmpty)
        try inbox.acknowledge(valid.id, owner: "guest")
        #expect(try inbox.entries(for: "guest").isEmpty)
        #expect(FileManager.default.fileExists(atPath: broken.path))
        #expect(FileManager.default.fileExists(atPath: foreignURL.path))
    }

    @Test func websiteLinksTheServingAfterReadingAllIngredientGroups() throws {
        let html = """
        <script type="application/ld+json">
        {"@type":"Recipe","name":"Pumpkin latte",
        "recipeIngredient":["For the latte:","2 shots espresso","20 ml pumpkin syrup",
                            "For the pumpkin syrup:","200 ml water","1 cup sugar"],
        "recipeInstructions":[
            {"@type":"HowToSection","name":"Make the pumpkin syrup",
             "itemListElement":[{"@type":"HowToStep","text":"Simmer until smooth."}]},
            {"@type":"HowToSection","name":"Latte",
             "itemListElement":[{"@type":"HowToStep","text":"Stir into espresso."}]}]}
        </script>
        """
        let recipe = try #require(RecipeReader.website(html, source: "https://example.org/latte").first)
        let syrup = try #require(recipe.components.first)
        #expect(recipe.components.count == 1)
        #expect(recipe.drink.items.map(\.name) == ["espresso", "pumpkin syrup"])
        #expect(recipe.drink.items.last?.quantity == "20 ml")
        #expect(recipe.drink.items.last?.componentID == syrup.id)
        #expect(recipe.drink.steps == ["Stir into espresso."])
        #expect(syrup.items.map(\.name) == ["water", "sugar"])
        #expect(syrup.steps == ["Simmer until smooth."])
    }

    @Test func websiteWithOnlyReadableTextKeepsOrderedStepsAndOmitsPageFurniture() throws {
        let html = """
        <article><h1>Iced oat latte</h1><h2>Ingredients</h2>
        <ul><li>2 shots espresso</li><li>150 ml oat milk</li><li>Ice</li></ul>
        <h2>Instructions</h2><ol><li>Stir together.</li><li>Pour over ice.</li></ol>
        <footer>Subscribe to our free updates</footer></article>
        """
        let recipe = try #require(RecipeReader.website(html, source: "https://example.org/iced").first)
        #expect(recipe.drink.name == "Iced oat latte")
        #expect(recipe.drink.items.map(\.quantity) == ["2 shots", "150 ml", ""])
        #expect(recipe.drink.steps == ["Stir together.", "Pour over ice."])
        #expect(!recipe.warnings.isEmpty)
    }

    @Test func unfinishedCaptionStaysPrivateAndEditableAcrossInboxReopen() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let inbox = RecipeInbox(root: root)
        try inbox.activate("guest")
        let link = RecipeReader.read("", source: "https://www.tiktok.com/@sample/video/987")
        try inbox.put(.init(draft: link, owner: "guest"))
        let draft = try link.forReview(input: "Iced latte\n20 ml syrup")
        try inbox.put(.init(draft: draft, owner: "guest"))
        let entries = try RecipeInbox(root: root).entries(for: "guest")
        #expect(entries.count == 1)
        #expect(entries.first?.confirmed == false)
        #expect(entries.first?.draft.pendingText == "Iced latte\n20 ml syrup")
        #expect(entries.first?.draft.hasEvidence == false)
        #expect(try draft.forReview(input: " ").pendingText == nil)
        #expect(try RecipeImport().forReview(input: "Oat latte\n2 shots").reviewTitle == "Oat latte")
        #expect(throws: RecipeImportError.self) {
            _ = try draft.forReview(input: String(repeating: "x", count: RecipeReader.limit + 1))
        }
    }

    @Test func earlierHomeDraftPreservesItsReminderAndLegacySyncFormat() throws {
        var draft = SipDraft(context: .home, drinkType: .coffee, drinkName: "Flat white")
        draft.launchContext.homeAttemptID = draft.id
        draft.socialCaption = "Caption for a later post"
        draft.homeNextTimeNote = "Try a different roast"
        #expect(!draft.isLibraryHome)
        let saved = draft.homeAttempt(content: .namedCup("Flat white"), reference: nil, baseline: nil, photos: [])
        #expect(saved.caption == nil)
        #expect(saved.nextTimeNote == "Try a different roast")
        var document = HomeRecipeWorkspace()
        document.attempts = [saved]
        #expect(!document.requiresLibrarySync)
    }

    @MainActor @Test func reimportAddsSkippedFoamKeepingOriginalCoverAndPersonalServing() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HomeRecipeWorkspaceStore(root: root)
        store.activate(.guest)
        let source = "https://www.tiktok.com/@sample/video/123"
        let cover = UIGraphicsImageRenderer(size: CGSize(width: 16, height: 16)).image { canvas in
            canvas.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        }
        var first = RecipeReader.read(Self.caption, source: source)
        let imageData: Data = try #require(cover.jpegData(compressionQuality: 0.8))
        first.cover = imageData
        first.components[1].included = false
        let id = try store.accept(first, owner: .guest)
        let name = try #require(store.workspace.library.covers[id.uuidString]?.original)
        let original = try #require(store.workspace.record(id)?.current)
        var changed = original.content
        changed.ingredients[2].amount = 15
        _ = try store.saveRecipe(.init(recipeID: id, baseVersionID: original.id, content: changed))
        let prior = try #require(store.workspace.record(id)?.reference)
        var again = RecipeReader.read(Self.caption, source: source + "?utm_source=shared")
        again.cover = first.cover
        #expect(throws: RecipeImportError.self) { try store.accept(again, owner: .guest) }
        #expect(try store.accept(again, owner: .guest, updating: prior) == id)
        #expect(try store.accept(again, owner: .guest) == id)
        #expect(store.workspace.recipes.count == 3)
        #expect(store.workspace.library.covers[id.uuidString]?.original == name)
        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory(.guest).path)
        #expect(files.filter { $0.hasSuffix(".jpg") } == [name])
        let drink = try #require(store.workspace.record(id))
        #expect(drink.current?.content.ingredients[2].amount == 15)
        #expect(drink.original?.content.ingredients[2].amount == 20)
        #expect(drink.current?.content.ingredients.compactMap(\.recipe).count == 2)
        // Two components can have the exact same post URL. Opening foam
        // from the same source must never open the syrup instead.
        let link = try #require(drink.current?.content.ingredients[3].recipe)
        var foam = RecipeImport(source: source)
        foam.drink.name = "Cream cheese cold foam"
        foam.asComponent = true
        #expect(store.workspace.savedSource(foam)?.id == link.recipeID)
    }

    @Test func pictureBulletsKeepAmountsAndTheOriginalSocialCaption() {
        let original = """
        ☕ Iced vanilla latte
        ✨ Ingredients:
        ☕ 2 shots of espresso
        🥛 150ml oat milk
        🍯 20 ml vanilla syrup
        🧊 Ice
        🥄 Stir over ice. #coffee
        """
        let draft = RecipeReader.read(original, source: "https://www.instagram.com/reel/example/")
        #expect(draft.sourceText == original)
        #expect(draft.drink.name == "Iced vanilla latte")
        #expect(draft.drink.items.map(\.name) == ["espresso", "oat milk", "vanilla syrup", "Ice"])
        #expect(draft.drink.items.map(\.quantity) == ["2 shots", "150 ml", "20 ml", ""])
        #expect(draft.drink.steps == ["Stir over ice."])
        #expect(RecipeReader.read("Latte\n2 shots espresso\n🧊").drink.items.last?.name == "🧊")
    }

    @Test func websiteReadsDistinctMarkedCardsWithoutHeadingsAndIgnoresScripts() throws {
        let html = """
        <script>let f = '<div itemprop="recipeIngredient">Mystery powder</div>';</script>
        <article itemscope itemtype="https://schema.org/Recipe">
        <h2 itemprop="name">Oat latte</h2>
        <span itemprop="author">Mugshot fixture</span><span itemprop="recipeYield">1 glass</span>
        <ul><li itemprop="recipeIngredient"><b>2 shots</b> espresso</li>
            <li itemprop="recipeIngredient">150 ml oat milk</li></ul>
        <ol itemprop="recipeInstructions">
        <li>Pull the espresso.</li>
        <li>Pour over <em>milk.</em></li></ol></article>
        <article itemscope itemtype='http://schema.org/Recipe'>
        <meta itemprop='name' content='Tea'>
        <p itemprop='recipeIngredient'>1 tea bag</p>
        <span itemprop='recipeInstructions'>Steep.</span></article>
        """
        let recipes = RecipeReader.website(html, source: "https://example.org/recipes")
        #expect(recipes.map(\.drink.name) == ["Oat latte", "Tea"])
        let latte = try #require(recipes.first)
        #expect(latte.creator == "Mugshot fixture")
        #expect(latte.drink.yield == "1 glass")
        #expect(latte.drink.items.map(\.quantity) == ["2 shots", "150 ml"])
        #expect(latte.drink.items.map(\.name) == ["espresso", "oat milk"])
        #expect(latte.drink.steps == ["Pull the espresso.", "Pour over milk."])
        #expect(recipes.last?.drink.items.map(\.name) == ["tea bag"])
        #expect(recipes.last?.drink.steps == ["Steep."])
        #expect(!latte.sourceText.contains("Mystery"))
        #expect(RecipeReader.website(html + html, source: "https://example.org/recipes").count == 2)
    }

    @Test func websiteReadAcceptsOnlyUsablePagesAndKeepsTheSource() async throws {
        func read(_ page: String) async throws -> [RecipeImport] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [RecipePageFixture.self]
            return try await RecipeSourceLoader.recipes(
                at: "https://recipes.invalid/\(page)?utm_source=test", configuration: configuration
            )
        }
        let recipes = try await read("latte")
        #expect(recipes.count == 1)
        #expect(recipes.first?.source == "https://recipes.invalid/latte")
        #expect(recipes.first?.drink.name == "Oat latte")
        #expect(recipes.first?.drink.items.first?.quantity == "175 ml")
        #expect(recipes.first?.drink.steps == ["Pour over espresso."])
        for page in ["restricted", "video", "large", "empty"] {
            await #expect(throws: RecipeImportError.unreadable) { _ = try await read(page) }
        }
    }
}

/// An in-memory page provider with no shared mutable state or external traffic.
private final class RecipePageFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, url.host == "recipes.invalid", url.query == nil else {
            client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
            return
        }
        let page = url.lastPathComponent
        let html = """
        <article itemscope itemtype="https://schema.org/Recipe"><h2 itemprop="name">Oat latte</h2>
        <p itemprop="recipeIngredient">175 ml oat milk</p>
        <p itemprop="recipeInstructions">Pour over espresso.</p></article>
        """
        let data = Data((page == "empty" ? "<html></html>" : html).utf8)
        let headers = ["Content-Type": page == "video" ? "video/mp4" : "text/html",
                       "Content-Length": page == "large" ? "2500000" : String(data.count)]
        guard let response = HTTPURLResponse(url: url, statusCode: page == "restricted" ? 403 : 200,
                                             httpVersion: "HTTP/1.1", headerFields: headers) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
