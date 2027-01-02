import SwiftUI

struct RecipeContinueRow: View {
    let name: String
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "play.fill").foregroundStyle(Color.mugshotSageText)
                VStack(alignment: .leading, spacing: 3) {
                    Text(name.isEmpty ? "Resume your sip" : "Resume \(name)").font(.headline)
                    Text(hint).font(.footnote).foregroundStyle(Color.roastBrown)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Color.mugshotSageText)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.mugshotMint.opacity(0.23), in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.mugshotMint))
        }.buttonStyle(.plain).accessibilityIdentifier("recipes.resume")
    }
}

struct RecipeShelfRow: View {
    let title: String
    var subtitle = ""
    var icon: String?
    var image: HomeRecipeRecord?
    var accessory = "chevron.right"
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let image {
                    RecipeArtwork(store: store, id: image.id, name: image.displayName, ratio: 1, radius: 12)
                        .frame(width: 56, height: 56)
                } else if let icon {
                    Image(systemName: icon).frame(width: 24).foregroundStyle(Color.mugshotSageText)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold))
                    if !subtitle.isEmpty { Text(subtitle).font(.footnote).foregroundStyle(Color.roastBrown) }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: accessory).foregroundStyle(Color.mugshotSageText)
                    .font(.subheadline.weight(.semibold)).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading).padding(.horizontal, 14).padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

