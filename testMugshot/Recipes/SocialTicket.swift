#if DEBUG
import Foundation

/// One post with independent decisions. Only confirmed IDs can pass a direct
/// save. A delayed instruction is private, bounded to this source and optional
/// per item. Only a committed record ID counts as a completed save.
struct SocialTicket: Identifiable, Codable, Equatable, Sendable {
    enum Action: String, Codable { case selection, whenReady, linkOnly, review }
    enum PreviewStatus: String, Codable { case found, noDetails, unavailable }
    /// A deferred URL read cannot recover the sender's thumbnail or text.
    /// Keep only an explicit negative verdict, scoped to this check.
    private enum SenderVeto: String, Codable {
        case recipes, cafes, both
    }
    private var senderVeto: SenderVeto?
    private var senderTitles: SocialReader.Rejections.TitleChecks?
    var senderRejections: SocialReader.Rejections {
        .init(recipes: senderVeto == .recipes || senderVeto == .both,
              cafes: senderVeto == .cafes || senderVeto == .both, titleChecks: senderTitles ?? [:])
    }
    mutating func clearSenderChecks() {
        senderVeto = nil
        senderTitles = nil
    }
    private var validSenderChecks: Bool {
        // Bound repeated aliases as well as the usual single sender.
        // An oversized merge fails before an earlier check can be lost.
        if let senderTitles {
            guard !senderTitles.isEmpty, senderTitles.count <= 32,
                  senderTitles.values.reduce(0, { $0 + $1.count }) <= 192,
                  senderTitles.values.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.count == 32 } }) else { return false }
        }
        return (senderVeto == nil && senderTitles == nil) ||
            (media == .preview && readOnDevice == true && permitsReadResult(self))
    }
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
    var assistVersion: UUID?
    var assistState: SocialAssistState.Job?
    var importEvidence: SocialImportEvidence?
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
        guard revision == 0, action != .linkOnly, let previous, previous.owner == owner,
              sharedReadSession == nil || source == previous.source,
              previous.action == .linkOnly, !previous.postKeys.isDisjoint(with: postKeys),
              let credit = previous.findings.credit, credit.valid(for: previous.source),
              findings.credit == nil || findings.credit == credit,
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

    /// Reconcile only independent, unedited rows from this post. A listing
    /// remains an offer until Save. Do not merge a chain by business name.
    mutating func combineCafeMatches() {
        guard media == nil, confirmed.isEmpty, findings.cafes.count > 1 else { return }
        var cafes = findings.cafes
        let names = Dictionary(grouping: cafes.indices, by: { cafes[$0].name.placeWords })
        guard names.count < cafes.count else { return }
        var removed = Set<UUID>()
        // Visit weaker rows first, preserving the structured tag when both
        // rows already resolve to the same Apple listing.
        let indices = cafes.indices.reversed()
        let order = indices.filter { cafes[$0].tag == nil } + indices.filter { cafes[$0].tag != nil }
        for i in order where !excluded.contains(cafes[i].id) && !removed.contains(cafes[i].id) {
            let row = cafes[i]
            guard !row.confirmedManually, row.selectedID == nil,
                  let group = names[row.name.placeWords], group.count > 1 else { continue }
            let eligible = group.filter { j in
                let other = cafes[j]
                guard j != i, !excluded.contains(other.id), !removed.contains(other.id),
                      !other.confirmedManually, other.choices.count == 1,
                      let listing = other.addressForConfirmation else { return false }
                return row.duplicates(other, at: listing)
            }
            guard let target = eligible.first, let listing = cafes[target].addressForConfirmation,
                  eligible.allSatisfy({ j in
                      guard let match = cafes[j].addressForConfirmation else { return false }
                      return listing.id == match.id && listing.address.placeWords == match.address.placeWords
                  }) else { continue }
            if cafes[target].tip.isEmpty { cafes[target].tip = row.tip }
            removed.insert(row.id)
        }
        if !removed.isEmpty { findings.cafes = cafes.filter { !removed.contains($0.id) } }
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

    /// A complete ingredient list can come from a partially checked post.
    /// Ask for a choice without changing the recipe itself. An explicit
    /// selection already committed before a retry remains authoritative.
    func requiresRecipeReview(_ recipe: RecipeImport) -> Bool {
        !recipe.isCompleteForSocialSave ||
            (findings.incomplete && !(action == .selection && confirmed.contains(recipe.id)))
    }

    var selectedIDs: Set<UUID> {
        let places = findings.cafes.filter { $0.chosen != nil }.map(\.id)
        let drinks = findings.recipes.filter { $0.canSave && (reviewed.contains($0.id) || !requiresRecipeReview($0)) }.map(\.id)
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
    /// A standalone photo sequence already asks about omitted quantities.
    var draftForConfirmation: RecipeImport? {
        guard let origin = findings.draftSource, findings.awaitingMedia != true,
              !findings.incomplete, media == nil, findings.cafes.isEmpty,
              findings.recipes.count == 1, let draft = findings.recipes.first, pendingIDs.contains(draft.id),
              draft.warnings.count == 1, draft.hasMeasuredParts,
              (origin == .photos && draft.components.isEmpty) || draft.hasResolvedPortions,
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
              recipe.hasMeasuredParts, recipe.hasResolvedPortions,
              !reviewed.contains(recipe.id), pendingIDs.contains(recipe.id)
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
        guard let reading, reading.stage != .caption,
              reading.findings.credit == findings.credit else { return }
        let result = reading.findings
        guard !reading.rejected.affects(approved),
              !result.incomplete, result.cafes.isEmpty, result.recipes.count == 1,
              let checked = result.recipes.first, checked.source == source,
              result.captionRecipe == checked.id, checked.warnings.allSatisfy(approved.warnings.contains),
              approved.matchesVideo(checked) else {
            findings.captionRecipe = nil
            reviewed.remove(approved.id)
            reading.rejected.unlinkWithdrawnParts(in: &findings)
            findings.recipes[0].warn("Check the recipe against the video before saving.")
            confirm(.review)
            return
        }
        if (reading.stage == .video || reading.stage == .frames),
           checked.drink.steps.count == approved.drink.steps.count + 1, let extra = checked.drink.steps.last {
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

    var checkedPartOfLink: Bool {
        action == .linkOnly && previewStatus == .noDetails && findings.incomplete
    }

    /// Keep only the outcome of an empty check. No cover, caption or
    /// unprocessed words are needed to explain a partial read in Saved.
    mutating func keepCheckedLink(incomplete: Bool) {
        guard canCheckLink else { return }
        confirm(.linkOnly)
        findings.incomplete = incomplete
        previewStatus = .noDetails
    }

    mutating func requestPreview() {
        guard canCheckLink else { return }
        if checkedPartOfLink { findings.incomplete = false }
        previewStatus = nil
        media = .preview
        confirm(.whenReady)
    }

    /// Called on the original share and again on its first visible rows.
    /// Never apply a fresh share's restrictions to an edited review.
    mutating func retainSenderChecks(_ rejected: SocialReader.Rejections, incomplete: Bool) {
        guard action == nil || action == .linkOnly || (media == .preview && readOnDevice == true) else { return }
        if action == .linkOnly && previewStatus == .noDetails {
            // A new share may carry a fresh warning of its own.
            findings.incomplete = false
            previewStatus = nil
        }
        let all = senderRejections.including(rejected)
        let recipes = all.recipes
        let cafes = all.cafes
        senderVeto = recipes ? (cafes ? .both : .recipes) : (cafes ? .cafes : nil)
        senderTitles = all.pendingTitles(for: id)
        applyChecks(all)
        if cafes || (all.hasTitles && findings.cafes.isEmpty) { needsLookup = false }
        findings.incomplete = findings.incomplete || incomplete
    }

    /// Retries must keep the original constraints, and even a late writer
    /// cannot restore vetoed rows when the request leaves the queue.
    func permitsReadResult(_ next: SocialTicket) -> Bool {
        guard media == .preview, readOnDevice == true else { return true }
        let blocked = senderRejections
        let pending = next.media == .preview
        if blocked.hasTitles {
            guard !next.findings.cafes.contains(where: { blocked.excludes($0.name) }),
                  !next.findings.recipes.contains(where: blocked.affects),
                  !pending || blocked.titleChecks.allSatisfy({ request, checks in
                      checks.isSubset(of: next.senderTitles?[request] ?? [])
                  }) else { return false }
        }
        return (!findings.incomplete || next.findings.incomplete || next.action == .linkOnly) &&
            (!blocked.recipes || (next.findings.recipes.isEmpty && (!pending || next.senderRejections.recipes))) &&
            (!blocked.cafes || (next.findings.cafes.isEmpty && (!pending || next.senderRejections.cafes)))
    }

    /// A fast caption can start a Maps search while the movie is still
    /// being read. A pristine device share should finish that same read.
    /// Keep only the ordinary minimized drafts as a fallback, never the
    /// provider caption, transcript or images. An explicit choice wins.
    mutating func saveWhenReady(continuing first: SocialTicket?) {
        if canContinueReading(first) {
            needsLookup = false
            media = .preview
            confirm(.whenReady)
            readOnDevice = true
        } else {
            // A branch choice or exclusion cannot approve another row's
            // provisional measurements. Keep explicit confirmations only.
            for index in findings.recipes.indices where !reviewed.contains(findings.recipes[index].id) {
                findings.recipes[index].warn("Check the amounts and steps against the original post.")
            }
            for index in findings.cafes.indices where !findings.cafes[index].confirmedManually {
                findings.cafes[index].requiresLocationConfirmation = true
                findings.cafes[index].selectedID = nil
            }
            // There is no deferred movie job in this branch. Only the
            // explicit choices survived above. Do not leave them waiting
            // for a completion that can never arrive.
            if media == nil { findings.awaitingMedia = nil }
            confirm(.whenReady)
        }
    }

    func canContinueReading(_ first: SocialTicket?) -> Bool {
        guard let first, revision == 0, action == nil, media == nil, sharedReadSession == nil, readOnDevice == nil,
              canContinueCaption, first.findings.cafes.count == findings.cafes.count else { return false }
        // Ignore only automatic Maps results, while comparing all edits,
        // ownership and item IDs.
        var original = self
        original.needsLookup = first.needsLookup
        for index in findings.cafes.indices {
            original.findings.cafes[index].choices = first.findings.cafes[index].choices
            original.findings.cafes[index].selectedID = first.findings.cafes[index].selectedID
            original.findings.cafes[index].differentDistrict = first.findings.cafes[index].differentDistrict
            original.findings.cafes[index].directoryChecked = first.findings.cafes[index].directoryChecked
        }
        return original == first
    }

    private var canContinueCaption: Bool {
        (!findings.cafes.isEmpty || (!findings.recipes.isEmpty && findings.recipes.allSatisfy(\.hasMeasuredParts))) &&
            findings.credit?.valid(for: source) == true &&
            SocialPostLink(source).map(SocialPublicPost.supports) == true &&
            completed.isEmpty && reviewed.isEmpty && excluded.isEmpty && confirmed.isEmpty &&
            !findings.cafes.contains(where: \.confirmedManually)
    }

    private mutating func keepEarlyReview() {
        media = nil
        previewStatus = nil
        findings.awaitingMedia = nil
        findings.incomplete = true
        needsLookup = findings.cafes.contains(where: \.awaitsLookup)
        confirm(.review)
    }

    /// No task remains to finish this caption. Keep the visible rows and
    /// the person's choices, but never treat the missing check as approval.
    mutating func finalReadUnavailable() {
        guard action == nil, media == nil else { return }
        findings.awaitingMedia = nil
        findings.incomplete = true
    }

    /// Only a user-requested direct read gets one more foreground attempt.
    /// After a second outage, keep earlier findings for review if available.
    var waitingForConnection: Bool {
        media == .preview && readOnDevice == true && previewStatus == .unavailable
    }

    // A verified page can outlive a failed media transfer. Carry only its
    // stable identity and the retry classification. Never keep the media
    // URL, the original network error or the unprocessed page.
    private struct VerifiedInterruption: Error {
        enum Cause: Sendable { case connection, providerPause, other }
        let owner: String
        let source: String
        let id: UUID
        let revision: Int
        let credit: SocialPreviewCredit
        let cause: Cause
    }

    static func isReadCancellation(_ error: Error) -> Bool {
        if let failure = error as? VerifiedInterruption { return failure.cause == .providerPause }
        if case RecipeImportError.changedAccount = error { return true }
        return error is CancellationError || (error as? URLError)?.code == .cancelled
    }

    static func isConnectionFailure(_ error: Error) -> Bool {
        if let failure = error as? VerifiedInterruption { return failure.cause == .connection }
        guard let error = error as? URLError else { return false }
        return [URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost,
                .cannotFindHost, .dnsLookupFailed, .dataNotAllowed].contains(error.code)
    }

    func failedMedia(_ error: Error, verified credit: SocialPreviewCredit) -> Error {
        guard !Self.isReadCancellation(error),
              findings.credit == nil, credit.valid(for: source) else { return error }
        return VerifiedInterruption(owner: owner, source: source, id: id, revision: revision,
                                    credit: credit, cause: Self.isConnectionFailure(error) ? .connection : .other)
    }

    /// Only a live queued read can bind a previously unverified link.
    /// A provider pause neither consumes a network retry nor finishes it.
    func providerPause(_ error: Error, verified credit: SocialPreviewCredit) -> Error? {
        guard !Task.isCancelled, error is CancellationError || (error as? URLError)?.code == .cancelled,
              revision > 0, media == .preview, readOnDevice == true, action == .whenReady,
              findings.credit == nil, credit.valid(for: source) else { return nil }
        return VerifiedInterruption(owner: owner, source: source, id: id, revision: revision,
                                    credit: credit, cause: .providerPause)
    }

    mutating func retainPausedIdentity(from error: Error) -> Bool {
        guard !Task.isCancelled, let failure = error as? VerifiedInterruption, failure.cause == .providerPause,
              findings.credit == nil else { return false }
        return retainVerifiedIdentity(from: failure)
    }

    @discardableResult
    mutating func retainVerifiedIdentity(from error: Error) -> Bool {
        guard let failure = error as? VerifiedInterruption else { return true }
        guard owner == failure.owner, id == failure.id, revision == failure.revision, source == failure.source,
              canCheckLink || (media == .preview && readOnDevice == true && action == .whenReady),
              findings.credit == nil || findings.credit == failure.credit else { return false }
        findings.credit = failure.credit
        return true
    }

    mutating func interruptRead(_ error: Error) {
        guard media == .preview, readOnDevice == true, action == .whenReady, !Self.isReadCancellation(error),
              retainVerifiedIdentity(from: error) else { return }
        guard !waitingForConnection, Self.isConnectionFailure(error) else {
            if findings.isEmpty { finishPreview(nil) }
            else { keepEarlyReview() }
            return
        }
        previewStatus = .unavailable
    }

    private func earlierCard(in final: SocialFindings) -> [RecipePortion]? {
        guard findings.awaitingMedia == true, !findings.incomplete, !final.incomplete,
              findings.draftSource == .narration, final.draftSource == .narration,
              findings.recipes.count == 1, final.recipes.count == 1 else { return nil }
        return final.earlierCardItems
    }

    /// Any confirmed or reviewed selection belongs to the earlier
    /// version of the recipe. A withdrawn batch changes that version.
    private mutating func applyChecks(_ decision: SocialReader.Rejections) {
        let changed = Set(findings.recipes.filter(decision.affects).map(\.id))
        reviewed.subtract(changed)
        confirmed.subtract(changed)
        excluded.subtract(changed.filter { id in
            findings.recipes.contains { $0.id == id && decision.excludesDrink($0.drink.name) }
        })
        decision.apply(to: &findings)
    }

    mutating func finishPost(_ result: SocialFindings, rejected: SocialReader.Rejections = .init()) {
        guard media == .preview, action == .whenReady else { return }
        guard result.credit?.valid(for: source) == true,
              result.recipes.allSatisfy({ $0.source == source }),
              findings.credit == nil || result.credit == findings.credit else {
            if findings.isEmpty { finishPreview(nil) }
            else { keepEarlyReview() }
            return
        }
        var result = result
        let sender = senderRejections
        clearSenderChecks()
        let checks = sender.including(rejected)
        applyChecks(checks)
        checks.apply(to: &result)
        guard !result.isEmpty else {
            finishPreview(result)
            return
        }
        // A URL re-read cannot recover a host-only clue. Retain missing
        // rows for review, keeping a single copy of each rediscovered item.
        result.incomplete = result.incomplete || findings.incomplete
        for place in findings.cafes {
            let branches = result.cafes.indices.filter { result.cafes[$0].refines(place) }
            if !branches.isEmpty {
                for index in branches {
                    result.cafes[index].requiresLocationConfirmation = true
                    result.cafes[index].selectedID = nil
                }
                if branches.count == 1, let index = branches.first, result.cafes[index].tip.isEmpty {
                    result.cafes[index].tip = place.tip
                }
                continue
            }
            if let index = result.cafes.firstIndex(where: { $0.sameLocation(as: place) || place.refines($0) }) {
                // A reread may have less information than the share. Keep
                // the original tag or tip, and the stricter of the two
                // location checks, just as in the open sheet.
                var merged = place
                merged.reconcile(with: result.cafes[index], disputed: rejected.conflictingLocation && result.cafes.count == 1)
                result.cafes[index] = merged
            } else {
                result.incomplete = true
                if result.cafes.count < 24 { result.cafes.append(place) }
            }
        }
        reconcilePreparation(shown: findings, into: &result, keepCard: false)
        let earlier = readOnDevice == true ? earlierCard(in: result) : nil
        result.earlierCardItems = nil
        let single = findings.recipes.count == 1 && result.recipes.count == 1
        for recipe in findings.recipes {
            if let index = result.recipes.firstIndex(where: { $0.sameDraft(as: recipe, single: single) }) {
                let next = result.recipes[index]
                // Match the live sheet. A different measurement or method
                // must not silently replace what was shown before leaving.
                if reviewed.isEmpty, excluded.isEmpty, confirmed.isEmpty, completed.isEmpty,
                   let expanded = recipe.addingDetails(from: next, earlierCard: earlier, allowExtraMeasures: !result.incomplete) {
                    result.recipes[index] = expanded
                    result.captionRecipe = nil
                    result.incomplete = true
                } else if !recipe.matchesVideo(next) {
                    var original = recipe
                    for warning in next.warnings { original.warn(warning) }
                    original.warn("Check the amounts and steps against the original post.")
                    result.recipes[index] = original
                    result.captionRecipe = nil
                    result.incomplete = true
                } else {
                    for warning in recipe.warnings { result.recipes[index].warn(warning) }
                }
            } else {
                result.incomplete = true
                if result.recipes.count < 8 { result.recipes.append(recipe) }
            }
        }
        media = nil
        sharedReadSession = nil
        readOnDevice = nil
        previewStatus = nil
        findings = result
        needsLookup = !result.cafes.isEmpty
    }

    /// The caption may teach just the batch, with the serving introduced
    /// by the film. Keep one copy only when the later drink contains that
    /// exact preparation, including the original method and every measure.
    private mutating func reconcilePreparation(shown: SocialFindings, into result: inout SocialFindings, keepCard: Bool) {
        guard shown.recipes.count == 1, let early = shown.recipes.first,
              findings.recipes.count == 1, findings.recipes.first?.id == early.id,
              result.recipes.count == 1, let full = result.recipes.first, !full.asComponent,
              early.source == source, early.creator == full.creator, early.creator == result.credit?.handle,
              early.pendingText == nil, full.pendingText == nil, early.cover == nil || early.cover == full.cover,
              early.components.isEmpty, early.hasMeasuredParts, full.hasMeasuredParts,
              !full.sameDraft(as: early, single: true),
              let section = early.asComponent ? early.drink : SocialRecipeDrafts.preparationSection(of: early.drink),
              full.components.count == 1, var batch = full.selected.first,
              batch.items.count == section.items.count,
              batch.items.allSatisfy({ $0.componentID == nil && $0.savedVersionID == nil }),
              full.drink.items.filter({ $0.componentID == batch.id }).count == 1,
              let use = full.drink.items.first(where: { $0.componentID == batch.id }),
              use.savedVersionID == nil, use.amount != nil, !use.unit.isEmpty,
              use.name.ingredientKey == batch.name.ingredientKey,
              full.drink.items.filter({ $0.name.ingredientKey == batch.name.ingredientKey }).count == 1,
              batch.name.caseInsensitiveCompare(section.name) == .orderedSame else { return }
        // Compare local copies. Preserve the full read's IDs and spelling.
        batch.name = section.name
        batch.id = section.id
        for index in batch.items.indices {
            let original = section.items[index]
            batch.items[index].id = original.id
            // A counted noun can be split into the unit field by the
            // later reader. Keep every word and require the exact dose.
            let item = batch.items[index]
            if !early.asComponent, original.amount != nil, original.unit.isEmpty,
               original.name == item.name + " " + item.unit,
               item.unit.recipeContains(#"^(?:leaf|leaves|pods?|cubes?|sticks?|sprigs?|slices?|bags?)$"#) {
                batch.items[index].name = original.name
                batch.items[index].unit = ""
            }
        }
        guard batch == section else { return }
        if !keepCard, findings.recipes == shown.recipes, reviewed.isEmpty, excluded.isEmpty,
           confirmed.isEmpty, completed.isEmpty {
            findings.recipes.removeAll()
            for warning in early.warnings { result.recipes[0].warn(warning) }
        } else {
            // Leave an editor, personal change or explicit choice in place.
            // Do not opt that person into a second copy of the batch.
            result.recipes[0].components[0].included = false
        }
        result.recipes[0].warn("Check the homemade components and how much goes into the drink.")
        result.incomplete = true
        result.captionRecipe = nil
        result.draftSource = nil
        findings.captionRecipe = nil
        findings.draftSource = nil
    }

    /// The first pass is already visible. Fold in warnings without replacing
    /// field bindings or touching a personal edit or a confirmed location.
    mutating func checkVideo(_ checked: SocialPostReader.Reading, against first: SocialTicket,
                             keepOrder: Bool = false, keepRecipeCard: Bool = false) {
        var result = checked.findings
        guard id == first.id, owner == first.owner, source == first.source,
              revision == 0, action == nil, checked.stage != .caption,
              result.credit == first.findings.credit, result.credit?.valid(for: source) == true,
              result.recipes.allSatisfy({ $0.source == source }) else { return }
        let restoreOrder = !keepOrder && first.findings.cafes.count > 1 && canContinueReading(first)
        let rejected = first.senderRejections.including(checked.rejected)
        var shown = first.findings
        rejected.apply(to: &shown)
        rejected.apply(to: &result)
        // Detaching a withdrawn batch also changes its parent. Compare
        // the person's version before that automatic change.
        let untouched = Set(findings.recipes.filter { first.findings.recipes.contains($0) }.map(\.id))
        let changed = rejected.unlinkWithdrawnParts(in: &findings)
        reviewed.subtract(changed)
        confirmed.subtract(changed)
        let earlier = checked.stage == .video && result.earlierCardItems != nil && canContinueReading(first)
            ? earlierCard(in: result) : nil
        if !rejected.recipes {
            reconcilePreparation(shown: shown, into: &result, keepCard: keepRecipeCard)
        }
        findings.awaitingMedia = result.awaitingMedia
        findings.incomplete = findings.incomplete || result.incomplete || checked.stage == .partial || checked.stage == .details
        if rejected.recipes || shown.recipes.count != first.findings.recipes.count {
            // A person can rename a drink before the movie finishes.
            // Match its original title and follow the row, not the edit.
            let removed = Set(first.findings.recipes.filter { rejected.excludesDrink($0.drink.name) }.map(\.id))
            findings.captionRecipe = nil
            findings.draftSource = nil
            findings.earlierCardItems = nil
            let omitted = removed.intersection(untouched)
            findings.recipes.removeAll { omitted.contains($0.id) }
            excluded.subtract(omitted)
            confirmed.subtract(removed)
            reviewed.subtract(removed)
            for index in findings.recipes.indices where rejected.recipes || removed.contains(findings.recipes[index].id) {
                reviewed.remove(findings.recipes[index].id)
                findings.recipes[index].warn("Check the original. It may warn against making or drinking this.")
            }
        }
        if rejected.cafes || rejected.hasTitles {
            // The early directory response can arrive before the later
            // disclaimer. Preserve a person's edit, never an automatic hit.
            findings.cafes.removeAll { place in
                rejected.excludes(place.name) && !place.confirmedManually && first.findings.cafes.contains {
                    $0.id == place.id && $0.sameLocation(as: place) && $0.tip == place.tip
                }
            }
            if findings.cafes.isEmpty { needsLookup = false }
        }
        let single = shown.recipes.count == 1 && result.recipes.count == 1
        for index in findings.recipes.indices {
            let recipe = findings.recipes[index]
            guard !reviewed.contains(recipe.id), shown.recipes.contains(recipe) else { continue }
            guard let next = result.recipes.first(where: { $0.sameDraft(as: recipe, single: single) }) else {
                findings.recipes[index].warn("Check the amounts and steps against the original post.")
                findings.captionRecipe = nil
                findings.incomplete = true
                continue
            }
            let complete = !result.incomplete &&
                (checked.stage == .video || checked.stage == .frames || checked.stage == .photos)
            if !keepRecipeCard, !excluded.contains(recipe.id),
               let expanded = recipe.addingDetails(from: next, earlierCard: earlier, allowExtraMeasures: complete) {
                findings.recipes[index] = expanded
                findings.captionRecipe = nil
                findings.incomplete = true
                continue
            }
            for warning in next.warnings { findings.recipes[index].warn(warning) }
            if !recipe.matchesVideo(next) {
                findings.recipes[index].warn("Check the amounts and steps against the original post.")
                findings.captionRecipe = nil
            } else if !keepRecipeCard, (checked.stage == .video || checked.stage == .frames ||
                       (checked.stage == .details && result.incomplete && recipe.creator == next.creator &&
                        recipe.source == next.source && !excluded.contains(recipe.id))),
                      next.drink.steps.count == recipe.drink.steps.count + 1, let last = next.drink.steps.last {
                findings.recipes[index].drink.steps.append(last)
                if checked.stage == .details { findings.captionRecipe = nil }
            }
            if result.captionRecipe != next.id { findings.captionRecipe = nil }
        }
        for recipe in result.recipes where !shown.recipes.contains(where: { $0.sameDraft(as: recipe, single: single) }) {
            guard findings.recipes.count < 8 else { findings.incomplete = true; break }
            findings.recipes.append(recipe)
        }
        for var place in result.cafes {
            if let prior = first.findings.cafes.first(where: { $0.sameLocation(as: place) || $0.refines(place) }) {
                if !excluded.contains(prior.id),
                   let index = findings.cafes.firstIndex(where: { $0.id == prior.id && $0.sameLocation(as: prior) }) {
                    findings.cafes[index].reconcile(with: place,
                                                      disputed: checked.rejected.conflictingLocation && result.cafes.count == 1)
                    needsLookup = needsLookup || findings.cafes[index].awaitsLookup
                }
                continue
            }
            if let hint = first.findings.cafes.first(where: { place.refines($0) }) {
                guard !excluded.contains(hint.id) else { continue }
                place.requiresLocationConfirmation = true
                place.selectedID = nil
                if let index = findings.cafes.firstIndex(where: { $0.id == hint.id && $0.sameLocation(as: hint) }) {
                    guard !findings.cafes[index].confirmedManually else { continue }
                    // Keep the visible row's binding. A broad, unselected
                    // result cannot supply an address for a specific branch.
                    findings.cafes[index].city = place.city
                    findings.cafes[index].area = place.area
                    findings.cafes[index].choices = place.choices
                    findings.cafes[index].selectedID = nil
                    findings.cafes[index].tag = place.tag
                    findings.cafes[index].requiresLocationConfirmation = true
                    findings.cafes[index].directoryChecked = place.directoryChecked
                    findings.cafes[index].differentDistrict = place.differentDistrict
                    if findings.cafes[index].tip.isEmpty { findings.cafes[index].tip = place.tip }
                    needsLookup = needsLookup || place.awaitsLookup
                    continue
                }
            }
            if findings.cafes.contains(where: { $0.sameLocation(as: place) || $0.refines(place) }) { continue }
            guard findings.cafes.count < 24 else { findings.incomplete = true; break }
            findings.cafes.append(place)
            needsLookup = true
        }
        if checked.rejected.conflictingLocation {
            needsLookup = findings.cafes.contains(where: \.awaitsLookup)
        }
        if restoreOrder {
            // A subtitle may identify a later stop before the first sign
            // has been read. Preserve row IDs, edits and relative order
            // for any unresolved rows not mentioned in the full pass.
            let order = result.cafes
            let positions = findings.cafes.map { place in
                order.firstIndex(where: { $0.sameLocation(as: place) }) ?? order.count
            }
            findings.cafes = zip(findings.cafes, positions).sorted { $0.1 < $1.1 }.map(\.0)
        }
    }

    mutating func finishPreview(_ result: SocialFindings?) {
        guard media == .preview, action == .whenReady else { return }
        var result = result
        if var checked = result {
            senderRejections.apply(to: &checked)
            result = checked
        }
        clearSenderChecks()
        // A redirect with no usable items still establishes which post
        // this bookmark identifies. Do not reassign it to another creator.
        if let original = findings.credit, let refreshed = result?.credit, original != refreshed {
            if findings.isEmpty { finishPreview(nil) }
            else { keepEarlyReview() }
            return
        }
        if result != nil, readOnDevice == true, !findings.isEmpty {
            keepEarlyReview()
            return
        }
        media = nil
        sharedReadSession = nil
        readOnDevice = nil
        let credit = result?.credit ?? findings.credit
        guard var result, !result.isEmpty else {
            confirm(.linkOnly)
            if let credit, credit.valid(for: source) { findings.credit = credit }
            findings.incomplete = result?.incomplete == true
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
            let identity = findings.credit.flatMap { $0.valid(for: source) ? $0 : nil }
            findings = .init(credit: identity)
            media = nil
            requestAnalysis = nil
            needsLookup = false
            confirmed = []
        }
        checkCaptionOnOpen = nil
        sharedReadSession = nil
        readOnDevice = nil
        action = decision
        if decision != .whenReady || media != .preview { clearSenderChecks() }
        findings.recipes.removeAll { excluded.contains($0.id) }
        if let id = findings.captionRecipe, !findings.recipes.contains(where: { $0.id == id }) {
            findings.captionRecipe = nil
        }
        findings.cafes.removeAll { excluded.contains($0.id) }
    }

    func readyIDs(automatic: Bool) -> Set<UUID> {
        guard !checkingConfirmedRecipe, !awaitingAssist else { return [] }
        switch action {
        case .selection:
            return confirmed.intersection(selectedIDs)
        case .whenReady where automatic && media == nil && findings.awaitingMedia != true:
            // A partial reading cannot approve a recipe or a directory
            // guess. A branch the person explicitly chose is independent.
            if findings.incomplete {
                let branches = findings.cafes.filter(\.confirmedManually).map(\.id)
                return confirmed.intersection(branches).intersection(selectedIDs)
            }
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
        // Clearing the other stops in a roundup must not turn the retained
        // receipt into evidence that the post showed just one subject.
        let partial = findings.incomplete || !findings.isEmpty || !excluded.isEmpty || media != nil || unavailable
        clearSenderChecks()
        checkCaptionOnOpen = nil
        sharedReadSession = nil
        readOnDevice = nil
        findings = .init(credit: findings.credit)
        findings.incomplete = partial
        media = nil
        requestAnalysis = nil
        needsLookup = false
        unavailable = false
        confirmed = []
        reviewed = []
        excluded = []
    }

    mutating func minimize() {
        findings.earlierCardItems = nil
        for index in findings.recipes.indices {
            findings.recipes[index].sourceText = ""
            findings.recipes[index].pendingText = nil
        }
    }

    var valid: Bool {
        guard action != nil, source.isEmpty || SocialPostLink(source)?.url.absoluteString == source,
              assistVersion == nil || assistOwner != nil,
              !awaitingAssist || (assistVersion != nil && media == nil && completed.isEmpty),
              validSenderChecks,
              sharedReadSession == nil || media == .preview || checkingConfirmedRecipe,
              readOnDevice == nil || (readOnDevice == true && sharedReadSession == nil &&
                  (media == .preview || checkingConfirmedRecipe) &&
                  SocialPostLink(source).map(SocialPublicPost.supports) == true),
              findings.credit?.valid(for: source) != false,
              checkCaptionOnOpen != true || checkingConfirmedRecipe,
              requestAnalysis != true || (mayRequestAnalysis && action == .whenReady),
              action != .linkOnly || (!source.isEmpty && media == nil && findings.isEmpty),
              media != .preview || (!source.isEmpty && action == .whenReady && completed.isEmpty &&
                  (findings.isEmpty || (readOnDevice == true && !needsLookup && canContinueCaption))),
              findings.recipes.count <= 8, findings.cafes.count <= 24,
              findings.recipes.allSatisfy({ $0.source == source && $0.pendingText == nil && $0.sourceText.isEmpty }),
              findings.cafes.allSatisfy({ place in
                  guard place.tag?.validRegion != false, place.choices.count <= 12,
                        place.choices.allSatisfy(\.valid) else { return false }
                  guard let other = place.differentDistrict else { return true }
                  return place.choices.isEmpty && place.selectedID == nil && !place.confirmedManually &&
                      place.requiresLocationConfirmation == true && place.canReviewDistrict(of: other)
              })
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

extension SocialCafe {
    private var streetKey: String { SocialCafeTag.streetKey(tag?.street ?? "") }

    /// An early sign can give only a neighborhood. Reinterpret that
    /// locality when both searches independently found the same shop
    /// and the listing confirms both fields. Never infer from text alone.
    private func clarifiesDistrict(of hint: SocialCafe) -> Bool {
        guard hint.area.isEmpty, !area.isEmpty, area.townKey == hint.city.townKey,
              !city.isEmpty, city.townKey != area.townKey,
              !hint.confirmedManually, !confirmedManually, hint.selectedID == nil,
              hint.choices.count == 1, choices.count == 1,
              let early = hint.choices.first, let full = choices.first,
              early.id == full.id else { return false }
        return [early, full].allSatisfy { choice in
            choice.valid && choice.coffeeCategory && choice.name.placeWords == name.placeWords &&
                choice.hasLocality(city) && choice.hasLocality(area) &&
                (choice.locality == nil || choice.locality?.townKey == city.townKey) &&
                (choice.district == nil || choice.district?.townKey == area.townKey)
        }
    }

    func refines(_ hint: SocialCafe) -> Bool {
        guard name.placeWords == hint.name.placeWords,
              hint.tag?.regionCode == nil || tag?.regionCode == hint.tag?.regionCode,
              hint.area.isEmpty || area.townKey == hint.area.townKey,
              hint.streetKey.isEmpty || streetKey == hint.streetKey,
              hint.city.isEmpty || city.townKey == hint.city.townKey || clarifiesDistrict(of: hint)
        else { return false }
        if let previous = hint.tag, previous.cityOnly != true {
            guard let tag, previous.district.isEmpty || previous.district.townKey == tag.district.townKey else { return false }
            if tag.cityOnly == true {
                // A printed address can refine a platform name. Keep its
                // stricter match requirements. Never override a tagged
                // street or transfer a branch across localities.
                // The earlier area may be blank. A known area and district
                // already had to match above, even when both arrive at once.
                guard previous.street.isEmpty, !streetKey.isEmpty, !city.isEmpty,
                      hint.city.townKey == city.townKey else { return false }
            }
        }
        return (hint.city.isEmpty && !city.isEmpty) || (hint.area.isEmpty && !area.isEmpty) ||
            (hint.tag?.regionCode == nil && tag?.regionCode != nil) ||
            (hint.streetKey.isEmpty && !streetKey.isEmpty)
    }

    fileprivate func sameLocation(as other: SocialCafe) -> Bool {
        name.placeWords == other.name.placeWords && city.townKey == other.city.townKey &&
            tag?.regionCode == other.tag?.regionCode &&
            area.townKey == other.area.townKey && streetKey == other.streetKey
    }

    mutating func withholdLocation() {
        guard !confirmedManually else { return }
        city = ""
        area = ""
        tag = nil
        selectedID = nil
        choices = []
        differentDistrict = nil
        requiresLocationConfirmation = true
        directoryChecked = true
    }

    /// Reconcile one linked result without changing the row's identity.
    /// Never attach broad directory matches to a more specific branch.
    fileprivate mutating func reconcile(with next: SocialCafe, disputed: Bool) {
        guard !confirmedManually else { return }
        if disputed, next.city.isEmpty, next.directoryChecked == true {
            withholdLocation()
            return
        }
        if tip.isEmpty { tip = next.tip }
        if refines(next) {
            requiresLocationConfirmation = true
            selectedID = nil
            return
        }
        let previousTag = tag
        if let label = next.tag, tag == nil || tag?.cityOnly == true { tag = label }
        if let conflict = differentDistrict, !canReviewDistrict(of: conflict) { differentDistrict = nil }
        if let conflict = next.differentDistrict, canReviewDistrict(of: conflict) {
            differentDistrict = conflict
            choices = []
            directoryChecked = true
        } else if differentDistrict == nil,
                  next.hasAddressToReview || next.directoryChecked == true || tag != previousTag {
            if tag == next.tag {
                choices = next.choices
                directoryChecked = next.directoryChecked
                selectedID = next.selectedID
            }
        }
        if requiresLocationConfirmation == true || next.requiresLocationConfirmation == true ||
            tag != nil || differentDistrict != nil {
            requiresLocationConfirmation = true
            selectedID = nil
        }
    }
}

extension RecipeImport {
    /// A measured row in each part does not resolve the other ingredients.
    /// Keep explicit kitchen measures and optional garnishes as written.
    fileprivate var hasResolvedPortions: Bool {
        ([drink] + selected).allSatisfy { part in
            part.items.allSatisfy { item in
                if let amount = item.amount { return amount.isFinite && amount > 0 }
                guard item.componentID == nil else { return false }
                // For a manual tap an explicit unit can describe a spice
                // outside the automatic reader’s ingredient vocabulary.
                return SocialRecipeDrafts.isServingMeasure(item) ||
                    item.unit.recipeContains(#"^(?:pinch|dash|splash|drizzle|handful|squeeze|spoonful)$"#) ||
                    (item.unit.isEmpty && item.name.recipeContains(#"\(optional\)\s*$"#))
            }
        }
    }

    /// A cover and caption can disagree on punctuation or decoration.
    /// Treat it as the same *draft* only for a single drink with shared
    /// measurements. Confirmation still requires the full comparison.
    fileprivate func sameDraft(as other: RecipeImport, single: Bool) -> Bool {
        if drink.name.ingredientKey == other.drink.name.ingredientKey { return true }
        let title = drink.name.socialTitleText
        guard single, source == other.source, asComponent == other.asComponent,
              !title.isEmpty, title.ingredientKey == other.drink.name.socialTitleText.ingredientKey else { return false }
        return drink.items.contains { item in
            item.amount != nil && !item.unit.isEmpty && other.drink.items.contains {
                $0.name.ingredientKey == item.name.ingredientKey && $0.amount == item.amount &&
                    $0.unit.ingredientKey == item.unit.ingredientKey
            }
        }
    }

    /// A later recipe can explain how to make a measured serving already
    /// on screen. Only add evidence to a pristine, unchanged serving.
    /// Never substitute a prior amount, relink a saved version or rebind an editor.
    fileprivate func addingDetails(from next: RecipeImport, earlierCard: [RecipePortion]?,
                                   allowExtraMeasures: Bool) -> RecipeImport? {
        guard !asComponent, !next.asComponent, components.isEmpty,
              source == next.source, creator == next.creator, pendingText == nil, next.pendingText == nil,
              next.hasMeasuredParts, next.components.allSatisfy(\.included),
              drink.items.allSatisfy({ $0.componentID == nil && $0.savedVersionID == nil }) else { return nil }
        var serving = next.drink
        serving.id = drink.id
        if next.components.isEmpty {
            if let earlierCard {
                // The narration preview must be an exact suffix, including
                // all directions. Insert only the verified earlier rows,
                // leaving the displayed portions and their identities intact.
                guard earlierCard.count >= 2, serving.items.count == earlierCard.count + drink.items.count,
                      serving.items.count <= 32, serving.items.starts(with: earlierCard),
                      !warnings.isEmpty, warnings == next.warnings, hasMeasuredParts, hasResolvedPortions,
                      sourceText == next.sourceText, cover == nil || cover == next.cover,
                      multipleFromPost != true, next.multipleFromPost != true,
                      earlierCard.allSatisfy({ $0.amount != nil && !$0.unit.isEmpty && $0.componentID == nil && $0.savedVersionID == nil }),
                      Set((earlierCard + drink.items).map(\.id)).count == serving.items.count else { return nil }
                serving.items.removeFirst(earlierCard.count)
                for index in drink.items.indices { serving.items[index].id = drink.items[index].id }
                guard serving == drink else { return nil }
                var expanded = self
                expanded.drink.items.insert(contentsOf: earlierCard, at: 0)
                expanded.warn("Check the ingredients on screen and the amounts in the directions.")
                return expanded
            }
            guard allowExtraMeasures, next.warnings.contains(SocialRecipeDrafts.additionalMeasureWarning),
                  serving.items.count > drink.items.count, serving.items.count <= 32 else { return nil }
            let extra = serving.items.dropFirst(drink.items.count)
            guard extra.allSatisfy({ $0.amount != nil && !$0.unit.isEmpty && $0.componentID == nil && $0.savedVersionID == nil }),
                  Set(serving.items.map { $0.name.ingredientKey }).count == serving.items.count else { return nil }
            serving.items.removeLast(extra.count)
            for index in drink.items.indices { serving.items[index].id = drink.items[index].id }
            guard serving == drink else { return nil }
            var expanded = self
            expanded.drink.items += extra
            for warning in next.warnings { expanded.warn(warning) }
            return expanded
        }
        guard serving.items.count == drink.items.count else { return nil }
        var linked = Set<UUID>()
        for index in serving.items.indices {
            serving.items[index].id = drink.items[index].id
            if let id = serving.items[index].componentID {
                let item = serving.items[index]
                guard linked.insert(id).inserted, let batch = next.components.first(where: { $0.id == id }),
                      batch.name.ingredientKey == item.name.ingredientKey,
                      item.amount != nil, !item.unit.isEmpty,
                      batch.items.allSatisfy({ $0.componentID == nil && $0.savedVersionID == nil }) else { return nil }
                // The printed method can refer to "the homemade …"
                // or say when the batch was made. Compare the original
                // wording locally and require all other fields unchanged.
                let prior = drink.items[index]
                if item.name != prior.name {
                    guard SocialRecipeDrafts.refersToBatch(batch.name, item: prior, in: drink) else { return nil }
                    serving.items[index].name = prior.name
                }
                guard drink.items.filter({
                    $0.name.ingredientKey == batch.name.ingredientKey ||
                        SocialRecipeDrafts.refersToBatch(batch.name, item: $0, in: drink)
                }).count == 1 else { return nil }
                serving.items[index].componentID = nil
            }
        }
        guard serving == drink, linked.count == next.components.count else { return nil }
        var expanded = self
        expanded.components = next.components
        for index in drink.items.indices where next.drink.items[index].componentID != nil {
            expanded.drink.items[index].name = next.drink.items[index].name
            expanded.drink.items[index].componentID = next.drink.items[index].componentID
        }
        for warning in next.warnings { expanded.warn(warning) }
        expanded.warn("Check the homemade components and how much goes into the drink.")
        return expanded
    }

    /// IDs change when a post is parsed again. Compare the actual written
    /// method and measurements, including any batches, in their original order.
    func matchesVideo(_ other: RecipeImport) -> Bool {
        func sameParts(_ left: RecipePart, _ right: RecipePart) -> Bool {
            left.name == right.name && left.items.count == right.items.count &&
                left.yield == right.yield && left.tools == right.tools && left.alternatives == right.alternatives &&
                left.included == right.included &&
                zip(left.items, right.items).allSatisfy { a, b in
                    a.name == b.name && a.amount == b.amount && a.unit == b.unit && a.savedVersionID == b.savedVersionID &&
                        ((a.componentID == nil && b.componentID == nil) ||
                            zip(components, other.components).contains { $0.id == a.componentID && $1.id == b.componentID })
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
