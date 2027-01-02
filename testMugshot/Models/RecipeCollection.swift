import Foundation

/// Optional owner-only metadata. Keep it out of immutable recipe content, brew
/// snapshots and the representation sent to friends. Old workspaces need no rewrite.
struct RecipeCollection: Equatable, Codable, Sendable {
    struct Receipt: Equatable, Codable, Sendable {
        var drink: UUID
        var parts: [UUID]
    }
    struct Cover: Equatable, Codable, Sendable {
        var original: String?
        var personal: String?
        var current: String? { personal ?? original }
    }
    struct Setup: Equatable, Codable, Sendable {
        var coffee: CoffeeBagSnapshot?
        var equipment: [EquipmentSnapshot] = []
        var targets: HomeRecipeTargets?
        var technique: String?
    }
    struct Favorite: Equatable, Codable, Sendable {
        var recipe: UUID?
        var attempt: UUID?
    }
    var receipts: [String: Receipt] = [:]
    var covers: [String: Cover] = [:]
    var setups: [String: Setup] = [:]
    var pin: Favorite?
    var pendingDefaults: [UUID] = []
    var nextUp: UUID?
    // Set only on the sync boundary so the server can distinguish deliberate
    // removals from older writers that never decoded the new fields.
    var supportsRecipeActivity: Bool?

    // Absent on older private libraries. Preserve the existing wire format.
    private var favoriteIDs: Set<UUID>?
    private var recipeFolders: [RecipeFolder]?
    private var componentHistory: [HomeBatch]?
    var favorites: Set<UUID> {
        get { favoriteIDs ?? [] }
        set { favoriteIDs = newValue }
    }
    var folders: [RecipeFolder] {
        get { recipeFolders ?? [] }
        set { recipeFolders = newValue }
    }
    var batches: [HomeBatch] {
        get { componentHistory ?? [] }
        set { componentHistory = newValue }
    }

    func merging(_ local: RecipeCollection) -> Self {
        var result = self
        result.receipts.merge(local.receipts) { saved, _ in saved }
        result.covers.merge(local.covers) { saved, _ in saved }
        result.setups.merge(local.setups) { saved, _ in saved }
        if result.pin == nil { result.pin = local.pin }
        if result.nextUp == nil { result.nextUp = local.nextUp }
        if !local.favorites.isEmpty { result.favorites.formUnion(local.favorites) }
        for folder in local.folders {
            if let i = result.folders.firstIndex(where: { $0.id == folder.id }) {
                let known = Set(result.folders[i].members)
                result.folders[i].members += folder.members.filter { !known.contains($0) }
            } else { result.folders.append(folder) }
        }
        for batch in local.batches {
            if let index = result.batches.firstIndex(where: { $0.id == batch.id }) {
                if result.batches[index].savedAt == nil { result.batches[index] = batch }
            } else { result.batches.append(batch) }
        }
        result.pendingDefaults += local.pendingDefaults.filter { !result.pendingDefaults.contains($0) }
        return result
    }
}

extension HomeRecipeRecord {
    var isComponent: Bool { current?.content.template == .component }
    var original: HomeRecipeVersion? { versions.first }
    var reference: HomeRecipeReference? {
        current.map { HomeRecipeReference(recipeID: id, versionID: $0.id) }
    }
    var displayName: String { current?.content.name ?? "Recipe" }

    #if DEBUG
    /// Offer a versioned edit for an old import made entirely of subtitles.
    /// No automatic writes or requests. Keep the source, notes and original.
    func correction(in inbox: RecipeInbox, owner: String) -> HomeRecipeEditorDraft? {
        guard versions.count == 1, !isArchived, let version = current,
              version.content.template == .drink, !version.content.sourceURL.isEmpty,
              version.content.ingredients.allSatisfy({ $0.recipe == nil && $0.amount == nil }) else { return nil }
        var content = version.content
        let previous = RecipePart(name: content.name, items: content.ingredients.map { RecipePortion(name: $0.name) })
        let prior = RecipeImport(source: content.sourceURL, creator: content.creatorCredit, drink: previous)
        guard let recovered = inbox.cachedCorrection(for: prior, owner: owner) else { return nil }
        content.name = recovered.drink.name
        content.ingredients = recovered.drink.items.map {
            HomeRecipeIngredient(name: $0.name, amount: $0.amount, unit: $0.unit)
        }
        content.steps = recovered.drink.steps.map { HomePreparationStep(instruction: $0) }
        return HomeRecipeEditorDraft(recipeID: id, baseVersionID: version.id, content: content)
    }
    #endif
}

extension HomeRecipeWorkspace {
    var library: RecipeCollection {
        get { collection ?? RecipeCollection() }
        set { collection = newValue }
    }

    func record(_ id: UUID) -> HomeRecipeRecord? { recipes.first { $0.id == id } }

    var libraryItems: [HomeRecipeRecord] {
        recipes.filter { !$0.isArchived && $0.isPostEdition != true }.sorted {
            ($0.original?.createdAt ?? .distantPast, $0.id.uuidString) > ($1.original?.createdAt ?? .distantPast, $1.id.uuidString)
        }
    }

