import SwiftUI

extension View {
    /// Keep recipe fields and their values in the same reading column on iPad.
    func homeRecipePage() -> some View {
        scrollContentBackground(.hidden)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(Color.creamWhite)
            .tint(.mugshotSageText)
    }
}

extension HomeRecipeIngredient {
    var displayAmount: String {
        [amount.map(HomeRecipeContent.number) ?? "", unit]
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

extension HomeRecipeContent {
    var displaySummary: String {
        if template == .coffee || template == .preparation { return summary }
        let yield = yieldDescription.isEmpty
            ? "\(Self.number(servings)) \(servings == 1 ? "serving" : "servings")"
            : yieldDescription
        if ingredients.isEmpty { return yield }
        return "\(yield) · \(ingredients.count) \(ingredients.count == 1 ? "ingredient" : "ingredients")"
    }
}

/// Keep native label alignment and give recorded values the same contrast
/// as the rest of the recipe, including an explicit spoken value.
struct HomeRecipeValue: View {
    let title: String
    let value: String

    init(_ title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        LabeledContent {
            Text(value)
                .foregroundStyle(Color.roastBrown)
                .fixedSize(horizontal: false, vertical: true)
        } label: {
            Text(title)
                .foregroundStyle(Color.espressoBrown)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

struct HomeRecipeHeading: View {
    let content: HomeRecipeContent
    let credit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(credit).font(.subheadline.weight(.medium)).foregroundStyle(Color.mugshotSageText)
            Text(content.name)
                .mugshotDisplay(size: 27)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if content.template != .coffee && content.template != .preparation {
                Text(content.displaySummary).font(.subheadline).foregroundStyle(Color.roastBrown)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HomeRecipeDetailScreen: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let recipeID: UUID
    let onEdit: (HomeRecipeEditorDraft) -> Void
    let onLog: (HomeRecipeRecord) -> Void
    let onMake: (HomeRecipeRecord) -> Void
    let onAttempt: (UUID) -> Void
    @State private var linked: HomeLinkedRecipeSheet?
    private var recipe: HomeRecipeRecord? { store.workspace.recipes.first { $0.id == recipeID } }

    var body: some View {
        List {
            if let recipe, let version = recipe.current {
                Section {
                    HomeRecipeHeading(content: version.content, credit: "Your recipe · Version \(version.number)")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    if version.content.isActionable {
                        Button("Make this", systemImage: "play.fill") { onMake(recipe) }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("home.recipe.make")
                    } else { Button("Add preparation details") { edit(recipe, version: version) } }
                    Button("Log a make", systemImage: "plus") { onLog(recipe) }
                        .accessibilityIdentifier("home.recipe.log")
                }
                if !recipe.nextTimeNote.isEmpty {
                    Section("For next time") {
                        Text(recipe.nextTimeNote)
                        Button("Mark addressed") { change { $0.nextTimeNote = "" } }
                    }
                }
                HomeRecipeInformation(content: version.content) { reference in
                    linked = HomeLinkedRecipeSheet(reference: reference)
                }
                Section("Your recipe") {
                    Button("Edit recipe") { edit(recipe, version: version) }
                    Button(recipe.isPinned ? "Remove from usuals" : "Pin to usuals", systemImage: "pin") { change { $0.isPinned.toggle() } }
                    Button(recipe.isArchived ? "Restore recipe" : "Archive recipe") { change { $0.isArchived.toggle() } }
                }
                Section("Attempts") {
                    let attempts = store.workspace.attempts.filter { $0.recipe?.recipeID == recipeID }.sorted { $0.createdAt > $1.createdAt }
                    if attempts.isEmpty { Text("Your first make starts here.").foregroundStyle(Color.roastBrown) }
                    ForEach(attempts) { attempt in
                        Button {
                            onAttempt(attempt.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(attempt.name)
                                Text(attempt.createdAt, style: .date).font(.subheadline)
                                if let rating = attempt.resolvedRating { Text("\(HomeRecipeContent.number(rating)) / 5").font(.subheadline) }
                                if recipe.favoriteAttemptID == attempt.id { Label("Favorite result", systemImage: "star.fill").font(.subheadline) }
                            }
                        }
                    }
                }
                Section("Versions") {
                    ForEach(recipe.versions.reversed()) { item in
                        DisclosureGroup("Version \(item.number) · \(item.createdAt.formatted(date: .abbreviated, time: .omitted))") {
                            HomeRecipeVersionSummary(content: item.content)
                        }
                    }
                }
            } else { ContentUnavailableView("Recipe unavailable", systemImage: "book.closed") }
        }
        .navigationTitle("Recipe")
        .navigationBarTitleDisplayMode(.inline)
        .homeRecipePage()
        .sheet(item: $linked) { item in
            HomeLinkedRecipeDetail(store: store, reference: item.reference)
        }
    }
    private func edit(_ recipe: HomeRecipeRecord, version: HomeRecipeVersion) {
        onEdit(HomeRecipeEditorDraft(recipeID: recipe.id, baseVersionID: version.id, content: version.content))
    }
    private func change(_ update: (inout HomeRecipeRecord) -> Void) {
        do {
            try store.mutate { state in
                if let index = state.recipes.firstIndex(where: { $0.id == recipeID }) { update(&state.recipes[index]) }
            }
        } catch { store.errorMessage = error.localizedDescription }
    }
}

private struct HomeRecipeVersionSummary: View {
    let content: HomeRecipeContent
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(content.name).font(.headline)
            Text(content.template.title).font(.subheadline).foregroundStyle(Color.roastBrown)
            if !content.displaySummary.isEmpty { Text(content.displaySummary) }
            ForEach(content.ingredients) { ingredient in
                HStack {
                    Text(ingredient.name)
                    Spacer()
                    Text(ingredient.displayAmount)
                        .foregroundStyle(Color.roastBrown)
                }.font(.subheadline)
            }
            ForEach(Array(content.visibleSteps.enumerated()), id: \.element.id) { index, step in
                Text("\(index + 1). \(step.instruction)").font(.subheadline)
            }
            ForEach(content.fields.filter(\.isVisible)) { field in
                HomeRecipeValue(field.label, value: [field.value, field.unit].filter { !$0.isEmpty }.joined(separator: " "))
                    .font(.subheadline)
            }
            if !content.notes.isEmpty { Text(content.notes).font(.subheadline) }
        }
    }
}

struct HomeLinkedRecipeSheet: Identifiable {
    let reference: HomeRecipeReference
    var id: UUID { reference.versionID }
}

struct HomeLinkedRecipeDetail: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let reference: HomeRecipeReference
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                if let version = store.workspace.version(reference) {
                    HomeRecipeHeading(content: version.content, credit: "Version \(version.number)")
                        .listRowBackground(Color.clear)
                    HomeRecipeInformation(content: version.content, onLinked: nil)
                } else {
                    Label("This version is unavailable. Your parent recipe is unchanged.", systemImage: "book.closed")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .navigationTitle("Linked recipe").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }
                }
            }
            .homeRecipePage()
        }
    }
}

