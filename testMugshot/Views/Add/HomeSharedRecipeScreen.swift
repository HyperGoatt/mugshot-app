import SwiftUI

/// Shared recipes are re-authorized on opening. Saving a reference is not a
/// license to copy instructions, and an adaptation always retains attribution.
struct HomeSharedRecipeScreen: View {
    let versionID: UUID
    let ownerID: UUID?
    let onShare: (SipDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @State private var projection: RemoteVisitRecipeProjection?
    @State private var content: HomeRecipeContent?
    @State private var error: String?
    @State private var editor: HomeRecipeEditorDraft?
    @State private var launch: HomeSharedMakeLaunch?
    @State private var linked: HomeLinkedRecipeSheet?
    @State private var savedRecipeID: UUID?
    @State private var temporaryGuide = false
    @State private var finishedGuide = false
    @State private var guideStep = 0
    @State private var guideStarted: Date?
    @State private var guideDuration: Double?

    var body: some View {
        NavigationStack {
            List {
                if let projection, let content {
                    HomeSharedRecipeActions(
                        projection: projection, content: content, canKeepInstructions: canKeepInstructions,
                        isSaved: isSaved, signedIn: ownerID != nil,
                        make: { start(content, guided: true) },
                        log: { start(content, guided: false) },
                        save: { saveReference(projection) }
                    ) {
                        var copy = content
                        copy.sourceVersionID = projection.recipeVersionID
                        copy.creatorCredit = projection.owner?.personLabel ?? content.creatorCredit
                        // Component instructions are not copied with the parent.
                        // Retain ingredient names/amounts; the source stays credited.
                        copy.ingredients = copy.ingredients.map { var ingredient = $0; ingredient.recipe = nil; return ingredient }
                        editor = HomeRecipeEditorDraft(content: copy)
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.roastBrown)
                    }
                    HomeRecipeInformation(content: content) { reference in linked = HomeLinkedRecipeSheet(reference: reference) }
                    if let legacy = content.legacyDetails {
                        Section("Original recipe record") {
                            Text("These are the original values. This record doesn’t say whether they were targets or measurements.")
                                .font(.subheadline).foregroundStyle(Color.roastBrown)
                            if let dose = legacy.doseGrams { HomeRecipeValue("Coffee", value: "\(HomeRecipeContent.number(dose)) g") }
                            if let yield = legacy.yieldGrams { HomeRecipeValue("Yield", value: "\(HomeRecipeContent.number(yield)) g") }
                            if let seconds = legacy.brewTimeSeconds { HomeRecipeValue("Time", value: "\(seconds) sec") }
                        }
                    }
                } else if let error { ContentUnavailableView(error, systemImage: "book.closed") }
                else { ProgressView("Opening recipe…") }
            }
            .navigationTitle("Recipe").navigationBarTitleDisplayMode(.inline)
            .homeRecipePage()
            .toolbar {
                MugshotToolbarAction(placement: .automatic) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: versionID) { await load() }
            .onChange(of: store.scope) { _, scope in
                if scope.userID != ownerID {
                    projection = nil; content = nil; editor = nil; launch = nil; linked = nil
                    dismiss()
                }
            }
            .sheet(item: $editor) { draft in
                NavigationStack {
                    HomeRecipeEditorView(store: store, draft: draft) { id in savedRecipeID = id }
                }
            }
            .navigationDestination(isPresented: Binding(get: { savedRecipeID != nil }, set: { if !$0 { savedRecipeID = nil } })) {
                if let savedRecipeID {
                    HomeRecipeDetailScreen(store: store, recipeID: savedRecipeID,
                        onEdit: { editor = $0 }, onLog: { if let value = $0.current?.content { start(value, guided: false, owned: $0) } },
                        onMake: { if let value = $0.current?.content { start(value, guided: true, owned: $0) } },
                        onAttempt: { id in launch = HomeSharedMakeLaunch(attempt: store.workspace.attempts.first { $0.id == id }) })
                }
            }
            .sheet(item: $linked) { reference in
                HomeSharedRecipeScreen(versionID: reference.reference.versionID, ownerID: ownerID, onShare: onShare)
            }
            .fullScreenCover(isPresented: $temporaryGuide, onDismiss: {
                guard finishedGuide, let content else { return }
                finishedGuide = false
                start(content, guided: false)
            }) {
                if let content, let ownerID, store.scope == .user(ownerID) {
                    VStack {
                        Button("Back to recipe") { temporaryGuide = false }.frame(minHeight: 44)
                        RecipeGuide(store: store, recipeID: nil, cup: .constant(content), step: $guideStep,
                                    started: $guideStarted, duration: $guideDuration, batches: .constant(nil), readOnly: true) {
                            finishedGuide = true
                            temporaryGuide = false
                        }
                    }.background(Color.creamWhite.ignoresSafeArea())
                }
            }
            .fullScreenCover(item: $launch) { item in
                HomeRecipeExperienceView(ownerID: ownerID, initialAttempt: item.attempt, initialSessionID: item.sessionID, onShare: onShare)
            }
        }
    }
    private var isSaved: Bool { store.workspace.savedReferences?.contains { $0.versionID == versionID } == true }
    private var canKeepInstructions: Bool {
        projection?.canSaveAndAdapt == true || (ownerID != nil && projection?.owner?.id == ownerID)
    }
    private func load() async {
        projection = nil; content = nil; error = nil
        guard let ownerID else { error = "Sign in to open shared recipes."; return }
        store.activate(.user(ownerID))
        do {
            let client = try SupabaseClientProvider.shared.client()
            guard let value = try await VisitService(client: client).fetchRecipeProjection(recipeVersionId: versionID) else {
                throw HomeRecipeWorkspaceError.unavailableReference
            }
            let native = try await HomeRecipeWorkspaceService(client: client).content(versionID: versionID)
            guard store.scope == .user(ownerID) else { return }
            let projectedMethod = value.brewMethod?.remoteTrimmedNonEmpty
            let matchedMethod = HomeBrewMethod.allCases.first {
                $0.rawValue == projectedMethod || $0.title == projectedMethod
            }
            var resolved = native ?? HomeRecipeContent(name: value.recipeName, template: .coffee,
                method: matchedMethod ?? .other,
                steps: (value.brewDetails.steps ?? []).map { HomePreparationStep(instruction: $0.instruction, waitSeconds: $0.durationSeconds.map(Double.init)) },
                legacyDetails: value.brewDetails)
            if native == nil, matchedMethod == nil, let projectedMethod {
                // Public projections can contain methods introduced by a newer
                // client. Keep the exact identifier editable instead of
                // collapsing it into a lossy generic "Other" value.
                resolved.customMethodName = projectedMethod
            }
            resolved.sourceVersionID = value.recipeVersionID
            resolved.sourceReuseAllowed = value.canSaveAndAdapt || value.owner?.id == ownerID
            resolved.creatorCredit = value.owner?.personLabel ?? resolved.creatorCredit
            projection = value; content = resolved
        } catch { self.error = "This recipe is unavailable. It may be private, removed, or offline." }
    }
    private func saveReference(_ recipe: RemoteVisitRecipeProjection) {
        error = nil
        guard let ownerID, store.scope == .user(ownerID), recipe.recipeVersionID == versionID else { return }
        do {
            try store.mutate { workspace in
                var references = workspace.savedReferences ?? []
                references.removeAll { $0.versionID == versionID }
                references.append(HomeSavedRecipeReference(recipeID: recipe.recipeIdentityID, versionID: versionID, name: recipe.recipeName))
                workspace.savedReferences = references
            }
            Task { if store.scope == .user(ownerID) { await store.synchronize() } }
            MugshotAnalytics.shared.capture(.homeRecipe(.referenceSaved, hasRecipe: true, durationSeconds: 0))
        } catch { self.error = error.localizedDescription }
    }
    private func start(_ content: HomeRecipeContent, guided: Bool, owned: HomeRecipeRecord? = nil) {
        guard let ownerID, store.scope == .user(ownerID) else { return }
        error = nil
        if RoadmapFeatureFlags.libraryEnabled, content.template != .component {
            if guided && !canKeepInstructions && owned == nil {
                // A live, read-only guide. Protected directions never enter an autosaved draft.
                temporaryGuide = true
                return
            }
            var cup = owned?.current?.content ?? (canKeepInstructions ? content : .namedCup(content.name))
            if owned == nil {
                cup.ingredients = cup.ingredients.map { var row = $0; row.recipe = nil; return row }
                if !canKeepInstructions {
                    cup.creatorCredit = projection?.owner?.personLabel ?? ""
                    cup.sourceReuseAllowed = false
                }
            }
            let use = RecipeUse(content: cup, reference: owned?.reference, action: guided ? .make : .capture)
            onShare(use.draft(ownerID: ownerID))
            return
        }
        var attempt = HomeAttemptRecord.fresh(from: owned)
        if owned == nil {
            attempt.name = content.name
            // Access is not copying permission. Protected source instructions
            // stay ephemeral; their referenced attempt records only the result.
            attempt.targets = canKeepInstructions ? content : nil
            attempt.preparation = canKeepInstructions ? content : nil
            attempt.recipe = projection.map { HomeRecipeReference(recipeID: $0.recipeIdentityID, versionID: $0.recipeVersionID) }
        }
        do {
            if guided {
                let readyAt = content.targets.steepSeconds.map { Date.now.addingTimeInterval($0) }
                let session = HomePreparationSession(attempt: attempt, phase: .preparing, readyAtOverride: readyAt)
                try store.saveSession(session)
                launch = HomeSharedMakeLaunch(sessionID: session.id)
            } else {
                try store.saveAttemptDraft(attempt)
                launch = HomeSharedMakeLaunch(attempt: attempt)
            }
        } catch { self.error = error.localizedDescription }
    }
}