    var availableComponents: [RecipeComponentChoice] {
        libraryItems.compactMap { item in
            guard item.isComponent, let version = item.current else { return nil }
            return RecipeComponentChoice(id: item.id, version: version.id,
                                         name: version.content.name, credit: version.content.creatorCredit)
        }
    }

    func drinksUsing(_ reference: HomeRecipeReference) -> [HomeRecipeRecord] {
        libraryItems.filter { record in
            record.current?.content.ingredients.contains { $0.recipe == reference } == true
        }
    }

    func savedSource(_ draft: RecipeImport) -> HomeRecipeRecord? {
        guard let source = draft.sourceKey else { return nil }
        return recipes.first { item in
            guard let origin = item.original?.content,
                  (origin.template == .component) == draft.asComponent,
                  RecipeReader.canonical(origin.sourceURL) == source else { return false }
            // A post identifies the drink. Its foam and syrup share that URL,
            // so a component must also match the original part name.
            let isSocialDrink = !draft.asComponent && RecipeReader.isSocial(URL(string: source)?.host ?? "")
            return (isSocialDrink && draft.multipleFromPost != true) || origin.name.ingredientKey == draft.drink.name.ingredientKey
        }
    }

    func setup(for content: HomeRecipeContent) -> HomeRecipeContent {
        guard let defaults = library.setups[content.method.rawValue] else { return content }
        var value = content
        value.coffee = value.coffee ?? defaults.coffee
        value.equipment += defaults.equipment.filter { gear in !content.equipment.contains { $0.role == gear.role } }
        return value
    }

    /// Repeat this particular cup, even after a later recipe edit. Retain the
    /// old reference, never bring a rating, a batch selection or media forward.
    func repeatDrink(_ previous: HomeAttemptRecord) -> HomeAttemptRecord {
        let ref = previous.recipe.flatMap { version($0) == nil ? nil : $0 }
        var copy = previous
        copy.preparation = previous.preparation ?? previous.targets ?? ref.flatMap { version($0)?.content }
        let setup = setup(for: copy.preparation == nil ? .namedCup(previous.name) : copy.recipeCandidate)
        return HomeAttemptRecord(name: previous.name, recipe: ref,
                                 targets: previous.targets ?? ref.flatMap { version($0)?.content },
                                 preparation: setup)
    }

    var homeShortcuts: [HomeAttemptRecord] {
        let recent = attempts.filter { $0.savedAt != nil && !$0.name.recipeTrim.isEmpty }
            .sorted { ($0.savedAt ?? $0.createdAt) > ($1.savedAt ?? $1.createdAt) }
        var result: [HomeAttemptRecord] = []
        func add(_ item: HomeAttemptRecord?) {
            guard result.count < 2, let item, !result.contains(where: {
                if let a = item.recipe, let b = $0.recipe { return a.recipeID == b.recipeID }
                return item.name.ingredientKey == $0.name.ingredientKey
            }) else { return }
            result.append(item)
        }
        add(recent.first)
        if let id = library.pin?.recipe, let pin = record(id), !pin.isArchived, !pin.isComponent {
            var pinned = HomeAttemptRecord.fresh(from: pin)
            pinned.id = id
            add(recent.first { $0.recipe?.recipeID == id } ?? pinned)
        } else if let id = library.pin?.attempt {
            add(recent.first { $0.id == id })
        }
        for item in recent where result.count < 2 { add(item) }
        return result
    }
}

/// Index the exact versions used by each drink. A later edit to a syrup does
/// not change the ingredients of earlier drinks that still use its first version.
struct RecipeIngredientIndex {
    private var paths: [UUID: [String: String]] = [:]
    private var labels: [String: String] = [:]
    var ingredients: [String] { labels.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    init(_ state: HomeRecipeWorkspace) {
        var versions: [HomeRecipeReference: HomeRecipeContent] = [:]
        for recipe in state.recipes {
            for version in recipe.versions {
                versions[.init(recipeID: recipe.id, versionID: version.id)] = version.content
            }
        }
        for recipe in state.recipes where !recipe.isArchived && recipe.isPostEdition != true {
            guard let start = recipe.reference else { continue }
            var pending = [(start, "")]
            var visited = Set<HomeRecipeReference>()
            while let (ref, via) = pending.popLast() {
                guard visited.insert(ref).inserted, let content = versions[ref] else { continue }
                for item in content.ingredients {
                    if let child = item.recipe, let part = versions[child] {
                        pending.append((child, via.isEmpty ? part.name : via))
                    }
                    let key = item.name.ingredientKey
                    guard !key.isEmpty else { continue }
                    if labels[key] == nil { labels[key] = item.name.recipeTrim }
                    if via.isEmpty || paths[recipe.id]?[key] == nil {
                        paths[recipe.id, default: [:]][key] = via
                    }
                }
            }
        }
    }

    func uses(_ name: String, in recipe: UUID) -> Bool { paths[recipe]?[name.ingredientKey] != nil }
    func via(_ name: String, in recipe: UUID) -> String? {
        guard let path = paths[recipe]?[name.ingredientKey], !path.isEmpty else { return nil }
        return path
    }
    func matches(_ query: String, in recipe: UUID) -> Bool {
        let key = query.ingredientKey
        return paths[recipe]?.keys.contains(where: { $0.contains(key) }) ?? false
    }
}

extension HomeRecipeContent {
    /// Pick a method only when the drink or one of its ingredients identifies a base.
    static func recipeMethod(name: String, ingredients: [String] = []) -> HomeBrewMethod {
        for term in [name] + ingredients {
            let key = term.ingredientKey
            if key.contains("matcha") { return key.contains("latte") ? .matchaLatte : .traditionalMatcha }
            if key.contains("hojicha") { return key.contains("latte") ? .hojichaLatte : .steepedHojicha }
            if key.contains("chai") { return .chaiConcentrate }
            if key.contains("iced tea") { return .icedTea }
            if key == "tea" || key.hasSuffix(" tea") { return .westernTea }
            if key.contains("cold brew") { return .coldBrew }
            if key.contains("espresso") { return .espresso }
            if key.contains("pour over") || key.contains("pour-over") { return .pourOver }
        }
        return .other
    }

