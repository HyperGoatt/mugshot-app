import SwiftUI

/// Sharing starts from a saved attempt, not from its private reflection form.
/// The same visible values below are the only values handed to publication.
struct HomeAttemptPostSurface: View {
    @Binding var draft: SipDraft
    let photoImages: [UIImage]
    let isSaving: Bool
    let isRecoveryLocked: Bool
    let statusMessage: String?
    let onPublish: () -> Void
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared
    @State private var selection: HomeLinkedRecipeSheet?

    var body: some View {
        Form {
            Section {
                Label("Your journal entry is saved privately", systemImage: "checkmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
                Text(draft.drinkName).font(.title2).fontDesign(.serif)
                if draft.overallScore > 0 { Text("\(HomeRecipeContent.number(draft.overallScore)) / 5") }
                if photoImages.isEmpty {
                    Image(systemName: "mug").font(.largeTitle).foregroundStyle(Color.mugshotSage)
                        .accessibilityLabel("No photo")
                }
                ForEach(photoImages.indices, id: \.self) { index in
                    Image(uiImage: photoImages[index]).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
                TextField("Caption", text: $draft.socialCaption, axis: .vertical)
                    .lineLimit(3...8)
                Picker("Who can see this?", selection: $draft.visibility) {
                    Text("Friends").tag(VisitVisibility.friends)
                    Text("Everyone").tag(VisitVisibility.everyone)
                }
            }
            .disabled(isRecoveryLocked)
            Section("Post preview") {
                Text(draft.drinkName).font(.headline)
                if !draft.socialCaption.isEmpty { Text(draft.socialCaption) }
                Text(draft.visibility == .everyone ? "Everyone" : "Friends").font(.caption)
                Text("Private notes and next-time notes stay in your journal.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Recipe attachments") {
                ForEach(store.workspace.recipes.filter { !$0.isArchived }) { recipe in
                    if let current = recipe.current {
                        Menu(current.content.name) {
                            ForEach(recipe.versions.reversed()) { version in
                                Button("Version \(version.number)") {
                                    selection = HomeLinkedRecipeSheet(reference: HomeRecipeReference(recipeID: recipe.id, versionID: version.id))
                                }
                            }
                        }
                    }
                }
                ForEach(draft.launchContext.homeRecipeAttachments ?? []) { attachment in
                    HStack {
                        Text(store.workspace.recipes.flatMap(\.versions).first { $0.id == attachment.versionID }?.content.name ?? "Recipe")
                        Spacer()
                        Button("Remove") { draft.launchContext.homeRecipeAttachments?.removeAll { $0.id == attachment.id } }
                    }
                }
                Text("Only selected versions are attached. Linked recipes stay independently private.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(isRecoveryLocked)
            if let statusMessage { Text(statusMessage).font(.callout) }
            if let error = SipCaptionPolicy.validationError(for: draft.socialCaption) {
                Text(error.localizedDescription).foregroundStyle(.red)
            }
            Section {
                Button(isSaving ? "Posting…" : isRecoveryLocked ? "Retry post" : "Post", action: onPublish)
                    .buttonStyle(.borderedProminent).tint(.mugshotSage)
                    .disabled(isSaving || SipCaptionPolicy.validationError(for: draft.socialCaption) != nil)
            }
        }
        .navigationTitle("Share your make").navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden).background(Color.creamWhite)
        .onChange(of: draft.visibility) { _, _ in draft.launchContext.homeRecipeAttachments = [] }
        .sheet(item: $selection) { selected in
            HomeRecipeSharingConsent(reference: selected.reference, audience: draft.visibility, ownerID: draft.ownerUserID) { attachment in
                var attachments = draft.launchContext.homeRecipeAttachments ?? []
                attachments.removeAll { $0.id == attachment.id }
                attachments.append(attachment)
                draft.launchContext.homeRecipeAttachments = attachments
                selection = nil
            }
        }
    }
}

struct HomeRecipeSharingConsent: View {
    let reference: HomeRecipeReference
    let audience: VisitVisibility
    let ownerID: UUID?
    let onConfirm: (HomeRecipePostAttachment) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var projection: RemoteVisitRecipeProjection?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if let projection {
                    HomeRecipeSharingTerms(projection: projection, audience: audience) {
                        onConfirm(HomeRecipePostAttachment(versionID: reference.versionID,
                            audience: audience.supabaseValue, acknowledgesSharing: true))
                    }
                } else if let error {
                    Label(error, systemImage: "lock.fill")
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ProgressView("Checking recipe permissions…")
                }
            }
                .homeRecipePage()
                .navigationTitle("Share instructions?")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { MugshotToolbarAction(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                .task {
                    guard let ownerID else { error = "Sign in before attaching recipe instructions."; return }
                    let store = HomeRecipeWorkspaceStore.shared
                    guard store.scope == .user(ownerID) else { return }
                    await store.synchronize()
                    do {
                        let client = try SupabaseClientProvider.shared.client()
                        let value = try await VisitService(client: client).fetchRecipeProjection(recipeVersionId: reference.versionID)
                        guard store.scope == .user(ownerID) else { return }
                        guard let value, value.owner?.id == ownerID else { throw HomeRecipeWorkspaceError.unavailableReference }
                        projection = value
                    } catch { self.error = "Recipe permissions could not be checked. Your private entry is safe. Try again when online." }
                }
        }
    }
}

struct HomeRecipeSharingTerms: View {
    let projection: RemoteVisitRecipeProjection
    let audience: VisitVisibility
    let confirm: () -> Void

    private var mayAttach: Bool {
        audience != .everyone || ["original", "adapted"].contains(projection.sourceKindValue)
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Version \(projection.versionNumber)")
                    .font(.subheadline.weight(.medium)).foregroundStyle(Color.mugshotSageText)
                Text(projection.recipeName).mugshotDisplay(size: 26)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            HomeRecipeValue("Current audience", value: projection.visibilityValue.capitalized)
            HomeRecipeValue("After posting", value: projection.visibilityValue == "everyone" ? "Everyone (unchanged)" : audience.rawValue)
                .font(.body.weight(.semibold))
        }
        Section {
            Label("This covers one version. Linked instructions stay separate.",
                  systemImage: "link")
            if mayAttach && audience == .everyone {
                Label("Anyone can save and adapt it. Copies may remain after you change visibility.",
                      systemImage: "person.2")
            }
            if mayAttach {
                VStack(alignment: .leading, spacing: DesignSystem.Space.sm) {
                    Text("Access changes only after publishing.")
                        .font(.subheadline)
                        .foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Confirm and attach", action: confirm)
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(.vertical, 4)
            } else {
                Label("This source cannot share instructions with Everyone. Choose Friends or leave it unattached.",
                      systemImage: "lock.fill")
                    .foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Recipe instructions")
        }
    }
}