/// The Saved and Home screens deliberately use the same rows. Only the order
/// of the fast path and the most recent import depends on how someone arrived.
struct RecipeFrontView: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let owner: LocalAccountScope
    let fromAdd: Bool
    var quickName = ""
    let route: (RecipeShelfRoute) -> Void
    let explore: (RecipeBrowseRoute) -> Void
    let onUse: (RecipeUse) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var inbox = RecipeInboxCoordinator.shared
    @State private var problem: String?

    var body: some View {
        let front = RecipeFrontPage(store.workspace, fromAdd: fromAdd)
        VStack(alignment: .leading, spacing: 16) {
            if fromAdd {
                Button(action: logWithoutRecipe) {
                    HStack(spacing: 10) {
                        Image(systemName: "camera").font(.title3)
                        Text("Log a drink I made")
                        Spacer(minLength: 4)
                        Image(systemName: "arrow.right")
                    }.padding(.horizontal, 20)
                }
                .buttonStyle(RecipeMintButton(height: 59))
                .accessibilityIdentifier("logASipV3.home.quick")
                usual
            }
            if let latest = front.latest { latestSave(latest) }
            if let next = front.planned {
                VStack(alignment: .leading, spacing: 8) {
                    heading("Next up", action: "Change", destination: .chooseNext)
                    nextCard(next)
                }
            } else if front.canChoose {
                RecipeShelfRow(title: "Choose my next drink", subtitle: "Keep one recipe handy in Add",
                               icon: "bookmark", store: store) { explore(.chooseNext) }
                    .sipReviewCard(radius: 18).accessibilityIdentifier("recipes.chooseNext")
            }
            if !front.recent.isEmpty {
                recentlySaved(front.recent, title: front.latest == nil ? "Recently saved" : "More recipes")
            }
            if !fromAdd { usual }
            if front.recent.isEmpty && front.planned == nil && (store.workspace.savedReferences ?? []).isEmpty {
                empty
            } else {
                destinations
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(Color.roastBrown) }
            if fromAdd { homeImports }
        }
    }

    private func logWithoutRecipe() {
        guard store.scope == owner else { return }
        onUse(.init(content: .namedCup(quickName), action: .quick))
    }

    private func open(_ recipe: HomeRecipeRecord) {
        guard store.scope == owner, let ref = recipe.reference else { return }
        route(.detail(ref))
    }

    private func heading(_ title: String, action: String, destination: RecipeBrowseRoute) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return layout {
            Text(title).mugshotDisplay(size: 25).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button { explore(destination) } label: {
                HStack(spacing: 4) {
                    Text(action)
                    Image(systemName: "chevron.right").font(.caption.bold())
                }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }.foregroundStyle(Color.mugshotSageText)
        }
    }

    private func latestSave(_ item: HomeRecipeRecord) -> some View {
        Button { open(item) } label: {
            HStack(spacing: 12) {
                RecipeArtwork(store: store, id: item.id, name: item.displayName, ratio: 0.93, radius: 12)
                    .frame(width: 50, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Latest save · \(item.current?.content.shelfCredit ?? "")")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                    Text(item.displayName).font(.body.weight(.semibold))
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Color.mugshotSageText)
            }.padding(.bottom, 10).overlay(alignment: .bottom) { Divider() }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("recipes.latest")
    }

    @ViewBuilder private var usual: some View {
        if let previous = store.workspace.usualCup {
            Button {
                guard store.scope == owner, let existing = store.workspace.usualCup else { return }
                var use = RecipeUse.repeatSip(existing, in: store.workspace)
                use.action = .capture
                onUse(use)
            } label: {
                HStack(spacing: 12) {
                    RecipeArtwork(store: store, id: previous.recipe?.recipeID, name: previous.name,
                                  personalPhoto: previous.coverPhoto ?? previous.photoNames.first, ratio: 1, radius: 12)
                        .frame(width: 57, height: 57)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(previous.name).font(.body.weight(.semibold))
                        Text(store.workspace.library.pin == nil ? "Log this again" : "Log my usual").font(.footnote).foregroundStyle(Color.roastBrown)
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").foregroundStyle(Color.mugshotSageText)
                }.padding(.horizontal, 14).padding(.vertical, 11).contentShape(Rectangle())
            }
            .buttonStyle(.plain).sipReviewCard(radius: 18)
            .accessibilityIdentifier(fromAdd ? "home.again.0" : "recipes.usual")
        }
    }

    private func nextCard(_ recipe: HomeRecipeRecord) -> some View {
        let last = store.workspace.cups(for: recipe.id).first
        let suggested = last?.suggestedCup
        let content = last?.preparation ?? recipe.current?.content
        let steps = content?.visibleSteps.isEmpty == false
        let suggestion = suggested == nil ? nil : last?.suggestionLabel
        let actionTitle = suggestion ?? (steps ? (last == nil ? "Make this" : "Make again") : "Log this sip")
        return VStack(spacing: 0) {
            Button { open(recipe) } label: {
                RecipeArtwork(store: store, id: recipe.id, name: recipe.displayName,
                              ratio: fromAdd ? 1.88 : 1.34, radius: 0)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Open \(recipe.displayName)")
            .overlay(alignment: .topTrailing) {
                Button {
                    do { try store.setNextUp(nil, owner: owner) }
                    catch { problem = error.localizedDescription }
                } label: {
                    Image(systemName: "xmark").font(.body.weight(.medium)).frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel("Remove from Next up")
                    .accessibilityIdentifier("recipes.clearNext").padding(12)
            }
            VStack(alignment: .leading, spacing: 6) {
                Button { open(recipe) } label: {
                    HStack {
                        Text(recipe.displayName).mugshotDisplay(size: 26).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(Color.mugshotSageText)
                    }.frame(minHeight: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("recipes.planned")
                nextContext(last, suggested: suggested, recipe: recipe)
                Button {
                    guard store.scope == owner, let current = recipe.current else { return }
                    let repeatCup = last.map { store.workspace.repeatDrink($0) }
                    let chosen = suggestion == nil ? nil : suggested
                    let cup = chosen.map { store.workspace.setup(for: $0) } ?? repeatCup?.preparation ?? store.workspace.setup(for: current.content)
                    onUse(.init(content: cup, reference: repeatCup?.recipe ?? recipe.reference,
                                action: cup.visibleSteps.isEmpty ? .capture : .make, reminder: recipe.nextTimeNote))
                } label: {
                    HStack {
                        Text(actionTitle)
                        Image(systemName: "arrow.right")
                    }
                }.buttonStyle(RecipeMintButton()).padding(.top, 7).accessibilityIdentifier("recipes.nextStart")
            }.padding(15).padding(.top, -5)
        }.clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous)).sipReviewCard(radius: 21)
    }

    private func nextContext(_ last: HomeAttemptRecord?, suggested: HomeRecipeContent?, recipe: HomeRecipeRecord) -> some View {
        let change = last?.preparation.flatMap { original in suggested?.changedPortions(from: original).first }
        let was = last?.preparation?.ingredients.first { $0.id == change?.id }
        let note = (last?.nextTimeNote ?? "").recipeTrim
        let caption = was.map { "Last time · \($0.recipeAmount) \($0.name)" } ??
            (!note.isEmpty ? note : (recipe.current?.content.shelfCaption ?? ""))
        return HStack(alignment: .firstTextBaseline) {
            Text(caption).foregroundStyle(Color.roastBrown)
            Spacer(minLength: 4)
            if let score = last?.resolvedRating {
                Label(score.formatted(.number.precision(.fractionLength(1))), systemImage: "star")
                    .fontWeight(.semibold).foregroundStyle(Color.roastBrown)
            }
        }.font(.subheadline)
    }

    private func recentlySaved(_ recipes: [HomeRecipeRecord], title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(title, action: "All recipes", destination: .all)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(recipes) { recipe in
                        Button { open(recipe) } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                RecipeArtwork(store: store, id: recipe.id, name: recipe.displayName, ratio: 0.85, radius: 16)
                                Text(recipe.displayName).font(.subheadline.weight(.semibold))
                                    .multilineTextAlignment(.leading).lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.frame(width: typeSize.isAccessibilitySize ? 220 : 134, alignment: .leading)
                        }.buttonStyle(.plain).accessibilityIdentifier("recipes.tile.\(recipe.id)")
                    }
                }.scrollTargetLayout()
            }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
        }
    }

    private var destinations: some View {
        VStack(spacing: 0) {
            RecipeShelfRow(title: "All recipes", icon: "book", store: store) { explore(.all) }
                .accessibilityIdentifier(fromAdd ? "home.recipes" : "recipes.all")
            Divider().padding(.leading, 48)
            RecipeShelfRow(title: "What can I make?", subtitle: "Choose ingredients for this search",
                           icon: "leaf", store: store) { route(.ingredients) }
                .accessibilityIdentifier("recipes.ingredients")
            Divider().padding(.leading, 48)
            RecipeShelfRow(title: "My collections", icon: "folder", store: store) { explore(.collections) }
                .accessibilityIdentifier("recipes.collections")
        }.sipReviewCard(radius: 18)
    }

    private var empty: some View {
        VStack(spacing: 12) {
            Image("MugsyPoseGuide").resizable().scaledToFit().frame(height: 135).accessibilityHidden(true)
            Text("What will you make first?").mugshotDisplay(size: 25)
            Text("Recipes you save from friends, Instagram or TikTok will appear here.").foregroundStyle(Color.roastBrown)
            if !fromAdd {
                Button("Write a recipe", systemImage: "plus") { route(.create(component: false)) }
                    .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("recipes.write")
                Button("Log a sip without a recipe", action: logWithoutRecipe).frame(minHeight: 44)
            }
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
    }

    private var homeImports: some View {
        let pending = inbox.pending.filter { $0.owner == owner.defaultsComponent }.count
        return HStack {
            Button("Imports", systemImage: "link") { explore(.imports) }
            Spacer()
            if pending > 0 { Button("To review · \(pending)", systemImage: "pencil") { explore(.pending) } }
        }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
    }
}

struct RecipeMintButton: ButtonStyle {
    var height: CGFloat = 51
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).foregroundStyle(Color.espressoBrown)
            .padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: height)
            .background(Color.mugshotMint, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