    static func namedCup(_ name: String) -> HomeRecipeContent {
        var cup = HomeRecipeContent()
        cup.name = name.recipeTrim
        cup.method = recipeMethod(name: cup.name)
        cup.template = .drink
        return cup
    }

    /// Only matched ingredient identities are eligible for "next time". An
    /// amount belongs to this recipe, never to the linked syrup or foam batch.
    func changedPortions(from original: HomeRecipeContent) -> [HomeRecipeIngredient] {
        ingredients.filter { row in
            guard let previous = original.ingredients.first(where: { $0.id == row.id }),
                  row.recipe == previous.recipe, row.name == previous.name, row.amount != nil else { return false }
            return row.amount != previous.amount || row.unit != previous.unit
        }
    }
}

extension SipDraft {
    /// The sip and social submission have the same stable id for retry. The
    /// source text, setup and recipe media belong only to the private workspace.
    func homeAttempt(content: HomeRecipeContent, reference: HomeRecipeReference?,
                     baseline: HomeRecipeContent?, photos: [String]) -> HomeAttemptRecord {
        var attempt = HomeAttemptRecord(id: id, name: drinkName.recipeTrim)
        attempt.recipe = reference
        attempt.targets = baseline
        attempt.preparation = content
        attempt.actuals = homeAttemptActuals
        attempt.componentBatches = componentBatches
        attempt.rating = resolvedOverallScore > 0 ? resolvedOverallScore : nil
        attempt.manualRating = manualOverallScoreForPersistence
        attempt.ratingCriteria = ratingCriteria
        attempt.sensorySnapshot = sensorySnapshot
        attempt.privateNote = privateNotes
        if isLibraryHome {
            attempt.caption = socialCaption.remoteTrimmedNonEmpty
            attempt.nextTimeNote = homeMakeAgain == .withATweak ? homeNextTimeNote : ""
        } else {
            // Old drafts had an independent reminder and no private caption.
            attempt.nextTimeNote = homeNextTimeNote
        }
        attempt.makeAgain = homeMakeAgain
        attempt.photoNames = photos
        attempt.coverPhoto = photos.indices.contains(posterPhotoIndex) ? photos[posterPhotoIndex] : photos.first
        return attempt
    }

    mutating func restrictHomeAudience() {
        if rawNoteVisibility.breadth > visibility.breadth { rawNoteVisibility = visibility }
        if approvedRecipe?.postAudience != visibility { approvedRecipe = nil }
        if visibility == .private {
            approvedRecipe = nil
            taggedCompanions = []
            companions = []
        }
        launchContext.homeRecipeAttachments = []
        launchContext.homeRecipeAttachmentMode = .doNotAttach
    }

    func reviewedHomePublication(for attemptID: UUID) -> SipDraft {
        var publication = self
        publication.restrictHomeAudience()
        publication.launchContext.homeAttemptID = attemptID
        publication.v3Step = .publish
        publication.homeWorkbenchPhase = .publish
        publication.homeNextTimeNote = ""
        publication.repeatReminder = nil
        publication.keepRecipeChanges = nil
        publication.recipeGuideStarted = nil
        publication.recipeGuideStep = nil
        publication.recipeGuideDuration = nil
        publication.componentBatches = nil
        publication.recipeCup = nil
        publication.homeAttemptActuals = .init()
        publication.isHomeLibraryPost = true
        publication.brewDetails = .empty
        publication.homeCoffeeBagID = nil
        publication.equipment = ""
        publication.contextNotes = ""
        publication.contextScore = nil
        publication.contextRatingCriteria = []
        publication.recipePublication = .privateOriginal
        return publication
    }
}
