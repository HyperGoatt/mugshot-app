import SwiftUI

/// Journal and the private completion screen read the same immutable cup.
/// A recipe edited since this date cannot replace the recorded preparation.
struct RecipeMemoryView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let id: UUID
    var justSaved = false
    var saveError: String?
    let onClose: () -> Void
    let onCompose: (SipDraft) -> Void
    @State private var images: [UIImage] = []
    @State private var problem: String?
    @State private var sharing = false
    @State private var cover = false
    @State private var history = false
    @State private var recipe = false
    @Environment(\.dynamicTypeSize) private var textSize

    private var entry: HomeAttemptRecord? {
        guard store.scope == owner else { return nil }
        return store.workspace.attempts.first { $0.id == id && $0.savedAt != nil }
    }

    var body: some View {
        Group {
            if let item = entry {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            if justSaved {
                                Image(MugsyCatalogPose.journalKeeper.assetName).resizable().scaledToFit()
                                    .frame(width: 44, height: 44)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(justSaved ? "Saved privately" : "Your sip").mugshotDisplay(size: 27)
                                Text("Home · \(item.createdAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.footnote).foregroundStyle(Color.roastBrown)
                            }
                            Spacer()
                            Button("Done", action: onClose).frame(minHeight: 44)
                        }
                        if let message = problem ?? saveError ?? store.errorMessage {
                            Label(message, systemImage: "exclamationmark.triangle").font(.callout)
                        }
                        if !images.isEmpty {
                            TabView {
                                ForEach(images.indices, id: \.self) { i in
                                    Image(uiImage: images[i]).resizable().scaledToFill()
                                        .accessibilityLabel("Photo \(i + 1) of \(images.count)")
                                }
                            }
                            .tabViewStyle(.page(indexDisplayMode: images.count > 1 ? .always : .never))
                            .aspectRatio(1.1, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                        }
                        HStack(alignment: .firstTextBaseline) {
                            Text(item.name).mugshotDisplay(size: 29).fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Text(item.cupRating).font(.headline).foregroundStyle(Color.mugshotSageText)
                        }
                        if let caption = item.caption { Text(caption) }
                        if !images.isEmpty {
                            Button("Share collage", systemImage: "square.and.arrow.up") { sharing = true }
                                .frame(minHeight: 44)
                        }
                        actions(item)
                        reflection(item)
                    }
                    .frame(maxWidth: 620, alignment: .leading).frame(maxWidth: .infinity).padding(18)
                }
                .sipCollageShare(isPresented: $sharing, summary: summary(item), receiptVisibility: .private, context: .home)
                .task(id: item.photoNames) {
                    let cover = item.coverPhoto ?? item.photoNames.first
                    let names = item.photoNames.sorted { $0 == cover && $1 != cover }
                    let files = names.filter { name in
                        (try? HomeRecipeMediaService.path(owner: owner.userID ?? UUID(), name: name)) != nil
                    }.map { store.directory(owner).appendingPathComponent($0) }
                    let loaded = await Task.detached(priority: .userInitiated) {
                        files.compactMap { UIImage(contentsOfFile: $0.path) }
                    }.value
                    if !Task.isCancelled, store.scope == owner { images = loaded }
                }
            } else {
                Button("Back to Journal", action: onClose)
            }
        }
        .background(Color.creamWhite.ignoresSafeArea())
        .foregroundStyle(Color.espressoBrown)
        .tint(Color.mugshotSageText)
        .onChange(of: store.scope) { _, scope in
            if scope != owner { images = []; onClose() }
        }
    }

    @ViewBuilder private func actions(_ item: HomeAttemptRecord) -> some View {
        if let ref = item.recipe, let record = store.workspace.record(ref.recipeID), record.isPostEdition != true {
            VStack(spacing: 6) {
                Button { recipe = true } label: {
                    HStack {
                        RecipeArtwork(store: store, id: record.id, name: record.displayName, ratio: 1, radius: 12)
                            .frame(width: 58, height: 58)
                        VStack(alignment: .leading) {
                            Text("Recipe").font(.footnote).foregroundStyle(Color.roastBrown)
                            Text(record.displayName).font(.headline)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                if !images.isEmpty {
                    Button("Use my photo as cover", systemImage: "photo") { cover = true }.frame(minHeight: 44)
                }
                Button("Compare cups", systemImage: "clock") { history = true }.frame(minHeight: 44)
            }.padding().sipFlowCard()
            .sheet(isPresented: $cover) {
                PrivateCoverPicker(store: store, recipeID: record.id, suggestedPhoto: item.coverPhoto ?? item.photoNames.first)
            }
            .sheet(isPresented: $history) {
                RecipeCupHistory(store: store, recipeID: record.id) { use in
                    history = false
                    compose(use)
                }
            }
            .fullScreenCover(isPresented: $recipe) {
                RecipeLibraryView(owner: owner, origin: "Your sip", initialRoute: .detail(ref), onClose: { recipe = false },
                                  onCompose: { value in recipe = false; onCompose(value) }) { use in
                    recipe = false
                    compose(use)
                }
            }
        } else if item.recipe == nil {
            Button("Save as recipe", systemImage: "book") {
                do {
                    _ = try store.saveDrink(from: id, owner: owner)
                    Task { await store.synchronize() }
                } catch { problem = error.localizedDescription }
            }.buttonStyle(RecipeActionStyle())
        }
        if !item.nextTimeNote.isEmpty {
            Label("Next time · \(item.nextTimeNote)", systemImage: "lock.fill")
                .font(.callout).foregroundStyle(Color.roastBrown)
        }
        Button("Make this cup again") {
            var use = RecipeUse.repeatSip(item, in: store.workspace)
            use.action = use.content.visibleSteps.isEmpty ? .capture : .make
            compose(use)
        }.buttonStyle(RecipeActionStyle(primary: true))
        RecipePinControl(store: store, attempt: item)
        RecipeDefaultRetry(store: store, attempt: item)
        if let post = item.publicationDraftID, item.publicationStatus != .published {
            Button("Open post draft", systemImage: "square.and.pencil") {
                guard store.scope == owner, let saved = SipDraftStore.shared.load(id: post, in: owner),
                      saved.draft.launchContext.homeAttemptID == id else {
                    problem = "This draft is unavailable. Your sip is safe in Journal."
                    return
                }
                onCompose(saved.draft)
            }.frame(minHeight: 44)
        }
    }

    @ViewBuilder private func reflection(_ item: HomeAttemptRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Your journal", systemImage: "lock.fill").font(.headline)
            if !item.privateNote.isEmpty { Text(item.privateNote) }
            if let again = item.makeAgain { HomeRecipeValue("Make again", value: again.title) }
            ForEach(item.ratingCriteria.indices, id: \.self) { i in
                let criterion = item.ratingCriteria[i]
                HomeRecipeValue(criterion.name, value: HomeRecipeContent.number(criterion.score))
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding().sipFlowCard()
        if let cup = item.preparation ?? item.targets {
            Text("This cup").mugshotDisplay(size: 23)
            ForEach(cup.ingredients) { row in
                HomeRecipeValue(row.name, value: row.recipeAmount)
                if let ref = row.recipe, let selected = item.componentBatches?[ref.recipeID],
                   let batch = store.workspace.batches(for: ref.recipeID).first(where: { $0.id == selected }) {
                    Label("Batch · \(batch.createdAt.formatted(date: .abbreviated, time: .omitted)) · \(batch.yield)",
                          systemImage: "drop").font(.subheadline)
                    if !batch.note.isEmpty { Text(batch.note).font(.callout) }
                }
            }
            RecipePreparationSummary(cup: item.recipeCandidate)
        }
    }

    private func compose(_ use: RecipeUse) {
        guard store.scope == owner else { return }
        onCompose(use.draft(ownerID: owner.userID))
    }

    private func summary(_ item: HomeAttemptRecord) -> LogASipV3PassportSummary {
        .init(visitID: item.id, visibility: .private, isOwner: true, isRemote: false, displayName: "You",
              drinkName: item.name, contextName: "Home", createdAt: item.createdAt, sipScore: item.resolvedRating ?? 0,
              contextScore: nil, mugshotScore: item.resolvedRating ?? 0, identityTitle: "", identityDetail: "",
              memoryCount: 1, criteria: [], evidence: [], publicCaption: nil, photoImages: images, coverImage: images.first)
    }
}
