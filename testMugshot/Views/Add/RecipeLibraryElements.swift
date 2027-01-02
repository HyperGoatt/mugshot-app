import SwiftUI

struct RecipeUse {
    enum Action { case setup, make, capture, quick }
    var content: HomeRecipeContent
    var reference: HomeRecipeReference?
    var action: Action
    var reminder = ""
    var startStep = 0
    var componentBatches: [UUID: UUID]?

    func draft(ownerID: UUID?, id: UUID = UUID()) -> SipDraft {
        var launch = SipComposerLaunchContext(source: .brewAgain)
        launch.sourceRecipeIdentityID = reference?.recipeID
        launch.homeRecipeVersionID = reference?.versionID
        let phase: HomeWorkbenchPhase = switch action {
        case .setup: .workbench
        case .make: .brew
        case .capture: .capture
        case .quick: .quickCapture
        }
        var value = SipDraft(id: id, ownerUserID: ownerID, launchContext: launch, context: .home,
                             locationName: "Home", drinkType: content.method.drinkType,
                             drinkName: content.name, visibility: .private, brewMethod: content.methodDisplayName,
                             homeWorkbenchPhase: phase)
        value.recipeCup = content
        value.homeSipPath = action == .quick ? .quick : .guided
        value.v3Step = .setup
        value.rawNoteVisibility = .private
        value.repeatReminder = reminder
        value.recipeGuideStep = action == .make ? startStep : nil
        value.componentBatches = componentBatches
        return value
    }
}

extension SipDraft {
    /// Back and a new selection are still the same unfinished sip. Keep the
    /// person's work, but resolve the recipe, method and privacy afresh.
    func selectingForCurrentSip(_ use: RecipeUse?) -> Self {
        let choice = use?.draft(ownerID: ownerUserID, id: id) ??
            Self(id: id, ownerUserID: ownerUserID, context: .home, locationName: "Home", visibility: .private)
        guard launchContext.homeAttemptID == nil, context == .home || context == .recipe else { return choice }
        var next = self
        next.context = .home
        next.cafe = nil
        next.locationName = "Home"
        next.launchContext = choice.launchContext
        next.drinkName = choice.drinkName
        next.drinkType = choice.drinkType
        next.customDrinkType = choice.customDrinkType
        next.brewMethod = choice.brewMethod
        next.brewDetails = .empty
        next.equipment = ""
        next.homeCoffeeBagID = nil
        next.homeComparisonSource = nil
        next.homeAttemptActuals = HomeAttemptActuals()
        next.recipePublication = .privateOriginal
        next.recipeCup = choice.recipeCup
        next.approvedRecipe = nil
        next.isHomeLibraryPost = nil
        next.repeatReminder = choice.repeatReminder
        next.recipeGuideStep = choice.recipeGuideStep
        next.recipeGuideStarted = nil
        next.recipeGuideDuration = nil
        next.componentBatches = choice.componentBatches
        next.keepRecipeChanges = nil
        next.homeSipPath = choice.homeSipPath
        next.homeWorkbenchPhase = choice.homeWorkbenchPhase
        next.v3Step = .setup
        next.visibility = .private
        next.restrictHomeAudience()
        return next
    }
}

enum RecipeShelfRoute: Hashable {
    case detail(HomeRecipeReference, serving: String? = nil)
    case ingredients
    case ingredient(String)
    case review
    case create(component: Bool, using: HomeRecipeReference? = nil)
}

struct RecipeGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var textSize
    @ViewBuilder let content: Content
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top),
                                count: textSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 20) {
            content
        }
    }
}

struct RecipeArtwork: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let id: UUID?
    let name: String
    var personalPhoto: String?
    var ratio: CGFloat = 1.18
    var radius: CGFloat = 17
    @State private var cached: Loaded?

    private struct Loaded {
        var key: String
        var image: UIImage
    }

    private var photo: String? { personalPhoto ?? id.flatMap { store.workspace.library.covers[$0.uuidString]?.current } }
    private var pose: String {
        let key = name.ingredientKey
        if key.contains("matcha") { return "MugsyPoseMatcha" }
        if key.contains("foam") || key.contains("cream") { return "MugsyPoseTasting" }
        if key.contains("syrup") { return "MugsyPoseGuide" }
        if key.contains("espresso") { return "MugsyPoseBeans" }
        if key.contains("brew") || key.contains("coffee") { return "MugsyPosePourOver" }
        return "MugsyPoseCozy"
    }

    var body: some View {
        let file = photo
        let key = store.scope.defaultsComponent + (file ?? "")
        Color.sandBeige
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let id, personalPhoto == nil {
                    PrivateCoverFace(store: store, target: .recipe(id), hasPhoto: file != nil) {
                        sourcePhoto(key)
                    } empty: {
                        Image(pose).resizable().scaledToFit()
                    }
                } else {
                    sourcePhoto(key)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .accessibilityHidden(true)
            .task(id: key + (store.isSyncing ? ".sync" : "")) {
                guard let file, cached?.key != key, URL(fileURLWithPath: file).lastPathComponent == file else { return }
                let path = store.directory(store.scope).appendingPathComponent(file)
                let result = await Task.detached(priority: .utility) {
                    guard let data = try? Data(contentsOf: path, options: .mappedIfSafe) else { return nil as CGImage? }
                    return try? RecipeSourceLoader.thumbnail(data, size: 860)
                }.value
                guard !Task.isCancelled, let result else { return }
                cached = Loaded(key: key, image: UIImage(cgImage: result))
            }
    }
    @ViewBuilder private func sourcePhoto(_ key: String) -> some View {
        if let cached, cached.key == key {
            // Keep the top of the drink in a wide crop without changing
            // the grid's size while the private photo is being read.
            GeometryReader { frame in
                let top = ratio >= 1.64 && cached.image.size.width >= cached.image.size.height * 0.85
                Image(uiImage: cached.image).resizable().scaledToFill()
                    .frame(width: frame.size.width, height: frame.size.height, alignment: top ? .top : .center)
            }
        } else {
            Image(pose).resizable().scaledToFit()
        }
    }
}

