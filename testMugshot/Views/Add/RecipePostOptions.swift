import SwiftUI

struct RecipePostOptions: View {
    @Binding var draft: SipDraft
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @State private var audience: VisitVisibility?
    @State private var problem: String?
    @State private var checking = false

    private var approved: VisitVisibility {
        draft.permittedAttachments(in: store.workspace).isEmpty ? .private : draft.approvedRecipe?.audience ?? .private
    }

    var body: some View {
        if let cup = draft.recipeCup, draft.launchContext.sourceRecipeIdentityID != nil {
            Divider()
            if let directions = cup.directionsForPost, draft.ownerUserID != nil {
                LogASipV3VisibilitySelector(
                    title: "Recipe",
                    detail: approved == .private ? "Only you can see how you made this." :
                        "\(approved.rawValue) can see the ingredients and steps you approved.",
                    systemImage: "book",
                    selection: Binding(get: { approved }, set: { choice in
                        if choice == .private { draft.approvedRecipe = nil }
                        else { audience = choice }
                    }),
                    enabledOptions: VisitVisibility.allCases.filter { $0.breadth <= draft.visibility.breadth }
                )
                .sheet(item: $audience, onDismiss: { problem = nil }) { choice in
                    preview(directions, audience: choice)
                }
            } else {
                Label("Your recipe stays private.", systemImage: "lock.fill")
                    .font(.subheadline.weight(.medium))
            }
            if draft.visibility != .private, !cup.creatorCredit.recipeTrim.isEmpty, approved == .private {
                let credit = "Inspired by \(cup.creatorCredit.recipeTrim)"
                if !draft.socialCaption.contains(credit) {
                    Button("Credit \(cup.creatorCredit) in caption", systemImage: "person.badge.plus") {
                        draft.socialCaption = [draft.socialCaption, credit].filter { !$0.isEmpty }.joined(separator: "\n")
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
        } else if draft.isHomeLibraryPost == true, let approval = draft.approvedRecipe {
            Divider()
            Label("Recipe · \(approval.audience.rawValue)", systemImage: "book")
            Button("Keep recipe private") { draft.approvedRecipe = nil }
        }
    }

    private func preview(_ content: HomeRecipeContent, audience choice: VisitVisibility) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Share this recipe?").mugshotDisplay(size: 30)
                    Text(choice == .everyone
                         ? "Anyone can save and adapt these directions. Copies may remain if you change your mind."
                         : "Friends can open these directions and save a link. Copies they make outside Mugshot may remain.")
                    VStack(alignment: .leading, spacing: 12) {
                        Text(content.name).mugshotDisplay(size: 24)
                        if !content.creatorCredit.isEmpty { Text("From \(content.creatorCredit)") }
                        if content.servings != 1 { Text("Servings · \(HomeRecipeContent.number(content.servings))") }
                        ForEach(content.ingredients) { row in
                            HStack {
                                Text(row.name)
                                Spacer()
                                if let amount = row.amount { Text("\(HomeRecipeContent.number(amount)) \(row.unit)") }
                            }
                        }
                        ForEach(Array(content.steps.enumerated()), id: \.element.id) { i, step in
                            Text("\(i + 1). \(step.instruction)")
                        }
                    }.padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 20))
                    Label("Equipment, linked recipes and private notes stay out.", systemImage: "lock.fill")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                    if let problem { Text(problem).foregroundStyle(Color.roastBrown) }
                }.frame(maxWidth: 620, alignment: .leading).padding(20)
            }
            .background(Color.creamWhite.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                Button(checking ? "Checking permissions…" : "Share recipe with \(choice.rawValue)") {
                    approve(content, for: choice)
                }
                .buttonStyle(PrimaryButtonStyle()).disabled(checking).padding()
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { audience = nil } } }
        }.interactiveDismissDisabled(checking)
    }

    private func approve(_ content: HomeRecipeContent, for choice: VisitVisibility) {
        guard !checking, draft.recipeCup?.directionsForPost == content else { return }
        checking = true
        problem = nil
        Task { @MainActor in
            defer { checking = false }
            do {
                let grant = try store.approveDirections(for: draft, audience: choice)
                await store.synchronize()
                guard audience == choice, store.scope == .user(grant.owner), draft.id == grant.draftID,
                      draft.visibility == grant.postAudience, draft.recipeCup?.directionsForPost == content else { return }
                let client = try SupabaseClientProvider.shared.client()
                let projection = try await VisitService(client: client)
                    .fetchRecipeProjection(recipeVersionId: grant.edition.versionID)
                guard projection?.owner?.id == grant.owner, projection?.recipeVersionID == grant.edition.versionID,
                      projection?.visibilityValue == "private",
                      audience == choice, store.scope == .user(grant.owner), draft.id == grant.draftID,
                      draft.visibility == grant.postAudience, draft.recipeCup?.directionsForPost == content else {
                    throw HomeRecipeWorkspaceError.unavailableReference
                }
                draft.approvedRecipe = grant
                audience = nil
            } catch {
                problem = "Couldn’t verify this recipe. Try again when online or keep it private."
            }
        }
    }
}
