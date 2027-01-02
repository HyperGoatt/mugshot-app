import SwiftUI

extension RecipeUse {
    static func repeatSip(_ previous: HomeAttemptRecord, in state: HomeRecipeWorkspace) -> Self {
        let fresh = state.repeatDrink(previous)
        let cup = fresh.preparation ?? .namedCup(fresh.name)
        let note = fresh.recipe.flatMap { state.record($0.recipeID)?.nextTimeNote } ?? previous.nextTimeNote
        return Self(content: cup, reference: fresh.recipe, action: .setup, reminder: note)
    }
}

enum RecipeBrowseRoute: Hashable {
    case all, search(RecipeShelfFilter, expanded: Bool), collections, folder(UUID), chooseNext
    case imports, pending
}

struct RecipeHomeStart: View {
    @Binding var draft: SipDraft
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let resumeCount: Int
    let onResumeDraft: () -> Void
    let onResumeSession: (UUID) -> Void
    let onAdvanced: () -> Void
    let onCompose: (SipDraft) -> Void
    let onUse: (RecipeUse) -> Void

    @Environment(\.firstSipGuide) private var firstSipGuide
    @State private var library = false
    @State private var destination: RecipeShelfRoute?
    @State private var browse: RecipeBrowseRoute?
    private var owner: LocalAccountScope { .forUserID(draft.ownerUserID) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let firstSipGuide { firstSipGuide }
                SipFlowStartHeader(count: resumeCount, onResume: onResumeDraft)
                VStack(alignment: .leading, spacing: 16) {
                    SipFlowContextPicker(draft: $draft)
                    if store.scope == owner {
                        ForEach(store.workspace.sessions.filter { [.preparing, .awaitingReflection].contains($0.currentPhase) }) { session in
                            RecipeContinueRow(name: session.attempt.name, hint: "Continue where you left off") {
                                onResumeSession(session.id)
                            }
                        }
                        RecipeFrontView(store: store, owner: owner, fromAdd: true, quickName: draft.drinkName,
                                        route: { destination = $0; browse = nil; library = true },
                                        explore: { browse = $0; destination = nil; library = true }, onUse: onUse)
                        HStack {
                            Button("New drink recipe", systemImage: "plus") {
                                destination = .create(component: false)
                                browse = nil
                                library = true
                            }.accessibilityIdentifier("home.newDrink")
                            Spacer()
                            Button("Brew tools", systemImage: "timer", action: onAdvanced)
                                .accessibilityIdentifier("home.brewTools")
                        }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                    }
                }
                .tint(.mugshotSageText)
                .padding(.horizontal, DesignSystem.Space.md).padding(.top, 10).padding(.bottom, 20)
            }.frame(maxWidth: 680).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .fullScreenCover(isPresented: $library) {
            RecipeLibraryView(owner: owner, origin: "Home", initialRoute: destination,
                              initialBrowse: browse, onClose: { library = false },
                              onCompose: { next in library = false; onCompose(next) },
                              onUse: { use in library = false; onUse(use) })
        }
    }
}