struct RecipeTile: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let id: UUID?
    let name: String
    var caption = ""
    var highlighted = false
    var photo: String?
    var ratio: CGFloat = 1.16
    var selected: Bool?
    var navigates = false
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RecipeArtwork(store: store, id: id, name: name, personalPhoto: photo, ratio: ratio)
                .overlay(alignment: .topTrailing) {
                    if let selected {
                        Image(systemName: selected ? "checkmark.circle.fill" : "plus.circle.fill")
                            .font(.title2).symbolRenderingMode(.palette)
                            .foregroundStyle(selected ? Color.foamWhite : Color.espressoBrown,
                                             selected ? Color.mugshotSageText : Color.foamWhite)
                            .padding(9)
                    }
                }
            Text(name).font(.headline).foregroundStyle(Color.espressoBrown)
                .lineLimit(navigates && !typeSize.isAccessibilitySize ? 2...4 : 1...12)
                .fixedSize(horizontal: false, vertical: true)
            if !caption.isEmpty || navigates {
                HStack {
                    Text(caption).font(.subheadline.weight(highlighted ? .semibold : .regular))
                    if navigates {
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                    }
                }.foregroundStyle(highlighted ? Color.mugshotSageText : Color.roastBrown)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

struct RecipeSearchField: View {
    @Binding var text: String
    let prompt: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text(prompt).foregroundStyle(Color.roastBrown.opacity(0.82))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityHidden(true).allowsHitTesting(false)
                }
                TextField("", text: $text)
                    .frame(minHeight: 44)
                    .accessibilityLabel(prompt).submitLabel(.search)
                    .accessibilityIdentifier("recipes.search")
            }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").frame(minWidth: 44, minHeight: 44) }
                    .accessibilityLabel("Clear")
            }
        }
        .font(.body).foregroundStyle(Color.roastBrown).padding(.horizontal, 12).frame(minHeight: 48)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.mugshotLine))
    }
}

extension HomeRecipeIngredient {
    var recipeAmount: String {
        RecipePortion(name: name, amount: amount, unit: unit).quantity
    }
}

struct KeepRecipePortionsChoice: View {
    @Binding var draft: SipDraft
    @ObservedObject private var store = HomeRecipeWorkspaceStore.shared

    var body: some View {
        if let cup = draft.recipeCup, let id = draft.launchContext.sourceRecipeIdentityID,
           let version = store.workspace.record(id)?.current, version.id == draft.launchContext.homeRecipeVersionID {
            let changed = cup.changedPortions(from: version.content)
            if let first = changed.first {
                let title = changed.count == 1
                    ? "Use \(first.recipeAmount) in this drink next time"
                    : "Use these amounts in this drink next time"
                Toggle(isOn: Binding(get: { draft.keepRecipeChanges == true }, set: { draft.keepRecipeChanges = $0 })) {
                    Text(title).font(.headline)
                    Text(changed.map { "\($0.name) · \($0.recipeAmount)" }.joined(separator: "\n"))
                        .font(.subheadline).foregroundStyle(Color.roastBrown)
                }.tint(Color.mugshotSageText).accessibilityIdentifier("recipe.keepPortions")
            }
        }
    }
}

struct RecipeDefaultRetry: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let attempt: HomeAttemptRecord
    @State private var problem: String?
    var body: some View {
        if store.workspace.library.pendingDefaults.contains(attempt.id) {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(attempt.name) is in your Journal. Your recipe hasn’t changed yet.").font(.callout)
                if let problem { Text(problem).font(.subheadline).foregroundStyle(Color.roastBrown) }
                Button("Retry recipe change") {
                    do {
                        try store.keepPortions(from: attempt.id)
                        Task { await store.synchronize() }
                    } catch { problem = error.localizedDescription }
                }.buttonStyle(RecipeActionStyle())
                Button("Keep this cup only") {
                    do {
                        try store.forgetPortions(from: attempt.id)
                        Task { await store.synchronize() }
                    } catch { problem = error.localizedDescription }
                }.frame(minHeight: 44)
            }.padding().background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}

struct RecipePinControl: View {
    @ObservedObject var store: HomeRecipeWorkspaceStore
    let attempt: HomeAttemptRecord
    @State private var problem: String?
    private var pinned: Bool {
        let pin = store.workspace.library.pin
        return pin?.attempt == attempt.id
    }
    var body: some View {
        Button {
            do {
                guard store.workspace.attempts.contains(where: { $0.id == attempt.id }) else { return }
                try store.setHomePin(attempt: attempt.id)
                Task { await store.synchronize() }
            } catch { problem = error.localizedDescription }
        } label: {
            Label(pinned ? "Remove as my usual" : "Keep as my usual", systemImage: pinned ? "pin.slash" : "pin")
                .frame(minHeight: 44).font(.body.weight(.medium))
        }.accessibilityIdentifier("recipe.pin")
        if let problem { Text(problem).font(.footnote) }
    }
}
