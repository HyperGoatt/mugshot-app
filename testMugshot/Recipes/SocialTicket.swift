#if DEBUG
import Foundation

/// One post with independent decisions. Only confirmed IDs can pass a direct
/// save. A delayed instruction is private, bounded to this source and optional
/// per item. Only a committed record ID counts as a completed save.
struct SocialTicket: Identifiable, Codable, Equatable, Sendable {
    enum Action: String, Codable { case selection, whenReady, linkOnly, review }
    enum PreviewStatus: String, Codable { case found, noDetails, unavailable }
    struct CafeSource: Codable, Equatable, Sendable {
        let placeID: String
        let tip: String
    }

    /// The extension cannot open the app's library. Retain only the labels
    /// needed to identify a prior save, never a second editable recipe.
    struct SavedItem: Identifiable, Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case cafe, drink, component }
        let id: UUID
        let kind: Kind
        let name: String
        let parts: [String]
    }

    let id: UUID
    let owner: String
    private(set) var source: String
    let created: Date
    var revision = 0
    var findings: SocialFindings
    var excluded: Set<UUID> = []
    var reviewed: Set<UUID> = []
    private(set) var action: Action?
    private(set) var confirmed: Set<UUID> = []
    private(set) var completed: [UUID: UUID] = [:]
    private var savedItemLabels: [SavedItem]?
    var savedItems: [SavedItem] { savedItemLabels ?? [] }
    private(set) var cafeSources: [CafeSource] = []
    var needsLookup = false
    var media: SocialMediaKind?
    private var checkCaptionOnOpen: Bool?
    /// Only a deferred share can resume a public video check on this pairing.
    var sharedReadSession: UUID?
    /// Only the originating action can opt a pending request into a direct check.
    var readOnDevice: Bool?
    private(set) var previewStatus: PreviewStatus?
    var requestAnalysis: Bool?
    var analysisUnavailable: Bool?

    static var analysisPilot: Bool {
        #if MUGSHOT_SOCIAL_READ_PILOT
        true
        #else
        false
        #endif
    }

    var mayRequestAnalysis: Bool {
        media == .movie && owner.hasPrefix("user.") && UUID(uuidString: String(owner.dropFirst(5))) != nil
    }
    var needsSync: Set<String> = []
    var unavailable = false
    var reviewStarted: Date?
    var expires: Date { (reviewStarted ?? created).addingTimeInterval(7 * 86_400) }

    init(owner: String, source: String, findings: SocialFindings, id: UUID = UUID(), created: Date = Date()) {
        self.id = id
        self.owner = owner
        self.source = SocialPostLink(source)?.url.absoluteString ?? ""
        self.created = created
        self.findings = findings
    }

    var platform: String { SocialPostLink(source)?.platform.rawValue ?? "Shared media" }
    var creator: String? {
        if let credit = findings.credit, credit.valid(for: source) { return credit.handle }
        return SocialPostLink(source)?.url.pathComponents.first { $0.hasPrefix("@") }
    }

    var postKeys: Set<String> {
        guard let link = SocialPostLink(source) else { return [] }
        var keys = Set([link.identity])
        if let credit = findings.credit, credit.valid(for: source),
           let target = SocialPostLink(credit.canonical) { keys.insert(target.identity) }
        return keys
    }

    func matchesPost(_ other: String) -> Bool {
        guard let identity = SocialPostLink(other)?.identity else { return false }
        return postKeys.contains(identity)
    }

    /// A richer share can arrive under the expanded URL. Preserve the original
    /// bookmark and its verified redirect so either address reopens one receipt.
    mutating func inheritBookmark(_ previous: SocialTicket?) {
        guard revision == 0, action != .linkOnly, sharedReadSession == nil, readOnDevice == nil, let previous, previous.owner == owner,
              previous.action == .linkOnly, !previous.postKeys.isDisjoint(with: postKeys),
              let credit = previous.findings.credit, credit.valid(for: previous.source),
              findings.recipes.allSatisfy({ $0.source == source }) else { return }
        source = previous.source
        findings.credit = credit
        for index in findings.recipes.indices {
            findings.recipes[index].source = source
            findings.recipes[index].creator = credit.handle
        }
    }

    var pendingIDs: Set<UUID> {
        Set(findings.recipes.map(\.id) + findings.cafes.map(\.id)).subtracting(excluded).subtracting(completed.keys)
    }
    var isFinished: Bool { !completed.isEmpty && pendingIDs.isEmpty && media == nil }
    var title: String {
        if SocialDeviceReader.enabled && isNarratedCafeReview { return "Check cafe location" }
        if let first = findings.recipes.first?.reviewTitle ?? findings.cafes.first?.name {
            let more = findings.recipes.count + findings.cafes.count - 1
            return more > 0 ? "\(first) + \(more) more" : first
        }
        if waitingForConnection { return platform + " · Waiting for connection" }
        if media != nil { return platform + " · Reading" }
        if unavailable { return "Couldn’t read this video" }
        if source.isEmpty && !isFinished { return "No clear match" }
        return platform + " · " + (isFinished ? "Saved" : "Link")
    }

    var reviewHeading: String {
        if let taggedCafe { return taggedCafe.name }
        let drinks = findings.recipes.count
        let cafes = findings.cafes.count
        if cafes == 0 {
            if drinks == 1 { return findings.recipes[0].drink.name }
            return "\(drinks) recipes to make"
        }
        if drinks == 0 { return cafes == 1 ? "A cafe to try" : "\(cafes) cafes to try" }
        if drinks == 1 && cafes == 1 { return "A drink and a place to try" }
        let recipes = drinks == 1 ? "1 recipe" : "\(drinks) recipes"
        let places = cafes == 1 ? "1 cafe" : "\(cafes) cafes"
        return recipes + " and " + places
    }

    var selectedIDs: Set<UUID> {
        let places = findings.cafes.filter { $0.chosen != nil }.map(\.id)
        let drinks = findings.recipes.filter { $0.canSave && ($0.isCompleteForSocialSave || reviewed.contains($0.id)) }.map(\.id)
        return Set(places + drinks).intersection(pendingIDs)
    }

    var taggedCafe: SocialCafe? {
        guard findings.recipes.isEmpty, findings.cafes.count == 1, let cafe = findings.cafes.first,
              cafe.tag != nil, SocialPostLink(source).map(SocialPublicPost.supports) == true,
              findings.credit?.valid(for: source) == true else { return nil }
        return cafe
    }

    var taggedPlaceToConfirm: SocialMapPlace? {
        guard media == nil, completed.isEmpty, let cafe = taggedCafe,
              pendingIDs.contains(cafe.id) else { return nil }
        return cafe.taggedMatch
    }

    mutating func confirmTaggedPlace(_ displayed: SocialMapPlace) {
        guard taggedPlaceToConfirm == displayed else { return }
        findings.cafes[0].choose(displayed)
        confirm(.selection)
    }

    // A prior reader could store an entire spoken sentence as a place.
    // Only an untouched, unresolved review can be offered for a fresh read.
    private var isNarratedCafeReview: Bool {
        revision > 0 && (action == .review || action == .whenReady) && media == nil &&
            completed.isEmpty && reviewed.isEmpty && excluded.isEmpty && confirmed.isEmpty &&
            findings.incomplete && findings.recipes.isEmpty && !findings.cafes.isEmpty &&
            SocialPostLink(source).map(SocialPublicPost.supports) == true && findings.credit?.valid(for: source) == true &&
            findings.cafes.allSatisfy {
                $0.tag == nil && !$0.confirmedManually && $0.selectedID == nil &&
                $0.choices.isEmpty && $0.tip.isEmpty && SocialReader.isCafeCommentary($0.name)
            }
    }

    var cafeRetry: SocialTicket? {
        guard isNarratedCafeReview else { return nil }
        var copy = self
        copy.confirm(.linkOnly)
        copy.findings.credit = findings.credit
        return copy
    }

    func refreshedCafeReview(_ result: SocialFindings) -> SocialTicket? {
        guard isNarratedCafeReview, result.credit == findings.credit,
              result.credit?.valid(for: source) == true else { return nil }
        var copy = self
        copy.findings = result
        guard copy.taggedCafe != nil else { return nil }
        copy.needsLookup = true
        copy.confirm(.review)
        return copy
    }

    /// This button confirms only the draft currently displayed. Uncertain
    /// inputs never become eligible for automatic saving through this path.
    var draftForConfirmation: RecipeImport? {
        guard findings.draftSource != nil, !findings.incomplete, media == nil, findings.cafes.isEmpty,
              findings.recipes.count == 1, let draft = findings.recipes.first, pendingIDs.contains(draft.id),
              draft.canSave, draft.drink.hasMethod, draft.warnings.count == 1,
              !reviewed.contains(draft.id) else { return nil }
        return draft
    }

    mutating func confirmDraft(_ id: UUID) {
        guard draftForConfirmation?.id == id else { return }
        reviewed.insert(id)
        confirm(.selection)
    }

    /// The sender supplied a single, measured recipe in a collapsed caption.
    /// Its review action is explicit. It never qualifies for unattended saving.
    var captionForConfirmation: RecipeImport? {
        guard media == nil, !findings.incomplete, findings.cafes.isEmpty,
              findings.recipes.count == 1, let recipe = findings.recipes.first,
              findings.captionRecipe == recipe.id, recipe.warnings.count == 1,
              recipe.hasMeasuredParts, !reviewed.contains(recipe.id), pendingIDs.contains(recipe.id)
        else { return nil }
        return recipe
    }

    var canCheckLink: Bool {
        !source.isEmpty && media == nil && findings.isEmpty && completed.isEmpty &&
            (action == nil || action == .linkOnly)
    }

    /// An early tap confirms the amounts on screen. Keep that exact draft
    /// across app launches. Only an untouched caption can take a later step.
    var checkingConfirmedRecipe: Bool {
        guard checkCaptionOnOpen == true, action == .selection, media == nil,
              findings.credit?.valid(for: source) == true, completed.isEmpty,
              findings.cafes.isEmpty, findings.recipes.count == 1,
              let recipe = findings.recipes.first else { return false }
        return findings.captionRecipe == recipe.id && confirmed == [recipe.id] && reviewed.contains(recipe.id)
    }

    mutating func confirmCaption(_ id: UUID, checking initial: RecipeImport?) {
        guard let current = captionForConfirmation, current.id == id else { return }
        reviewed.insert(id)
        confirm(.selection)
        if initial == current, findings.credit?.valid(for: source) == true {
            checkCaptionOnOpen = true
        }
    }

    /// A failed check can still file the version the person approved. A
    /// conflict needs another look. Never substitute a re-parsed recipe.
    mutating func finishConfirmedVideo(_ reading: SocialPostReader.Reading?) {
        guard checkingConfirmedRecipe, let approved = findings.recipes.first else { return }
        checkCaptionOnOpen = nil
        sharedReadSession = nil
        readOnDevice = nil
        guard let reading, reading.stage == .video || reading.stage == .frames,
              reading.findings.credit == findings.credit else { return }
        let result = reading.findings
        guard !result.incomplete, result.cafes.isEmpty, result.recipes.count == 1,
              let checked = result.recipes.first, checked.source == source,
              result.captionRecipe == checked.id, approved.matchesVideo(checked) else {
            findings.captionRecipe = nil
            reviewed.remove(approved.id)
            findings.recipes[0].warn("Check the recipe against the video before saving.")
            confirm(.review)
            return
        }
        if checked.drink.steps.count == approved.drink.steps.count + 1, let extra = checked.drink.steps.last {
            findings.recipes[0].drink.steps.append(extra)
        }
    }

    /// A correction is a preview. The original stays on disk until the person
    /// confirms the replacement. A late result must not change an edit.
    mutating func previewCorrection(_ next: RecipeImport, replacing prior: RecipeImport) {
        guard action == .review, media == nil, completed.isEmpty, reviewed.isEmpty,
              findings.cafes.isEmpty, findings.recipes == [prior], prior.source == source,
              next.source == source, next.creator == prior.creator, next.hasMeasuredParts else { return }
        var repaired = prior
        repaired.drink.items = next.drink.items
        repaired.drink.steps = next.drink.steps
        repaired.drink.name = next.drink.name
        repaired.warnings = next.warnings
        findings.recipes = [repaired]
        findings.incomplete = false
        findings.captionRecipe = repaired.id
    }

    mutating func requestPreview() {
        guard canCheckLink else { return }
        previewStatus = nil
        media = .preview
        confirm(.whenReady)
    }

    /// Only a user-requested direct read gets one more foreground attempt.
    /// A blocked post, an invalid response or a second outage keeps just the link.
    var waitingForConnection: Bool {
        media == .preview && readOnDevice == true && previewStatus == .unavailable
    }

    mutating func interruptRead(_ error: Error) {
        guard media == .preview, readOnDevice == true, action == .whenReady else { return }
        guard !waitingForConnection, let error = error as? URLError,
              [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
               .cannotFindHost, .dnsLookupFailed, .dataNotAllowed].contains(error.code) else {
            finishPreview(nil)
            return
        }
        previewStatus = .unavailable
    }

    mutating func finishPost(_ result: SocialFindings) {
        guard media == .preview, action == .whenReady, !result.isEmpty,
              result.credit?.valid(for: source) == true,
              result.recipes.allSatisfy({ $0.source == source }) else { return }
        media = nil
        sharedReadSession = nil
        readOnDevice = nil
        previewStatus = nil
        findings = result
        needsLookup = !result.cafes.isEmpty
    }

    /// The first pass is already visible. Fold in warnings without replacing
    /// field bindings or touching a personal edit or a confirmed location.
    mutating func checkVideo(_ checked: SocialPostReader.Reading, against first: SocialTicket) {
        let result = checked.findings
        guard id == first.id, owner == first.owner, source == first.source,
              revision == 0, action == nil, checked.stage != .caption,
              result.credit == first.findings.credit, result.credit?.valid(for: source) == true,
              result.recipes.allSatisfy({ $0.source == source }) else { return }
        findings.incomplete = findings.incomplete || result.incomplete || checked.stage == .partial
        for index in findings.recipes.indices {
            let recipe = findings.recipes[index]
            guard let next = result.recipes.first(where: { $0.drink.name == recipe.drink.name }),
                  !reviewed.contains(recipe.id), first.findings.recipes.contains(recipe) else { continue }
            for warning in next.warnings { findings.recipes[index].warn(warning) }
            if recipe.matchesVideo(next), next.drink.steps.count == recipe.drink.steps.count + 1,
               let last = next.drink.steps.last {
                findings.recipes[index].drink.steps.append(last)
            }
            if result.captionRecipe != next.id { findings.captionRecipe = nil }
        }
        for recipe in result.recipes where !first.findings.recipes.contains(where: { $0.drink.name == recipe.drink.name }) {
            guard findings.recipes.count < 8 else { findings.incomplete = true; break }
            findings.recipes.append(recipe)
        }
        for place in result.cafes where !first.findings.cafes.contains(where: {
            $0.name == place.name && $0.city == place.city && $0.area == place.area
        }) {
            guard findings.cafes.count < 24 else { findings.incomplete = true; break }
            findings.cafes.append(place)
            needsLookup = true
        }
    }

    mutating func finishPreview(_ result: SocialFindings?) {
        guard media == .preview, action == .whenReady else { return }
        media = nil
        sharedReadSession = nil
        readOnDevice = nil
        let credit = result?.credit ?? findings.credit
        guard var result, !result.isEmpty else {
            confirm(.linkOnly)
            if let credit, credit.valid(for: source) { findings.credit = credit }
            previewStatus = result == nil ? .unavailable : .noDetails
            return
        }
        // A preview can stand for only part of a post. A cover is never
        // enough to confirm a recipe or choose a branch without review.
        result.incomplete = true
        result.credit = credit?.valid(for: source) == true ? credit : nil
        for index in result.recipes.indices {
            if let handle = result.credit?.handle { result.recipes[index].creator = handle }
            result.recipes[index].warn("Check the recipe against the original post.")
        }
        findings = result
        previewStatus = .found
        needsLookup = !result.cafes.isEmpty
    }

    mutating func confirm(_ decision: Action) {
        switch decision {
        case .selection:
            guard !selectedIDs.isEmpty else { return }
            confirmed = selectedIDs
        case .whenReady, .review:
            guard media != nil || !pendingIDs.isEmpty else { return }
            // A place explicitly chosen while other branches are still being
            // checked must not turn back into a question after leaving.
            let choices = Set(findings.cafes.filter(\.confirmedManually).map(\.id)).union(reviewed)
            confirmed = decision == .whenReady ? selectedIDs.intersection(choices) : []
        case .linkOnly:
            guard !source.isEmpty, completed.isEmpty else { return }
            findings = .init()
            media = nil
            requestAnalysis = nil
            needsLookup = false
            confirmed = []
        }
        checkCaptionOnOpen = nil
        sharedReadSession = nil
        readOnDevice = nil
        action = decision
        findings.recipes.removeAll { excluded.contains($0.id) }
        if let id = findings.captionRecipe, !findings.recipes.contains(where: { $0.id == id }) {
            findings.captionRecipe = nil
        }
        findings.cafes.removeAll { excluded.contains($0.id) }
    }

    func readyIDs(automatic: Bool) -> Set<UUID> {
        guard !checkingConfirmedRecipe else { return [] }
        switch action {
        case .selection:
            return confirmed.intersection(selectedIDs)
        case .whenReady where automatic && !findings.incomplete && media == nil:
            let places = findings.cafes.filter { $0.chosen != nil && !$0.confirmedManually }.map(\.id)
            let drinks = findings.recipes.filter(\.isCompleteForSocialSave).map(\.id)
            return Set(places + drinks).union(confirmed.intersection(selectedIDs)).intersection(pendingIDs)
        default: return []
        }
    }

    mutating func complete(_ item: UUID, record: UUID, savedName: String? = nil, savedParts: [String]? = nil) {
        guard pendingIDs.contains(item) else { return }
        if let recipe = findings.recipes.first(where: { $0.id == item }) {
            remember(record, kind: recipe.asComponent ? .component : .drink,
                     name: savedName ?? recipe.drink.name, parts: savedParts ?? recipe.selected.map(\.name))
        }
        if let cafe = findings.cafes.first(where: { $0.id == item }), let place = cafe.chosen {
            remember(record, kind: .cafe, name: place.name, parts: [])
            if !cafeSources.contains(where: { $0.placeID == place.id }) {
                cafeSources.append(.init(placeID: place.id, tip: cafe.tip))
            }
            if owner != "guest" { needsSync.insert(place.id) }
        }
        completed[item] = record
        if findings.captionRecipe == item { findings.captionRecipe = nil }
        confirmed.remove(item)
        findings.recipes.removeAll { $0.id == item }
        findings.cafes.removeAll { $0.id == item }
        reviewed.remove(item)
    }

    private mutating func remember(_ record: UUID, kind: SavedItem.Kind, name: String, parts: [String]) {
        guard !savedItems.contains(where: { $0.id == record }) else { return }
        let label = SavedItem(id: record, kind: kind, name: String(name.prefix(120)),
                              parts: parts.prefix(8).map { String($0.prefix(120)) })
        savedItemLabels = savedItems + [label]
    }

    mutating func clearUnfinished() {
        checkCaptionOnOpen = nil
        sharedReadSession = nil
        readOnDevice = nil
        findings = .init(credit: findings.credit)
        media = nil
        requestAnalysis = nil
        needsLookup = false
        unavailable = false
        confirmed = []
        reviewed = []
        excluded = []
    }

    mutating func minimize() {
        for index in findings.recipes.indices {
            findings.recipes[index].sourceText = ""
            findings.recipes[index].pendingText = nil
        }
    }

    var valid: Bool {
        guard action != nil, source.isEmpty || SocialPostLink(source)?.url.absoluteString == source,
              sharedReadSession == nil || media == .preview || checkingConfirmedRecipe,
              readOnDevice == nil || (readOnDevice == true && sharedReadSession == nil &&
                  (media == .preview || checkingConfirmedRecipe) &&
                  SocialPostLink(source).map(SocialPublicPost.supports) == true),
              findings.credit?.valid(for: source) != false,
              checkCaptionOnOpen != true || checkingConfirmedRecipe,
              requestAnalysis != true || (mayRequestAnalysis && action == .whenReady),
              action != .linkOnly || (!source.isEmpty && media == nil && findings.isEmpty),
              media != .preview || (!source.isEmpty && action == .whenReady && findings.isEmpty && completed.isEmpty),
              findings.recipes.count <= 8, findings.cafes.count <= 24,
              findings.recipes.allSatisfy({ $0.source == source && $0.pendingText == nil && $0.sourceText.isEmpty }),
              findings.cafes.allSatisfy({ $0.choices.count <= 12 && $0.choices.allSatisfy(\.valid) })
        else { return false }
        let all = findings.recipes.map(\.id) + findings.cafes.map(\.id)
        let records = Set(savedItems.map(\.id))
        guard records.count == savedItems.count, records.isSubset(of: completed.values),
              savedItems.allSatisfy({ $0.name.count <= 120 && $0.parts.count <= 8 && $0.parts.allSatisfy { $0.count <= 120 } })
        else { return false }
        return Set(all).count == all.count && confirmed.isSubset(of: pendingIDs) &&
            Set(all).isDisjoint(with: completed.keys)
    }
}

private extension RecipeImport {
    /// IDs change when a post is parsed again. Compare the actual written
    /// method and measurements, including any batches, in their original order.
    func matchesVideo(_ other: RecipeImport) -> Bool {
        func sameParts(_ left: RecipePart, _ right: RecipePart) -> Bool {
            left.name == right.name && left.items.count == right.items.count &&
                zip(left.items, right.items).allSatisfy { a, b in
                    a.name == b.name && a.amount == b.amount && a.unit == b.unit
                }
        }
        return asComponent == other.asComponent && sameParts(drink, other.drink) &&
            other.drink.steps.starts(with: drink.steps) &&
            (other.drink.steps.count == drink.steps.count ||
                (asComponent && components.isEmpty && other.drink.steps.count == drink.steps.count + 1)) &&
            components.count == other.components.count &&
            zip(components, other.components).allSatisfy { a, b in sameParts(a, b) && a.steps == b.steps }
    }
}

enum SocialMediaKind: String, Codable, Sendable {
    case movie, preview
}
#endif
