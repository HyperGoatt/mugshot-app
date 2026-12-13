#if DEBUG
import SwiftUI

/// Only the UI-test entry point instantiates this host. None of these
/// projections can authorize a request, change an audience or publish.
struct HomeRecipePreviewHost: View {
    enum Sample: String {
        case shared, reference, unavailable, permission, restricted, alreadyPublic, guest
        case failedPost, published, version, missing, comparison
        case checking, empty, failed, attached
    }

    static var sample: Sample? {
        let prefix = "--ui-testing-home-review="
        return ProcessInfo.processInfo.arguments.first { $0.hasPrefix(prefix) }
            .flatMap { Sample(rawValue: String($0.dropFirst(prefix.count))) }
    }

    let sample: Sample
    @StateObject private var store = HomeRecipeWorkspaceStore(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("HomeReview-\(UUID().uuidString)")
    )
    @State private var ready = false
    private let authorID = UUID(uuidString: "00000000-0000-4000-8000-000000005300")!
    private let recipeID = UUID(uuidString: "00000000-0000-4000-8000-000000005301")!
    private let versionID = UUID(uuidString: "00000000-0000-4000-8000-000000005302")!
    private let attemptID = UUID(uuidString: "00000000-0000-4000-8000-000000005303")!

    private var reference: HomeRecipeReference {
        HomeRecipeReference(recipeID: recipeID, versionID: versionID)
    }

    private var content: HomeRecipeContent {
        var value = HomeRecipeContent.starting(.preparation)
        value.name = "Brown sugar espresso with orange blossom and toasted sesame"
        value.notes = "Warm the cup first. Swirl in the syrup while the espresso is hot."
        value.steps = [HomePreparationStep(instruction: "Pull the espresso", waitSeconds: 28)]
        value.ingredients = [HomeRecipeIngredient(name: "Orange blossom syrup", amount: 5, unit: "ml")]
        return value
    }

    private var projection: RemoteVisitRecipeProjection {
        RemoteVisitRecipeProjection(
            recipeIdentityID: recipeID, recipeVersionID: versionID, recipeName: content.name,
            versionNumber: 2, versionLabel: nil, visibilityValue: sample == .shared || sample == .alreadyPublic ? "everyone" : "friends",
            sourceKindValue: sample == .restricted ? "external" : "original", sourceRecipeVersionID: nil,
            owner: RemoteRecipeOwnerProjection(id: authorID, displayName: "Sam Rivera", username: "sam", avatarURL: nil),
            brewMethod: "Espresso", equipment: nil, brewDetails: .empty, canSaveAndAdapt: sample == .shared || sample == .alreadyPublic
        )
    }

    var body: some View {
        Group {
            switch sample {
            case .guest:
                HomeRecipeSharingConsent(reference: reference, audience: .friends, ownerID: nil) { _ in }
            case .unavailable:
                HomeSharedRecipeScreen(versionID: versionID, ownerID: nil) { _ in }
            case .permission, .restricted, .alreadyPublic:
                NavigationStack {
                    List {
                        HomeRecipeSharingTerms(
                            projection: projection,
                            audience: sample == .alreadyPublic ? .friends : .everyone
                        ) {}
                    }
                    .homeRecipePage()
                    .navigationTitle("Share instructions?")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { MugshotToolbarAction(placement: .cancellationAction) { Button("Cancel") {} } }
                }
            case .shared, .reference:
                NavigationStack {
                    List {
                        HomeSharedRecipeActions(
                            projection: projection, content: content, canKeepInstructions: sample == .shared,
                            isSaved: sample == .reference, signedIn: true, make: {}, log: {}, save: {}, adapt: {}
                        )
                        HomeRecipeInformation(content: content, onLinked: nil)
                    }
                    .navigationTitle("Recipe")
                    .navigationBarTitleDisplayMode(.inline)
                    .homeRecipePage()
                    .toolbar { Button("Done") {} }
                }
            case .checking, .failed, .empty, .attached:
                NavigationStack {
                    List {
                        let item = HomeSavedRecipeReference(recipeID: recipeID, versionID: versionID, name: content.name)
                        HomePostRecipeRows(
                            recipes: sample == .attached ? [item] : sample == .empty ? [] : nil,
                            error: sample == .failed ? "Recipe attachments could not be loaded." : nil
                        ) { _ in }
                    }
                    .homeRecipePage()
                    .navigationTitle("Attached recipes")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") {} }
                }
            case .missing:
                HomeLinkedRecipeDetail(store: store, reference: reference)
            case .failedPost, .published, .comparison, .version:
                NavigationStack {
                    if ready {
                        if sample == .version {
                            HomeRecipeDetailScreen(store: store, recipeID: recipeID, onEdit: { _ in },
                                                   onLog: { _ in }, onMake: { _ in }, onAttempt: { _ in })
                        } else {
                            HomeAttemptDetailScreen(store: store, attemptID: attemptID, onRepeat: { _, _ in },
                                                    onServing: { _ in }, onSaveRecipe: { _ in }, onShare: { _ in })
                        }
                    }
                }
                .onAppear { if !ready { seedLocalWorkspace() } }
            }
        }
        .modifier(MugshotDebugDynamicTypeModifier())
    }

    private func seedLocalWorkspace() {
        store.activate(.guest)
        let day = Date(timeIntervalSince1970: 1_797_100_000)
        var first = content
        first.name = "Brown sugar espresso"
        let recipe = HomeRecipeRecord(id: recipeID, versions: [
            HomeRecipeVersion(createdAt: day.addingTimeInterval(-86_400), content: first),
            HomeRecipeVersion(id: versionID, number: 2, createdAt: day, content: content)
        ])
        let attempt = HomeAttemptRecord(
            id: attemptID, createdAt: day, name: content.name, recipe: reference, targets: content, preparation: content,
            actuals: HomeAttemptActuals(dose: 18.5, output: 38, seconds: 31, temperature: 93, customFields: [
                HomeCustomField(label: "Pressure", kind: .number, value: "8", unit: "bar"),
                HomeCustomField(label: "Hidden measurement", value: "Hidden value", isVisible: false)
            ]),
            rating: 4.5, reaction: "Loved it", privateNote: "Orange came through after the first sip.",
            nextTimeNote: "A little less syrup.", makeAgain: .withATweak,
            photoNames: sample == .failedPost ? ["missing.jpg"] : [], savedAt: day,
            publicationStatus: sample == .failedPost ? .failed : sample == .published ? .published : nil
        )
        var previous = attempt
        previous.id = UUID()
        previous.createdAt = day.addingTimeInterval(-3600)
        previous.actuals = HomeAttemptActuals(dose: 18, output: 34, seconds: 26)
        previous.rating = 3.5
        previous.privateNote = "A little sharp."
        do {
            try store.mutate {
                $0.recipes = [recipe]
                $0.attempts = [attempt, previous]
            }
            ready = true
        } catch {
            assertionFailure("Could not create the isolated recipe fixture.")
        }
    }
}
#endif