struct HomeRecipeInformation: View {
    @Environment(\.dynamicTypeSize) private var textSize
    let content: HomeRecipeContent
    var onLinked: ((HomeRecipeReference) -> Void)?
    var body: some View {
        if content.template == .coffee || content.template == .preparation {
            Section("Preparation targets") {
                Text(content.methodDisplayName).font(.headline)
                if content.metricConfiguration != nil {
                    HomeConfiguredTargetSummary(content: content)
                } else {
                    if !content.summary.isEmpty { Text(content.summary) }
                    if let temperature = content.targets.temperature { HomeRecipeValue("Temperature", value: "\(HomeRecipeContent.number(temperature)) °C") }
                    if !content.targets.grind.isEmpty { HomeRecipeValue("Grind", value: content.targets.grind) }
                    if !content.targets.dilution.isEmpty { HomeRecipeValue("Serving dilution", value: content.targets.dilution) }
                }
                if let coffee = content.coffee?.displayName { Text(coffee) }
                ForEach(content.equipment) { Text($0.displayName) }
            }
        }
        if !content.ingredients.isEmpty {
            Section("Ingredients") {
                ForEach(content.ingredients) { ingredient in
                    let layout = textSize >= .xxLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        if let reference = ingredient.recipe, let onLinked {
                            Button { onLinked(reference) } label: {
                                Label(ingredient.name, systemImage: "link")
                                    .multilineTextAlignment(.leading)
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityHint("Opens the linked version")
                        } else { Text(ingredient.name) }
                        if textSize < .xxLarge { Spacer(minLength: 0) }
                        if !ingredient.displayAmount.isEmpty {
                            Text(ingredient.displayAmount).foregroundStyle(Color.roastBrown)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if !content.visibleSteps.isEmpty {
            Section("Instructions") {
                ForEach(Array(content.visibleSteps.enumerated()), id: \.element.id) { index, step in
                    VStack(alignment: .leading) {
                        Text("\(index + 1). \(step.instruction)")
                            .font(.body.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        if let water = step.waterGrams { Text("\(step.waterMode.title): \(HomeRecipeContent.number(water)) g").font(.subheadline) }
                        if let time = step.startSeconds { Text("At \(HomeRecipeContent.number(time)) seconds").font(.subheadline) }
                        if let wait = step.waitSeconds { Text("Wait \(HomeRecipeContent.number(wait)) seconds").font(.subheadline) }
                    }
                }
            }
        }
        if !content.fields.filter(\.isVisible).isEmpty {
            Section("Details") {
                ForEach(content.fields.filter(\.isVisible)) { field in
                    HomeRecipeValue(field.label, value: [field.value, field.unit].filter { !$0.isEmpty }.joined(separator: " "))
                }
            }
        }
        if !content.notes.isEmpty { Section("Preparation notes") { Text(content.notes) } }
        if !content.sourceURL.isEmpty || !content.creatorCredit.isEmpty {
            Section("Inspiration") {
                Text(content.creatorCredit)
                if let url = URL(string: content.sourceURL), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                    Link(content.sourceURL, destination: url)
                } else { Text(content.sourceURL).textSelection(.enabled) }
            }
        }
    }
}

private struct HomeConfiguredTargetSummary: View {
    let content: HomeRecipeContent
    var body: some View {
        ForEach(content.configuredMetrics.filter(\.isVisible)) { field in
            let title = field.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? field.metric.label : field.label
            if field.metric == .output, let value = content.targets.resolvedOutput {
                HomeRecipeValue(title, value: HomeRecipeContent.number(value))
            } else if let keyPath = field.metric.numericKeyPath, let value = content.targets[keyPath: keyPath] {
                HomeRecipeValue(title, value: HomeRecipeContent.number(value))
            } else if field.metric == .grind, !content.targets.grind.isEmpty {
                HomeRecipeValue(title, value: content.targets.grind)
            } else if field.metric == .dilution, !content.targets.dilution.isEmpty {
                HomeRecipeValue(title, value: content.targets.dilution)
            }
        }
    }
}

struct HomeAttemptDetailScreen: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let attemptID: UUID
    let onRepeat: (HomeRecipeRecord?, HomeRecipeContent?) -> Void
    let onServing: (HomeAttemptRecord) -> Void
    let onSaveRecipe: (HomeRecipeContent) -> Void
    let onShare: (HomeAttemptRecord) -> Void
    @State private var choosingComparison = false
    @State private var comparison: HomeAttemptRecord?
    private var attempt: HomeAttemptRecord? { store.workspace.attempts.first { $0.id == attemptID } }
    private var recipe: HomeRecipeRecord? { store.workspace.recipes.first { $0.id == attempt?.recipe?.recipeID } }

    var body: some View {
        List {
            if let attempt {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(attempt.publicationStatus == .published ? "Your journal" : "Saved privately",
                              systemImage: attempt.publicationStatus == .published ? "book" : "lock.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.mugshotSageText)
                        Text(attempt.name)
                            .mugshotDisplay(size: 27)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(attempt.createdAt, style: .date).font(.subheadline).foregroundStyle(Color.roastBrown)
                        postStatus(attempt)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    ForEach(attempt.photoNames, id: \.self) { name in
                        if let image = store.photo(name) {
                            Image(uiImage: image).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16))
                                .accessibilityLabel("Photo of this make")
                        } else {
                            Label("Photo unavailable on this device", systemImage: "photo.badge.exclamationmark")
                                .foregroundStyle(Color.roastBrown)
                            Button("Retry photo sync") { Task { await store.synchronize() } }
                        }
                    }
                    Text(attempt.resolvedRating.map { "\(HomeRecipeContent.number($0)) / 5" } ?? "Unrated")
                    if let caption = attempt.caption { Text(caption) }
                    if !attempt.reaction.isEmpty { Text(attempt.reaction) }
                    if !attempt.privateNote.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Private note", systemImage: "lock.fill")
                                .font(.subheadline).foregroundStyle(Color.roastBrown)
                            Text(attempt.privateNote).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let makeAgain = attempt.makeAgain { HomeRecipeValue("Make again", value: makeAgain.title) }
                }
                if let cup = attempt.preparation, !cup.ingredients.isEmpty {
                    Section("In this cup") {
                        ForEach(cup.ingredients) { row in
                            HomeRecipeValue(row.name, value: row.recipeAmount)
                        }
                    }
                }
                Section("Recorded measurements") {
                    let preparation = attempt.preparation ?? attempt.targets
                    if preparation == nil || preparation?.template == .coffee || preparation?.template == .preparation {
                        let method = preparation?.method
                        measurement(method?.inputLabel ?? "Coffee", value: attempt.actuals.dose, target: attempt.plannedTargets?.dose, unit: "g")
                        measurement(method?.outputLabel ?? "Yield or water", value: attempt.actuals.output,
                                    target: attempt.plannedTargets?.resolvedOutput, unit: method?.outputUnit ?? "g")
                    }
                    measurement("Time", value: attempt.actuals.seconds,
                                target: attempt.plannedTargets?.seconds ?? attempt.plannedTargets?.steepSeconds, unit: "sec")
                    measurement("Temperature", value: attempt.actuals.temperature, target: attempt.plannedTargets?.temperature, unit: "°C")
                    if !attempt.actuals.grind.isEmpty {
                        HomeRecipeValue("Grind", value: attempt.actuals.grind)
                    }
                    ForEach(attempt.actuals.customFields.filter(\.isVisible)) { field in
                        HomeRecipeValue(field.label.isEmpty ? "Detail" : field.label,
                                        value: [field.value, field.unit].filter { !$0.isEmpty }.joined(separator: " "))
                    }
                    if !hasMeasurements(attempt) {
                        Text("No measurements recorded. Targets describe the plan for this make.")
                            .font(.subheadline).foregroundStyle(Color.roastBrown)
                    }
                    if !attempt.actuals.dilution.isEmpty { HomeRecipeValue("Serving dilution", value: attempt.actuals.dilution) }
                    if let amount = attempt.actuals.batchMilliliters { HomeRecipeValue("Batch made", value: "\(HomeRecipeContent.number(amount)) ml") }
                    if let amount = attempt.actuals.servingMilliliters { HomeRecipeValue("Serving amount", value: "\(HomeRecipeContent.number(amount)) ml") }
                }
                if !attempt.nextTimeNote.isEmpty { Section("For next time") { Text(attempt.nextTimeNote) } }
                if let reference = attempt.recipe {
                    let others = store.workspace.attempts.filter { $0.id != attempt.id && $0.recipe?.recipeID == reference.recipeID }
                        .sorted { $0.createdAt > $1.createdAt }
                    if !others.isEmpty {
                        Section("Compare results") {
                            Button {
                                choosingComparison = true
                            } label: {
                                Label("Compare with another make", systemImage: "arrow.left.arrow.right")
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .confirmationDialog("Choose a make", isPresented: $choosingComparison) {
                                ForEach(others) { other in
                                    Button("\(other.createdAt.formatted(date: .abbreviated, time: .shortened)) · \(other.resolvedRating.map { HomeRecipeContent.number($0) + " / 5" } ?? "Unrated")") {
                                        comparison = other
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    if attempt.preparation?.method == .coldBrew, attempt.batchSourceAttemptID == nil {
                        Button("Log a serving from this batch") { onServing(attempt) }
                    }
                    Button("Make again") { onRepeat(recipe, recipe == nil ? attempt.preparation : nil) }
                        .buttonStyle(PrimaryButtonStyle())
                    if RoadmapFeatureFlags.libraryEnabled {
                        RecipePinControl(store: store, attempt: attempt)
                        RecipeDefaultRetry(store: store, attempt: attempt)
                    }
                    Button("Use this attempt’s setup") { onRepeat(recipe, attempt.recipeCandidate) }
                    if RoadmapFeatureFlags.libraryEnabled {
                        if attempt.recipe == nil {
                            Button("Save as recipe") {
                                do {
                                    try store.saveDrink(from: attempt.id, owner: store.scope)
                                    Task { await store.synchronize() }
                                } catch { store.errorMessage = error.localizedDescription }
                            }
                        }
                    } else {
                        Button("Save as recipe") { onSaveRecipe(attempt.recipeCandidate) }
                    }
                    if attempt.publicationStatus != .published {
                        Button("Share this make", systemImage: "square.and.arrow.up") { onShare(attempt) }
                    }
                    if let recipe {
                        Button(recipe.favoriteAttemptID == attemptID ? "Unpin favorite result" : "Pin favorite result") {
                            do {
                                try store.mutate { state in
                                    if let index = state.recipes.firstIndex(where: { $0.id == recipe.id }) {
                                        state.recipes[index].favoriteAttemptID = recipe.favoriteAttemptID == attemptID ? nil : attemptID
                                    }
                                }
                            } catch { store.errorMessage = error.localizedDescription }
                        }
                    }
                }
            } else {
                ContentUnavailableView("Make unavailable", systemImage: "cup.and.saucer")
            }
        }.navigationTitle("My make").navigationBarTitleDisplayMode(.inline)
            .homeRecipePage()
            .sheet(item: $comparison) { other in
                if let attempt { HomeAttemptComparisonScreen(current: attempt, previous: other) }
            }
    }
    @ViewBuilder
    private func postStatus(_ attempt: HomeAttemptRecord) -> some View {
        switch attempt.publicationStatus {
        case .published:
            Label("Post published", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color.mugshotSageText)
            Text("Private notes stay in your journal.")
                .font(.subheadline)
                .foregroundStyle(Color.roastBrown)
        case .failed:
            Label("Your post draft is saved and ready to retry.", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                .foregroundStyle(Color.roastBrown)
        case .posting:
            Label("Posting…", systemImage: "arrow.triangle.2.circlepath")
                .foregroundStyle(Color.roastBrown)
        case .draft:
            Label("Post draft", systemImage: "doc")
                .foregroundStyle(Color.roastBrown)
        case nil:
            EmptyView()
        }
    }

    private func hasMeasurements(_ attempt: HomeAttemptRecord) -> Bool {
        let values = attempt.actuals
        return values.dose != nil || values.output != nil || values.seconds != nil
            || values.temperature != nil || !values.grind.isEmpty || !values.dilution.isEmpty
            || values.batchMilliliters != nil || values.servingMilliliters != nil || values.customFields.contains(where: \.isVisible)
    }

    @ViewBuilder
    private func measurement(_ name: String, value: Double?, target: Double?, unit: String) -> some View {
        if value != nil || target != nil {
            VStack(alignment: .leading, spacing: 4) {
                HomeRecipeValue(name, value: value.map { "\(HomeRecipeContent.number($0)) \(unit)" } ?? "Not recorded")
                if let target {
                    let plan = unit == "sec"
                        ? HomeRecipeContent.durationSummary(target)
                        : "\(HomeRecipeContent.number(target)) \(unit)"
                    Text("Target · \(plan)").font(.subheadline).foregroundStyle(Color.roastBrown)
                }
            }
        }
    }
}

/// The comparison describes observations without inferring causes.
private struct HomeAttemptComparisonScreen: View {
    let current: HomeAttemptRecord
    let previous: HomeAttemptRecord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Compare what you recorded. Beans, equipment and preparation can all affect the result.")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                }
                result(current, title: "This make")
                result(previous, title: "Other make")
            }
            .accessibilityIdentifier("home.make.comparison")
            .navigationTitle("Compare makes").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }
                }
            }
            .homeRecipePage()
        }
    }

    private func result(_ attempt: HomeAttemptRecord, title: String) -> some View {
        Section(title) {
            Text(attempt.createdAt.formatted(date: .abbreviated, time: .shortened)).font(.headline)
            HomeRecipeValue("Rating", value: attempt.rating.map { "\(HomeRecipeContent.number($0)) / 5" } ?? "Unrated")
            if !attempt.reaction.isEmpty { HomeRecipeValue("Reaction", value: attempt.reaction) }
            let preparation = attempt.preparation ?? attempt.targets
            if preparation?.template == .coffee || preparation?.template == .preparation {
                let method = preparation?.method
                metric(method?.inputLabel ?? "Coffee", attempt.actuals.dose, "g")
                metric(method?.outputLabel ?? "Water", attempt.actuals.output, method?.outputUnit ?? "g")
                metric("Time", attempt.actuals.seconds, "sec")
                metric("Temperature", attempt.actuals.temperature, "°C")
                HomeRecipeValue("Grind", value: attempt.actuals.grind.isEmpty ? "Not recorded" : attempt.actuals.grind)
                HomeRecipeValue("Beans", value: preparation?.coffee?.displayName ?? "Not recorded")
                HomeRecipeValue("Equipment", value: preparation?.equipment.map(\.displayName).joined(separator: ", ").nonemptyComparisonValue ?? "Not recorded")
            }
            if attempt.actuals.servingMilliliters != nil { metric("Serving", attempt.actuals.servingMilliliters, "ml") }
            if !attempt.actuals.dilution.isEmpty { HomeRecipeValue("Dilution", value: attempt.actuals.dilution) }
            if !attempt.privateNote.isEmpty {
                Label(attempt.privateNote, systemImage: "lock.fill").accessibilityHint("Private note")
            }
        }
    }

    private func metric(_ title: String, _ value: Double?, _ unit: String) -> some View {
        HomeRecipeValue(title, value: value.map { "\(HomeRecipeContent.number($0)) \(unit)" } ?? "Not recorded")
    }
}

private extension String {
    var nonemptyComparisonValue: String? { isEmpty ? nil : self }
}

struct HomePreparationScreen: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let sessionID: UUID
    let onFinish: (HomeAttemptRecord) -> Void
    var onDiscard: () -> Void = {}
    var onKeep: () -> Void = {}
    @State private var linked: HomeLinkedRecipeSheet?
    @State private var preparingLinked: HomeLinkedRecipeSheet?
    @State private var scale: Double = 1
    @State private var scalingBasis = "Multiplier"
    @State private var scalingError: String?
    @Environment(\.scenePhase) private var scenePhase
    @State private var authorizedContent: HomeRecipeContent?
    @State private var sourceError: String?
    @State private var confirmsDiscard = false
    private var session: HomePreparationSession? { store.workspace.sessions.first { $0.id == sessionID } }

    var body: some View {
        List {
            if let session, let content = session.attempt.preparation ?? authorizedContent {
                Section {
                    HomeRecipeRow(content: content)
                    let timerLayout = textSize >= .xLarge
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(spacing: 12))
                    timerLayout {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            VStack(alignment: .leading, spacing: 8) {
                                let elapsed = session.timerStartedAt.map { max(0, context.date.timeIntervalSince($0)) }
                                    ?? (content.method == .coldBrew ? session.elapsed(at: context.date) : 0)
                                let display = Duration.seconds(elapsed).formatted(.time(pattern: .hourMinuteSecond))
                                Text(display)
                                    .font(.largeTitle.monospacedDigit())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.65)
                                    .accessibilityLabel("Elapsed time")
                                    .accessibilityValue(display)
                                if let readyAt = session.readyAt {
                                    Text("Ready around \(readyAt.formatted(date: .abbreviated, time: .shortened))")
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if content.method != .coldBrew {
                            Button {
                                change { $0.timerStartedAt = .now }
                            } label: {
                                Text(session.timerStartedAt == nil ? "Start timer" : "Restart timer")
                                    .frame(minHeight: 44)
                                    .fixedSize(horizontal: !textSize.isAccessibilitySize, vertical: true)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if session.readyAt != nil {
                        Button(session.reminderEnabled ? "Cancel reminder" : "Set a reminder") {
                            Task {
                                do { try await store.setReminder(for: session, enabled: !session.reminderEnabled) }
                                catch { store.errorMessage = error.localizedDescription }
                            }
                        }
                    }
                    if session.stepIndex == 0, session.attempt.preparation != nil {
                        Picker("Scale by", selection: $scalingBasis) {
                            Text("Multiplier").tag("Multiplier")
                            Text("Servings").tag("Servings")
                            if content.targets.dose != nil { Text("Coffee dose").tag("Coffee dose") }
                        }
                        let layout = textSize >= .xxLarge
                            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                            : AnyLayout(HStackLayout(spacing: 10))
                        layout {
                            TextField(scalingBasis == "Coffee dose" ? "Coffee dose (g)" : scalingBasis, value: $scale, format: .number)
                                .mugshotInput()
                                .keyboardType(.decimalPad)
                                .frame(minWidth: 64, minHeight: 44)
                                .accessibilityLabel(scalingBasis)
                            Button("Scale amounts") {
                                let divisor = scalingBasis == "Servings" ? content.servings
                                    : scalingBasis == "Coffee dose" ? (content.targets.dose ?? 0) : 1
                                guard scale.isFinite, scale > 0, divisor.isFinite, divisor > 0 else {
                                    scalingError = "Enter a positive amount to scale this recipe."
                                    return
                                }
                                change { $0.attempt.preparation = content.scaled(by: scale / divisor) }
                                scalingError = nil
                                scalingBasis = "Multiplier"
                                scale = 1
                            }
                            .buttonStyle(SecondaryButtonStyle())
                        }
                        if let scalingError { Text(scalingError).font(.footnote).foregroundStyle(Color.roastBrown) }
                    }
                }
                if content.template == .preparation, content.metricConfiguration != nil {
                    Section("Targets") {
                        HomeConfiguredTargetSummary(content: content)
                    }
                } else if content.template == .coffee {
                    Section("Targets") {
                        if let dose = content.targets.dose {
                            HomeRecipeValue(content.method.inputLabel, value: "\(HomeRecipeContent.number(dose)) g")
                        }
                        if let output = content.targets.resolvedOutput {
                            HomeRecipeValue(content.method.outputLabel,
                                value: "\(HomeRecipeContent.number(output)) \(content.method.outputUnit)")
                        }
                        if let ratio = content.targets.resolvedRatio {
                            HomeRecipeValue("Ratio", value: "1:\(HomeRecipeContent.number(ratio))")
                        }
                        if let seconds = content.targets.seconds {
                            HomeRecipeValue("Target time", value: HomeRecipeContent.durationSummary(seconds))
                        }
                        if let steep = content.targets.steepSeconds {
                            HomeRecipeValue("Steep", value: HomeRecipeContent.durationSummary(steep))
                        }
                        if !content.targets.grind.isEmpty { HomeRecipeValue("Grind", value: content.targets.grind) }
                        if let temperature = content.targets.temperature {
                            HomeRecipeValue("Temperature", value: "\(HomeRecipeContent.number(temperature)) °C")
                        }
                        if !content.targets.dilution.isEmpty {
                            HomeRecipeValue("Serving dilution", value: content.targets.dilution)
                        }
                    }
                }
                let visibleFields = content.fields.filter(\.isVisible)
                if !visibleFields.isEmpty {
                    Section("Recipe details") {
                        ForEach(visibleFields) { field in
                            HomeRecipeValue(field.label.isEmpty ? "Detail" : field.label,
                                value: field.value.isEmpty ? "Not set" : [field.value, field.unit].filter { !$0.isEmpty }.joined(separator: " "))
                        }
                    }
                }
                if !content.notes.isEmpty { Section("Preparation notes") { Text(content.notes) } }
                if !content.ingredients.isEmpty {
                    Section("Ingredients") {
                        ForEach(content.ingredients) { item in
                            Toggle(isOn: Binding(get: { session.completedIngredientIDs.contains(item.id) }, set: { checked in
                                change { if checked { $0.completedIngredientIDs.insert(item.id) } else { $0.completedIngredientIDs.remove(item.id) } }
                            })) {
                                Text([item.name, item.displayAmount].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                            if let reference = item.recipe {
                                Button("View \(item.name)") { linked = HomeLinkedRecipeSheet(reference: reference) }
                                Toggle("Already prepared", isOn: Binding(get: {
                                    session.linkedPreparations?.first { $0.reference == reference }?.completedAt != nil
                                }, set: { ready in
                                    change {
                                        var progress = $0.linkedPreparations ?? []
                                        progress.removeAll { $0.reference == reference }
                                        progress.append(HomeLinkedPreparationProgress(reference: reference, completedAt: ready ? .now : nil))
                                        $0.linkedPreparations = progress
                                    }
                                }))
                                Button("Prepare \(item.name)") { preparingLinked = HomeLinkedRecipeSheet(reference: reference) }
                            }
                        }
                    }
                }
                if content.visibleSteps.indices.contains(session.stepIndex) {
                    let step = content.visibleSteps[session.stepIndex]
                    Section("Step \(session.stepIndex + 1) of \(content.visibleSteps.count)") {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(step.instruction).mugshotDisplay(size: 23)
                                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                            if let start = step.startSeconds { Text("At \(HomeRecipeContent.number(start)) seconds") }
                            if let water = content.cumulativeWater(through: session.stepIndex) {
                                HomeRecipeValue("Cumulative water", value: "\(HomeRecipeContent.number(water)) g")
                                    .accessibilityValue("\(HomeRecipeContent.number(water)) grams")
                                    .accessibilityIdentifier("home.make.cumulative-water")
                            }
                            if let wait = step.waitSeconds { Text("Wait \(HomeRecipeContent.number(wait)) seconds") }
                        }
                        .padding(.vertical, 6)
                        if content.visibleSteps.indices.contains(session.stepIndex + 1) {
                            let next = content.visibleSteps[session.stepIndex + 1].instruction
                            Button {
                                change { $0.stepIndex += 1 }
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Label("Next step", systemImage: "arrow.right")
                                        .font(.body.weight(.semibold))
                                    Text(next)
                                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .accessibilityIdentifier("home.make.next")
                        }
                        if session.stepIndex > 0 { Button("Previous step") { change { $0.stepIndex -= 1 } } }
                    }
                }
                Section {
                    Button(content.method == .coldBrew ? "Finish batch" : "Finished") { finish(session, measured: true) }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("home.make.finish")
                    Button("I’ve already made it") { finish(session, measured: false) }
                }
            } else if let session {
                Section {
                    if let sourceError {
                        Label(sourceError, systemImage: "book.closed").foregroundStyle(Color.roastBrown)
                    } else {
                        ProgressView("Opening the original recipe…")
                    }
                    Button("Log without instructions") { finish(session, measured: false) }
                }
            }
            if let error = store.errorMessage {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Color.roastBrown)
            }
        }
            .mugshotKeyboardControls()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Make").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .topBarTrailing) {
                    Button("Cancel") { confirmsDiscard = true }
                }
            }
            .confirmationDialog("Discard this preparation?", isPresented: $confirmsDiscard) {
                Button("Keep for later", action: onKeep)
                Button("Discard preparation", role: .destructive, action: onDiscard)
                Button("Continue making", role: .cancel) { }
            } message: {
                Text("Discard removes this unfinished session. The saved recipe is unchanged.")
            }
            .homeRecipePage()
            .sheet(item: $linked) { item in HomeLinkedRecipeDetail(store: store, reference: item.reference) }
            .sheet(item: $preparingLinked) { item in
                HomeLinkedPreparationScreen(store: store, parentSessionID: sessionID, reference: item.reference)
            }
            .task(id: scenePhase) {
                // No-copy instructions remain in memory only and are authorized
                // again after backgrounding; durable progress contains no source text.
                guard session?.attempt.preparation == nil else { return }
                authorizedContent = nil
                guard scenePhase == .active, let reference = session?.attempt.recipe else { return }
                let scope = store.scope
                do {
                    let client = try SupabaseClientProvider.shared.client()
                    let content = try await HomeRecipeWorkspaceService(client: client).content(versionID: reference.versionID)
                    guard store.scope == scope, !Task.isCancelled else { return }
                    authorizedContent = content
                    sourceError = content == nil ? "Preparation details are unavailable. You can still log your result." : nil
                } catch {
                    guard store.scope == scope, !Task.isCancelled else { return }
                    sourceError = "The original recipe is private, removed, or offline. Your progress is saved."
                }
            }
    }
    private func change(_ update: (inout HomePreparationSession) -> Void) {
        guard var value = session else { return }
        update(&value)
        do { try store.saveSession(value) } catch { store.errorMessage = error.localizedDescription }
    }
    private func finish(_ session: HomePreparationSession, measured: Bool) {
        do {
            let method = (session.attempt.preparation ?? authorizedContent)?.method
            // A cold-brew finish records the durable end timestamp, but elapsed
            // time remains an optional actual instead of being silently asserted.
            let recordsTimerActual = measured && method != .coldBrew
            let attempt = try store.finishPreparation(sessionID: session.id,
                measuredTimer: recordsTimerActual, content: authorizedContent)
            onFinish(attempt)
        } catch { store.errorMessage = error.localizedDescription }
    }
}

private struct HomeLinkedPreparationScreen: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let parentSessionID: UUID
    let reference: HomeRecipeReference
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    private var progress: HomeLinkedPreparationProgress {
        store.workspace.sessions.first { $0.id == parentSessionID }?.linkedPreparations?
            .first { $0.reference == reference } ?? HomeLinkedPreparationProgress(reference: reference)
    }

    var body: some View {
        NavigationStack {
            List {
                if let content = store.workspace.version(reference)?.content {
                    Section {
                        HomeRecipeRow(content: content)
                        Text("This prepares a component for your drink. It does not create a separate journal entry.")
                            .font(.footnote).foregroundStyle(Color.roastBrown)
                        if let startedAt = progress.startedAt {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Text(Duration.seconds(max(0, (progress.completedAt ?? context.date).timeIntervalSince(startedAt))).formatted(.time(pattern: .hourMinuteSecond)))
                                    .font(.title.monospacedDigit())
                            }
                        }
                        Button(progress.startedAt == nil ? "Start timer" : "Restart timer") { update { $0.startedAt = .now; $0.completedAt = nil } }
                    }
                    HomeRecipeInformation(content: content, onLinked: nil)
                    if content.visibleSteps.indices.contains(progress.stepIndex) {
                        Section("Current step") {
                            Text(content.visibleSteps[progress.stepIndex].instruction)
                                .mugshotDisplay(size: 23).accessibilityAddTraits(.isHeader)
                            if let water = content.cumulativeWater(through: progress.stepIndex) {
                                HomeRecipeValue("Cumulative water", value: "\(HomeRecipeContent.number(water)) g")
                                    .accessibilityElement(children: .combine)
                                    .accessibilityLabel("Cumulative water")
                                    .accessibilityValue("\(HomeRecipeContent.number(water)) grams")
                                    .accessibilityIdentifier("home.make.component.cumulative-water")
                            }
                            if progress.stepIndex + 1 < content.visibleSteps.count {
                                Button("Next step") { update { $0.stepIndex += 1 } }
                            }
                            if progress.stepIndex > 0 { Button("Previous step") { update { $0.stepIndex -= 1 } } }
                        }
                    }
                    Section {
                        Button("Ready for my drink") {
                            if update({ $0.completedAt = .now }) { dismiss() }
                        }.buttonStyle(PrimaryButtonStyle())
                    }
                } else { Text("This linked version is unavailable. Your drink progress is saved.") }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Prepare component").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Close") { dismiss() }
                }
            }
            .homeRecipePage()
        }
    }

    @discardableResult private func update(_ change: (inout HomeLinkedPreparationProgress) -> Void) -> Bool {
        do {
            try store.mutate { state in
                guard let index = state.sessions.firstIndex(where: { $0.id == parentSessionID }) else {
                    throw HomeRecipeWorkspaceError.unavailableReference
                }
                var value = progress
                change(&value)
                var all = state.sessions[index].linkedPreparations ?? []
                all.removeAll { $0.reference == reference }
                all.append(value)
                state.sessions[index].linkedPreparations = all
            }
            return true
        } catch { self.error = error.localizedDescription; return false }
    }
}