private struct HomeSharedMakeLaunch: Identifiable {
    var id = UUID()
    var attempt: HomeAttemptRecord?
    var sessionID: UUID?
}

struct HomePostRecipeList: View {
    let visitID: UUID
    let ownerID: UUID?
    let onShare: (SipDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var recipes: [HomeSavedRecipeReference]?
    @State private var selected: HomeLinkedRecipeSheet?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                HomePostRecipeRows(recipes: recipes, error: error) { recipe in
                    selected = HomeLinkedRecipeSheet(reference: HomeRecipeReference(recipeID: recipe.recipeID, versionID: recipe.versionID))
                }
            }
                .homeRecipePage()
                .navigationTitle("Attached recipes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    MugshotToolbarAction(placement: .automatic) {
                        Button("Done") { dismiss() }
                    }
                }
                .task {
                    do {
                        recipes = try await HomeRecipeWorkspaceService(client: SupabaseClientProvider.shared.client()).postRecipes(visitID: visitID)
                        error = nil
                    }
                    catch { self.error = "Recipe attachments could not be loaded." }
                }
                .sheet(item: $selected) { recipe in
                    HomeSharedRecipeScreen(versionID: recipe.reference.versionID, ownerID: ownerID, onShare: onShare)
                }
        }
    }
}

struct HomePostRecipeRows: View {
    let recipes: [HomeSavedRecipeReference]?
    let error: String?
    let select: (HomeSavedRecipeReference) -> Void

    var body: some View {
        if let recipes, !recipes.isEmpty {
            ForEach(recipes) { recipe in
                Button { select(recipe) } label: {
                    Label(recipe.name, systemImage: "book")
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44)
                }
            }
        } else if let error {
            Label(error, systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.roastBrown)
        } else if recipes == nil {
            ProgressView("Checking recipe access…")
        } else {
            Label("No accessible recipe attachments.", systemImage: "book.closed")
                .foregroundStyle(Color.roastBrown)
        }
    }
}

struct HomeSharedRecipeActions: View {
    let projection: RemoteVisitRecipeProjection
    let content: HomeRecipeContent
    let canKeepInstructions: Bool
    let isSaved: Bool
    let signedIn: Bool
    let make: () -> Void
    let log: () -> Void
    let save: () -> Void
    let adapt: () -> Void

    var body: some View {
        Section {
            HomeRecipeHeading(
                content: content,
                credit: "Version \(projection.versionNumber) · \(projection.owner?.personLabel ?? "Mugshot recipe")"
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            if !canKeepInstructions {
                Label("Follow the original here. Only your result goes into your journal.", systemImage: "lock.fill")
                    .font(.subheadline).foregroundStyle(Color.roastBrown)
            }
            if content.isActionable && content.template != .component {
                Button("Make this", systemImage: "play.fill", action: make)
                    .buttonStyle(PrimaryButtonStyle())
            }
            if content.template != .component {
                Button("Log a sip", systemImage: "plus", action: log)
            }
        }
        Section {
            Button(isSaved ? "Saved in Recipes" : "Save recipe",
                   systemImage: isSaved ? "bookmark.fill" : "bookmark", action: save)
                .disabled(isSaved || !signedIn)
            if canKeepInstructions {
                Button("Adapt my own recipe", systemImage: "square.and.pencil", action: adapt)
            }
        } footer: {
            Text(canKeepInstructions
                 ? "Save a link to this version or adapt a copy with the creator credited."
                 : "Saving a link keeps this version in your library while you have access.")
                .foregroundStyle(Color.roastBrown)
        }
    }
}
