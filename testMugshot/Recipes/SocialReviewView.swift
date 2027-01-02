#if DEBUG
import SwiftUI

private let socialCoverNotice = "When you save a cafe or recipe, Mugshot may keep one small cover from the post on this iPhone only."

extension Binding {
    /// Confirmation removes completed rows while SwiftUI can still be
    /// rendering their outgoing views. Resolve edits by identity and let a
    /// departing row read its final snapshot without writing to a neighbor.
    @MainActor
    func socialItem<Item: Identifiable & Sendable>(_ item: Item) -> Binding<Item> where Value == [Item] {
        Binding<Item>(get: {
            wrappedValue.first { $0.id == item.id } ?? item
        }, set: { edited in
            guard edited.id == item.id, let index = wrappedValue.firstIndex(where: { $0.id == item.id }) else { return }
            wrappedValue[index] = edited
        })
    }
}

/// The same protected receipt moves from a progressive preview to an explicit
/// decision. A swipe or Done leaves the last durable revision for the app.
struct SocialQueuedShareView: View {
    @State private var handoff: SocialShareHandoff
    let inbox: RecipeInbox
    let request: @MainActor () async throws -> SocialPostRequest
    let close: () -> Void
    let assist: SocialSheetAssist
    let search: @MainActor @Sendable (String) async throws -> [SocialMapPlace]
    @State private var activity: SocialDeviceReader.Activity = .opening
    @State private var feedback = SocialShareFeedback()
    @State private var working = true
    @State private var enhancing = false
    @State private var left = false
    @State private var problem: String?
    @State private var draft: SocialTicket?
    @State private var confirmed = false
    @State private var editing = false
    @State private var retry = 0
    @Environment(\.socialHostActive) private var hostActive
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(handoff: SocialShareHandoff, inbox: RecipeInbox,
         request: @escaping @MainActor () async throws -> SocialPostRequest,
         assist: SocialSheetAssist? = nil,
         search: @escaping @MainActor @Sendable (String) async throws -> [SocialMapPlace] = { try await SocialMapLookup.search($0) },
         close: @escaping () -> Void) {
        _handoff = State(initialValue: handoff)
        self.inbox = inbox
        self.request = request
        self.assist = assist ?? .live
        self.search = search
        self.close = close
    }

    private var active: Bool { !left && SocialShareFeedback.isActive(host: hostActive, scene: scene) }
    private var ticket: SocialTicket { handoff.ticket }
    private var empty: Bool { ticket.findings.isEmpty }
    private var reviewing: Bool { draft != nil && !confirmed }
    private var currentOwner: Bool { !left && (try? inbox.activeOwner()) == ticket.owner }
    private var queuedDecision: Bool { !ticket.confirmed.isEmpty && !ticket.isFinished }
    private var waiting: Bool { ticket.media == .preview || ticket.awaitingAssist }
    private var checkingBranches: Bool {
        let cafes = ticket.findings.cafes
        return working && cafes.count > 1 && Set(cafes.map { $0.name.placeWords }).count < cafes.count
    }
    private var title: String {
        if confirmed || queuedDecision { return "Ready for Mugshot" }
        if ticket.isFinished { return "Already saved" }
        if checkingBranches { return "Checking locations" }
        if !empty {
            if let cafe = singleCafe {
                return cafe.addressForConfirmation?.name ?? cafe.name
            }
            return (draft ?? ticket).reviewHeading
        }
        if working { return "Mugsy’s on it" }
        return waiting ? "Still checking this post" : "Link saved"
    }

    private var singleCafe: SocialCafe? {
        let findings = (draft ?? ticket).findings
        return findings.recipes.isEmpty && findings.cafes.count == 1 ? findings.cafes.first : nil
    }

    private var status: String {
        if confirmed || queuedDecision { return "Your picks will be added privately the next time you open Mugshot." }
        if ticket.isFinished { return "Saved privately in Mugshot." }
        if working { return "You can tap Done anytime. Mugshot will pick up where you left off." }
        if reviewing { return "" }
        if waiting {
            return "Your link is safe. Try again here or share this post again later."
        }
        if empty {
            return ticket.findings.incomplete
                ? "Mugsy could only read part of this post."
                : "We didn’t find a cafe or recipe. You can revisit the original in Saved."
        }
        return "Mugsy couldn’t verify all the details yet."
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    intro
                    if confirmed || queuedDecision || ticket.isFinished {
                        receipt
                    } else if let draft = Binding($draft) {
                        controls(draft)
                    } else if !empty && !checkingBranches {
                        discoveries
                    }
                    if let evidence = ticket.importEvidence, reviewing, !working {
                        DisclosureGroup("How Mugshot found this") {
                            Text(evidence.summary).font(.callout).foregroundStyle(Color.roastBrown)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .accessibilityIdentifier("social.evidence")
                    }
                }
                .padding(18).frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(empty || confirmed ? .center : .top, for: .alignment)
            .scrollBounceBehavior(.basedOnSize)
            .background(Color.creamWhite)
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle("Mugshot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.creamWhite, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                if reviewing {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: done) { Image(systemName: "xmark") }
                            .accessibilityLabel("Close and keep in Imports")
                            .accessibilityIdentifier("social.done")
                    }
                }
            }
            .preferredColorScheme(.light)
            .task(id: retry) { await read() }
            .task(id: confirmed) {
                guard confirmed, !voiceOver else { return }
                do { try await Task.sleep(for: .milliseconds(2600)) } catch { return }
                done()
            }
            .onChange(of: active) { _, isActive in
                if isActive, (try? inbox.activeOwner()) != ticket.owner { done() }
            }
        }
        .tint(Color.mugshotSageText)
        .foregroundStyle(Color.espressoBrown)
    }

    private var intro: some View {
        let side: CGFloat = empty || confirmed ? 156 : 78
        let moment: SocialMugsy.Moment = confirmed ? .saved : working ? .reading(activity)
            : empty ? .waiting : ticket.findings.recipes.isEmpty ? .cafe : .recipe
        return VStack(spacing: 7) {
            SocialMugsy(moment: moment).frame(width: side, height: side)
            Text(([ticket.platform] + [ticket.creator].compactMap { $0 }).joined(separator: " · "))
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
            Text(title).font(.system(.title, design: .serif, weight: .bold))
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("social.title")
            if !status.isEmpty {
                Text(status).foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 370)
            }
            if !ticket.source.isEmpty, !ticket.isFinished, ticket.action != .linkOnly {
                Text(socialCoverNotice).font(.footnote).foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 370)
            }
            if working {
                HStack(spacing: 9) {
                    if let fraction = activity.fraction, !enhancing {
                        ProgressView(value: fraction).progressViewStyle(.linear).frame(width: 62)
                    } else { ProgressView().controlSize(.small) }
                    Text(enhancing ? "Checking the details" : activity.title(for: ticket.platform)).font(.callout.weight(.medium))
                }
                .foregroundStyle(Color.mugshotSageText).padding(.vertical, 8)
                .accessibilityElement(children: .combine).accessibilityIdentifier("social.readingPost")
            }
        }
        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }

    private var receipt: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(ticket.savedItems) { saved in
                Label(saved.name, systemImage: saved.kind == .cafe ? "bookmark.fill" : "book.closed.fill")
            }
            ForEach(ticket.findings.cafes.filter { ticket.confirmed.contains($0.id) }) { cafe in
                Label(cafe.chosen?.name ?? cafe.name, systemImage: "bookmark.fill")
            }
            ForEach(ticket.findings.recipes.filter { ticket.confirmed.contains($0.id) }) { recipe in
                Label(recipe.drink.name, systemImage: "book.closed.fill")
            }
            if ticket.confirmed.count < ticket.pendingIDs.count {
                Text("The rest will stay in Saved for review.").font(.callout)
            }
        }
        .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityIdentifier("social.receipt")
    }

    @ViewBuilder
    private func controls(_ form: Binding<SocialTicket>) -> some View {
        let item = form.wrappedValue
        let singleRecipe = item.findings.recipes.count == 1 && item.findings.cafes.isEmpty
        ForEach(item.findings.cafes) { cafe in
            if let place = cafe.addressForConfirmation, singleCafe != nil {
                address(form.findings.cafes.socialItem(cafe), place)
            } else if !cafe.hasAddressToReview {
                VStack(alignment: .leading, spacing: 10) {
                    if singleCafe == nil { Text(cafe.name).font(.headline) }
                    Label("Address unconfirmed", systemImage: "mappin.slash")
                        .font(.headline)
                    let locality = [cafe.area, cafe.city].filter { !$0.isEmpty }.joined(separator: ", ")
                    if !locality.isEmpty { Text(locality).font(.subheadline) }
                    Text("Mugsy couldn’t verify this address with Apple Maps. The post will stay private.")
                        .font(.callout).foregroundStyle(Color.roastBrown)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("social.unconfirmedAddress")
            } else {
                SocialCafeCard(cafe: form.findings.cafes.socialItem(cafe), excluded: form.excluded,
                               sign: nil, single: singleCafe != nil, searching: false,
                               manualSearch: false, canLookup: { currentOwner && !confirmed }, reveal: {})
            }
        }
        ForEach(item.findings.recipes) { recipe in
            let review = item.requiresRecipeReview(recipe)
            if singleRecipe, review {
                Label(recipe.warnings.first ?? "Check the quantities and steps before saving.", systemImage: "info.circle")
                    .font(.callout).foregroundStyle(Color.roastBrown).frame(maxWidth: .infinity, alignment: .leading)
            }
            SocialRecipeCard(recipe: form.findings.recipes.socialItem(recipe), excluded: form.excluded,
                             reviewed: form.reviewed, openedEditor: $editing,
                             requiresReview: review, confirmInFooter: singleRecipe, choosing: false,
                             showName: !singleRecipe, showFullRecipe: singleRecipe)
        }
    }

    private func address(_ binding: Binding<SocialCafe>, _ place: SocialMapPlace) -> some View {
        let cafe = binding.wrappedValue
        return VStack(alignment: .leading, spacing: 12) {
            Label("Apple Maps", systemImage: "mappin.and.ellipse")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
            Text(place.address).font(.headline).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("social.sheetAddress")
            if !cafe.area.isEmpty {
                Text(cafe.area).font(.subheadline).foregroundStyle(Color.roastBrown)
            }
            if !cafe.tip.isEmpty {
                Divider()
                Text(cafe.tip).font(.body).foregroundStyle(Color.roastBrown)
            }
            if cafe.choices.count > 1 {
                Menu {
                    ForEach(cafe.choices) { other in
                        Button(other.address) { binding.wrappedValue.choose(other) }
                    }
                } label: {
                    Label("Change branch", systemImage: "map").frame(minHeight: 44)
                }.accessibilityIdentifier("social.changeAddress")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.mugshotLine))
    }

    private var discoveries: some View {
        VStack(spacing: 10) {
            ForEach(ticket.findings.recipes) { recipe in
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        ingredients(recipe.drink)
                        ForEach(recipe.selected) { component in
                            Divider()
                            Label(component.name, systemImage: "drop").font(.headline)
                            ingredients(component)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(recipe.drink.name).font(.headline)
                            Text("\(recipe.drink.items.count) ingredients · \(recipe.drink.steps.count) steps")
                                .font(.subheadline).foregroundStyle(Color.roastBrown)
                            if !recipe.selected.isEmpty {
                                Text(recipe.selected.map(\.name).joined(separator: " · "))
                                    .font(.subheadline).foregroundStyle(Color.mugshotSageText)
                            }
                        }
                    } icon: { Image(systemName: recipe.asComponent ? "drop" : "book.closed") }
                    .frame(minHeight: 44)
                }
                .padding(16).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityIdentifier("social.queuedRecipe")
            }
            ForEach(ticket.findings.cafes) { cafe in
                Label {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(cafe.displayName).font(.headline)
                        if let address = cafe.chosen?.address {
                            Text(address).font(.subheadline).foregroundStyle(Color.roastBrown)
                        } else {
                            let location = [cafe.area, cafe.city].filter { !$0.isEmpty }.joined(separator: ", ")
                            Text(location.isEmpty ? "Checking Apple Maps…" : location)
                                .font(.subheadline).foregroundStyle(Color.mugshotSageText)
                        }
                        if !cafe.tip.isEmpty { Text(cafe.tip).font(.callout) }
                        if cafe.tag != nil {
                            Text("Tagged on " + ticket.platform).font(.caption.weight(.medium))
                                .foregroundStyle(Color.mugshotSageText)
                        }
                    }
                } icon: { Image(systemName: "mappin.and.ellipse").foregroundStyle(Color.mugshotSageText) }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityElement(children: .combine).accessibilityIdentifier("social.queuedCafe")
            }
        }
    }

    private func ingredients(_ part: RecipePart) -> some View {
        Group {
            ForEach(part.items) { ingredient in
                let measure = SocialRecipeDrafts.isMissingNumber(ingredient) ? "Check amount" : ingredient.quantity
                Text([measure, ingredient.name].filter { !$0.isEmpty }.joined(separator: " "))
            }
            if let tools = part.tools, !tools.isEmpty { Text("Use " + tools.joined(separator: ", ")) }
            ForEach(Array(part.steps.enumerated()), id: \.offset) { step, value in
                Text("\(step + 1). \(value)").foregroundStyle(Color.roastBrown)
            }
        }
        .font(.callout)
    }

    private var selection: SocialTicket? {
        guard let draft else { return nil }
        return draft.sheetSelection(offering: singleCafe != nil)
    }

    private var actions: some View {
        VStack(spacing: 4) {
            if let problem { Text(problem).font(.callout).accessibilityIdentifier("social.issue") }
            if let selection {
                Label(selection.sheetDestination, systemImage: "lock").font(.caption.weight(.medium))
                    .padding(.bottom, 4)
                Button(selection.sheetSaveLabel) { save(selection) }
                    .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.saveFinds")
            } else if reviewing {
                if singleCafe?.hasAddressToReview != false {
                    Text(singleCafe == nil ? "Select the items you’d like to save." : "Choose an address to add this cafe.")
                        .font(.callout).foregroundStyle(Color.roastBrown)
                }
                Button("Keep for review") {
                    guard var next = draft else { return }
                    next.confirm(.review)
                    save(next)
                }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.keepReview")
            } else {
                if !confirmed {
                    Label(ticket.assistVersion == nil ? "Private · On this iPhone" : "Private · Enhanced imports",
                          systemImage: "lock").font(.caption.weight(.medium))
                }
                if !working, waiting, handoff.canContinue {
                    Button("Check again") { working = true; retry += 1 }
                        .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.retry")
                    Button("Done", action: done).frame(minHeight: 44).accessibilityIdentifier("social.done")
                } else {
                    Button("Done", action: done).buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.done")
                }
            }
            if handoff.ownsRequest && !confirmed {
                Button("Undo import", action: undo)
                    .frame(minHeight: 44).accessibilityIdentifier("social.undo")
            }
        }
        .multilineTextAlignment(.center).disabled(left)
        .padding(.horizontal, 18).padding(.vertical, 8).background(Color.creamWhite)
    }

    private func done() {
        guard !left else { return }
        left = true
        close()
    }

    /// A foreground check can win the race with the extension. Present that
    /// revision here, without replaying a stale tap or claiming Undo.
    private func showNewerRevision() -> Bool {
        guard currentOwner, !Task.isCancelled, let link = SocialPostLink(ticket.source),
              let latest = try? inbox.sharedPost(owner: ticket.owner, link: link),
              latest.id == ticket.id, latest.revision > ticket.revision else { return false }
        draft = nil
        problem = nil
        handoff = SocialShareHandoff(latest, originated: nil)
        working = true
        retry += 1
        return true
    }

    private func save(_ choice: SocialTicket) {
        guard !confirmed, !left else { return }
        guard currentOwner else { done(); return }
        do {
            let saved = try handoff.commit(choice, in: inbox)
            handoff = saved
            problem = nil
            SocialShareFeedback.accepted(choice.action ?? .review, current: true)?.play(isEnabled: active)
            // The protected write above is the commit point. A single cafe
            // goes straight back to the host. The app names it after filing.
            if choice.action == .review || (singleCafe != nil && choice.action == .selection) {
                done()
                return
            }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { confirmed = true }
        } catch {
            guard (try? inbox.activeOwner()) == ticket.owner else { done(); return }
            if showNewerRevision() { return }
            problem = "Couldn’t save this version. Your original import is safe."
            MugshotHaptic.warning.play(isEnabled: active)
        }
    }

    private func undo() {
        guard !left, handoff.ownsRequest, !confirmed else { return }
        do {
            let cancel = enhancing || ticket.assistState == .processing
            let packet = cancel ? (try? inbox.assistPacket(ticket))?.0 : nil
            try handoff.undo(in: inbox)
            MugshotHaptic.selection.play(isEnabled: active)
            if let packet {
                Task { _ = try? await assist.send(.cancel, packet) }
            }
            done()
        } catch {
            guard (try? inbox.activeOwner()) == ticket.owner else { done(); return }
            if showNewerRevision() { return }
            problem = "The import changed. Share this post again to see the latest version."
            MugshotHaptic.warning.play(isEnabled: active)
        }
    }

    private func receive(_ accepted: SocialShareHandoff) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { handoff = accepted }
        feedback.discovery(hasResult: !empty)?.play(isEnabled: active)
    }

    private func read() async {
        guard working, !left else { return }
        guard currentOwner else { done(); return }
        guard handoff.canContinue else { working = false; return }
        problem = nil
        feedback.begin()?.play(isEnabled: active)
        do {
            if ticket.media == .preview, handoff.ownsRequest {
                let source = try await request()
                let passes = ticket.findings.isEmpty ? [false, true] : [true]
                for finalOnly in passes {
                    guard !left, !Task.isCancelled else { return }
                    let result = try await source.readForSheet(ticket, finalOnly: finalOnly) { value in
                        if working && !left && !Task.isCancelled { activity = value }
                    }
                    guard !left, !Task.isCancelled else { return }
                    receive(try handoff.record(result, in: inbox))
                    if result.stage != .caption || !handoff.ownsRequest { break }
                }
            }
            // A verified redirect can switch the receipt while reading the
            // caption. Finish against the retained source, job and vetoes.
            if let prior = handoff.pendingRead(in: inbox) {
                let result = try await prior.readForSheet(ticket, finalOnly: true) { value in
                    if working && !left && !Task.isCancelled { activity = value }
                }
                guard !left, !Task.isCancelled else { return }
                receive(try handoff.record(result, in: inbox))
            }
            if currentOwner, ticket.awaitingAssist {
                enhancing = true
                let limit = ContinuousClock.now.advanced(by: .seconds(10))
                while ticket.awaitingAssist, currentOwner, ContinuousClock.now < limit {
                    try Task.checkCancellation()
                    let next = try await assist.advance(handoff, in: inbox)
                    guard !left, !Task.isCancelled else { return }
                    receive(next)
                    if ticket.awaitingAssist { try await Task.sleep(for: .milliseconds(850)) }
                }
            }
        } catch {
            enhancing = false
            if showNewerRevision() { return }
        }
        enhancing = false
        guard !left, !Task.isCancelled else { return }
        guard (try? inbox.activeOwner()) == ticket.owner else { done(); return }
        if handoff.canContinue, ticket.media == nil, !empty {
            let pass = retry
            await locate()
            guard pass == retry, !left, !Task.isCancelled else { return }
            guard currentOwner else { done(); return }
            if handoff.canContinue, ticket.findings.awaitingMedia != true { draft = ticket }
        }
        working = false
    }

    private func locate() async {
        var next = ticket
        next.combineCafeMatches()
        let clues = next.findings.cafes.filter { $0.awaitsLookup && next.pendingIDs.contains($0.id) }
        guard !clues.isEmpty || next != ticket else { return }
        activity = .location
        var failed = false
        let start = ticket
        func current() -> Bool { currentOwner && !Task.isCancelled && ticket == start && working }
        await SocialMapLookup.lookup(clues, search: { query in
            try await SocialMapLookup.searchIfCurrent(query, current: current, search: search)
        }) { clue, hits in
            guard current(), let index = next.findings.cafes.firstIndex(of: clue) else { return false }
            if let hits { next.findings.cafes[index].resolve(hits) } else { failed = true }
            return true
        }
        guard current() else { return }
        next.combineCafeMatches()
        next.needsLookup = failed
        do {
            let saved = try inbox.replaceSocial(next)
            receive(handoff.updating(saved))
        } catch {
            if showNewerRevision() { return }
            problem = "This import changed. Share the post again to see the latest version."
        }
    }
}

/// Used in the extension and when reopening the same private request in Saved.
struct SocialReviewView: View {
    /// Resolve only against the same visible, uncommitted draft.
    static func mayApplyRead(_ original: SocialTicket, after write: Task<Void, Never>?,
                             current: () -> SocialTicket?) async -> Bool {
        // A save can fail while the final evidence is in flight. Wait
        // for its disposition before throwing away the reader's result.
        await write?.value
        guard !Task.isCancelled, let live = current() else { return false }
        return live.id == original.id && live.owner == original.owner && live.source == original.source
    }

    @State private var ticket: SocialTicket
    let inExtension: Bool
    private let cover: Data?
    private let request: SocialPostRequest?
    private let pendingCorrection: SocialTicket?
    @State private var correction: (prior: RecipeImport, proposed: RecipeImport)?
    @State private var reading: Bool
    @State private var stage: SocialPostReader.Reading.Stage?
    @State private var initialCaption: SocialTicket?
    @State private var inspectedLocation = false
    @State private var openedRecipeEditor = false
    @State private var activity: SocialDeviceReader.Activity = .opening
    @State private var feedback = SocialShareFeedback()
    @State private var signs: [String: String] = [:]
    @State private var lostConnection = false
    let save: (SocialTicket) async throws -> SocialTicket
    let close: () -> Void
    var addRecipe: ((SocialTicket) -> Void)?
    var findCafe: ((SocialTicket) -> Void)?
    @State private var searching = false
    @State private var mayLeave = false
    private enum Receipt: String {
        case existing = "Already saved"
        case pending = "Already in Saved"
        case link = "Link kept in Saved"
        case review = "Ready to review in Saved"
        case queued = "Ready for Mugshot"
        case saved = "Saved"
        case partial = "Check the rest in Saved"
    }
    @State private var receipt: Receipt?
    @State private var problem: String?
    @State private var committing = false
    @State private var write: Task<Void, Never>?
    @State private var assist = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.socialHostActive) private var hostActive
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var heightClass

    private var active: Bool { SocialShareFeedback.isActive(host: hostActive, scene: scene) }

    init(ticket: SocialTicket, inExtension: Bool, cover: Data? = nil, request: SocialPostRequest? = nil,
         pendingCorrection: SocialTicket? = nil,
         save: @escaping (SocialTicket) async throws -> SocialTicket, close: @escaping () -> Void,
         addRecipe: ((SocialTicket) -> Void)? = nil, findCafe: ((SocialTicket) -> Void)? = nil) {
        let retry = !inExtension && SocialDeviceReader.enabled ? ticket.cafeRetry : nil
        _ticket = State(initialValue: retry ?? ticket)
        self.inExtension = inExtension
        self.cover = cover
        self.request = request
        self.pendingCorrection = pendingCorrection
        _reading = State(initialValue: request != nil)
        self.save = save
        self.close = close
        self.addRecipe = addRecipe
        self.findCafe = findCafe
    }

    private var count: Int { ticket.selectedIDs.count }
    private var canReadHere: Bool {
        if let request { return request.onDevice }
        return !inExtension && SocialDeviceReader.enabled &&
            SocialPostLink(ticket.source).map(SocialPublicPost.supports) == true
    }
    private var noResult: Bool { ticket.findings.isEmpty && ticket.media == nil }
    private var partialCheck: Bool {
        guard noResult, let stage else { return false }
        return !stage.checkedMedia || ticket.findings.incomplete
    }
    private var delayed: Bool { ticket.media != nil || (searching && mayLeave && ticket.revision == 0) }
    private var canFinishLater: Bool {
        stage == .caption && request?.onDevice == true && ticket.canContinueReading(initialCaption)
    }
    private var singleCafe: SocialCafe? {
        guard ticket.findings.cafes.count == 1, ticket.findings.recipes.isEmpty,
              let cafe = ticket.findings.cafes.first, !ticket.excluded.contains(cafe.id),
              ticket.findings.credit?.valid(for: ticket.source) == true else { return nil }
        return cafe
    }
    private var title: String {
        if let receipt { return receipt.rawValue }
        if ticket.isFinished { return "Already saved" }
        if ticket.awaitingAssist { return "Already in Imports" }
        if reading { return activity.title(for: ticket.platform) }
        if pendingCorrection != nil { return "Update this check?" }
        if ticket.waitingForConnection { return "Waiting for connection" }
        if ticket.media == .preview { return "Checking this post" }
        if ticket.media != nil { return "Check this video" }
        if partialCheck { return "Partly checked" }
        if noResult && stage != nil { return "No clear match" }
        if noResult && ticket.unavailable { return "Couldn’t read the video" }
        if noResult {
            if ticket.source.isEmpty { return "No clear match" }
            return ticket.revision > 0 ? "Link saved" : "Save this post"
        }
        return singleCafe?.distinctTaggedName ?? singleCafe?.displayName ?? ticket.reviewHeading
    }

    var body: some View {
        ScrollViewReader { scroll in
            review(scroll)
        }
    }

    private func review(_ scroll: ScrollViewProxy) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    if receipt != nil || ticket.isFinished {
                        confirmation
                    } else if reading {
                        VStack(spacing: 16) {
                            if case let .frames(done, total) = activity {
                                ProgressView(value: Double(done), total: Double(total))
                                    .accessibilityLabel("Checking video frames")
                                    .tint(Color.mugshotSageText)
                                    .frame(maxWidth: 220)
                            } else if case let .photos(done, total) = activity {
                                ProgressView(value: Double(done), total: Double(total)) {
                                    Text("Checking photo \(min(total, done + 1)) of \(total)")
                                }
                                .tint(Color.mugshotSageText)
                                .frame(maxWidth: 260)
                            }
                            Text(inExtension
                                ? "Save now and keep scrolling. Open Mugshot to finish checking this post."
                                : "Mugsy is looking for cafes and recipes. You can save now and come back later.")
                                .font(.body).foregroundStyle(Color.roastBrown)
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("social.readingPost")
                    } else if ticket.awaitingAssist {
                        Text(ticket.assistState == .ready
                             ? "Open Mugshot to finish checking this post. Your link is saved privately."
                             : "Mugshot is checking the details. You can come back to Imports later.")
                            .accessibilityIdentifier("social.alreadyQueued")
                    } else if let pendingCorrection {
                        Text(correctionMessage(pendingCorrection))
                    } else if ticket.waitingForConnection {
                        Text("Your link is safe. Open Mugshot when you’re back online and we’ll try again.")
                    } else if ticket.media == .preview {
                        Text("Open Mugshot to finish checking the post. You’ll find it in Saved.")
                    } else if ticket.media != nil {
                        Text("When you open Mugshot, your iPhone will check the video for recipes and cafes. Only clear results will be saved. You can check the rest in Saved.")
                        if SocialTicket.analysisPilot && ticket.mayRequestAnalysis && ticket.revision == 0 {
                            Toggle("Use OpenAI for this video", isOn: $assist)
                                .accessibilityIdentifier("social.analysis")
                            Text("If you have permission, Mugshot can send up to four frames and short text and speech excerpts to OpenAI through Mugshot’s server. Images can include people and names. Leave this off to check on your iPhone only.")
                                .font(.footnote).foregroundStyle(Color.roastBrown)
                        }
                        Label("The video stays on this iPhone and is removed after the check.", systemImage: "lock")
                            .font(.callout).foregroundStyle(Color.roastBrown)
                    } else if noResult {
                        unavailable
                    } else {
                        if let correction, ticket.findings.recipes == [correction.prior] {
                            Button("Review corrected recipe", systemImage: "text.badge.checkmark") {
                                ticket.previewCorrection(correction.proposed, replacing: correction.prior)
                                self.correction = nil
                            }
                            .buttonStyle(RecipeActionStyle(primary: false))
                            .accessibilityIdentifier("social.correct")
                        }
                        if ticket.analysisUnavailable == true {
                            Label("OpenAI couldn’t check this video. These details came from your iPhone.", systemImage: "iphone")
                                .font(.callout)
                        } else if ticket.previewStatus == .found {
                            Label("We found these details in the preview. Check them against the original.", systemImage: "eye")
                                .font(.callout)
                        } else if stage == .frames && !ticket.findings.recipes.isEmpty {
                            Label("No transcript was available. Check the amounts and steps before saving.", systemImage: "captions.bubble")
                                .font(.callout)
                                .accessibilityIdentifier("social.checkRecipeAudio")
                        } else if ticket.findings.incomplete && (!ticket.findings.recipes.isEmpty ||
                                    !ticket.findings.cafes.contains(where: { $0.requiresLocationConfirmation == true })) {
                            Label(stage == .frames
                                  ? "No transcript was available. Check the details against the video."
                                  : "Part of the post couldn’t be read. Check the details before saving.",
                                  systemImage: stage == .frames ? "captions.bubble" : "exclamationmark.circle")
                                .font(.callout)
                        }
                        if !ticket.completed.isEmpty {
                            if ticket.savedItems.isEmpty {
                                Text("\(ticket.completed.count) already saved · Check the rest below.")
                                    .font(.callout).foregroundStyle(Color.mugshotSageText)
                            } else {
                                DisclosureGroup {
                                    savedItemRows.padding(.top, 6)
                                } label: {
                                    Label("\(ticket.completed.count) already saved", systemImage: "checkmark.circle.fill")
                                        .font(.callout.weight(.medium)).foregroundStyle(Color.mugshotSageText)
                                        .frame(minHeight: 44)
                                }.accessibilityIdentifier("social.savedDetails")
                            }
                        }
                        if !ticket.findings.recipes.isEmpty {
                            if !ticket.findings.cafes.isEmpty { section("Recipes", "book.closed") }
                            if choosingRecipes {
                                Text("Tap a name to check the details. Select the recipes you want to save.")
                                    .font(.callout).foregroundStyle(Color.roastBrown)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else if let warning = ticket.draftForConfirmation?.warnings.first {
                                Label(warning, systemImage: "pencil")
                                    .font(.callout).foregroundStyle(Color.roastBrown)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(ticket.findings.recipes) { recipe in
                                SocialRecipeCard(recipe: $ticket.findings.recipes.socialItem(recipe),
                                                 excluded: $ticket.excluded,
                                                 reviewed: $ticket.reviewed,
                                                 openedEditor: $openedRecipeEditor,
                                                 requiresReview: ticket.requiresRecipeReview(recipe),
                                                 confirmInFooter: ticket.captionForConfirmation?.id == recipe.id ||
                                                    ticket.draftForConfirmation?.id == recipe.id,
                                                 choosing: choosingRecipes,
                                                 showName: ticket.findings.recipes.count > 1 || !ticket.findings.cafes.isEmpty)
                            }
                        }
                        if !ticket.findings.cafes.isEmpty {
                            cafeSummary
                            ForEach(ticket.findings.cafes) { cafe in
                                SocialCafeCard(cafe: $ticket.findings.cafes.socialItem(cafe),
                                               excluded: $ticket.excluded,
                                               sign: signs[cafe.name],
                                               single: singleCafe != nil,
                                               searching: searching && cafe.awaitsLookup,
                                               manualSearch: !inExtension && cafe.name == "Choose a cafe",
                                               canLookup: { [id = ticket.id, revision = ticket.revision,
                                                             owner = request?.owner ?? ticket.owner] in
                                    guard !committing, receipt == nil, ticket.id == id, ticket.revision == revision,
                                          ticket.owner == owner, ticket.findings.cafes.contains(where: { $0.id == cafe.id }),
                                          let inbox = request?.inbox ?? RecipeInbox.shared else { return false }
                                    return (try? inbox.activeOwner()) == owner
                                }) {
                                    inspectedLocation = true
                                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                                        scroll.scrollTo(cafe.id, anchor: .center)
                                    }
                                }.id(cafe.id)
                            }
                        }
                    }
                }.padding(.horizontal, 18).padding(.vertical, 14)
                    .frame(maxWidth: 600, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .disabled(committing)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(noResult || receipt != nil ? .center : .top, for: .alignment)
            .background(Color.creamWhite)
            .navigationTitle("Mugshot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.creamWhite, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbar {
                if receipt == nil, !reading, !ticket.isFinished, !ticket.awaitingAssist, ticket.media == nil,
                   canDeferCaption ||
                   (addRecipe != nil && ticket.findings.recipes.isEmpty) ||
                   (findCafe != nil && ticket.findings.cafes.isEmpty) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            if canDeferCaption {
                                Button { submit(.review) } label: { Label("Keep for review", systemImage: "tray") }
                                    .accessibilityIdentifier("social.review")
                            }
                            if let addRecipe, ticket.findings.recipes.isEmpty {
                                Button { addRecipe(ticket) } label: { Label("Add recipe details", systemImage: "book.closed") }
                                    .accessibilityIdentifier("social.addRecipe")
                            }
                            if let findCafe, ticket.findings.cafes.isEmpty {
                                Button { findCafe(ticket) } label: { Label("Find a cafe", systemImage: "magnifyingglass") }
                                    .accessibilityIdentifier("social.findCafe")
                            }
                        } label: { Image(systemName: "ellipsis") }
                        .accessibilityLabel("More options").accessibilityIdentifier("social.more")
                        .disabled(committing)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel, action: close) {
                        Image(systemName: "xmark")
                    }.accessibilityLabel("Close").accessibilityIdentifier("social.close")
                }
            }
            .safeAreaInset(edge: .bottom) { actions }
            .task { await readPost() }
            .task(id: ticket.id) {
                guard ticket.action == .review, ticket.reviewed.isEmpty, ticket.completed.isEmpty,
                      ticket.findings.cafes.isEmpty, ticket.findings.recipes.count == 1,
                      let prior = ticket.findings.recipes.first, let inbox = RecipeInbox.shared else { return }
                let owner = ticket.owner
                let next = await Task.detached(priority: .utility) {
                    inbox.cachedCorrection(for: prior, owner: owner)
                }.value
                if let next, !Task.isCancelled, ticket.owner == owner, !committing, receipt == nil {
                    correction = (prior, next)
                }
            }
            .task(id: !reading && !committing && receipt == nil) {
                if !reading && !committing && receipt == nil { await lookup() }
            }
            .onChange(of: ticket.findings.recipes) { old, current in
                guard current.count > 1 else { return }
                // Preserve each serving's own dose and inclusion switch. An edit
                // to a batch belongs to its single shared definition.
                for recipe in current {
                    guard let previous = old.first(where: { $0.id == recipe.id }) else { continue }
                    for part in recipe.components where !previous.components.contains(part) {
                        for index in current.indices where current[index].id != recipe.id {
                            guard let j = current[index].components.firstIndex(where: { $0.id == part.id }) else { continue }
                            var copy = part
                            copy.included = current[index].components[j].included
                            if copy != current[index].components[j] {
                                ticket.findings.recipes[index].components[j] = copy
                            }
                        }
                    }
                }
            }
            .onDisappear { write?.cancel() }
            .task(id: searching) {
                guard searching else { return }
                do { try await Task.sleep(for: .milliseconds(1_300)) } catch { return }
                mayLeave = true
            }
        }
        .tint(Color.mugshotSageText)
        .foregroundStyle(Color.espressoBrown)
        .preferredColorScheme(.light)
    }

    private func section(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.headline).foregroundStyle(Color.mugshotSageText)
    }

    private var cafeSummary: some View {
        let included = ticket.findings.cafes.filter { !ticket.excluded.contains($0.id) }
        let pending = included.filter { $0.chosen == nil }.count
        return HStack(spacing: 8) {
            section("Want to Try", "bookmark")
            Spacer(minLength: 2)
            if searching {
                ProgressView().controlSize(.small).accessibilityLabel("Checking locations")
            } else if ticket.taggedPlaceToConfirm != nil {
                Text("Check the address").font(.footnote).foregroundStyle(Color.roastBrown)
            } else if pending > 0 && included.count > 1 {
                Text("\(included.count - pending) of \(included.count) selected")
                    .font(.footnote.monospacedDigit()).foregroundStyle(Color.roastBrown)
            } else if let place = included.first, pending == 1 {
                Text(place.hasAddressToReview ? "Check the address" : "Find the address")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
            } else {
                Text("\(included.count) selected").font(.footnote).foregroundStyle(Color.roastBrown)
            }
        }.padding(.top, 4)
    }

    private var sourceLabel: String {
        let author = ticket.findings.recipes.first?.creator.recipeTrim ?? ""
        let credit = ticket.creator ?? author
        return credit.isEmpty ? ticket.platform : "\(ticket.platform) · \(credit)"
    }

    private var heading: some View {
        Text(title).font(.system(.title, design: .serif, weight: .bold))
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("social.title")
    }

    @ViewBuilder private var original: some View {
        if !inExtension, let link = SocialPostLink(ticket.source) {
            Link(destination: link.url) {
                Label("Original", systemImage: "arrow.up.right").font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
        }
    }

    private var moment: SocialMugsy.Moment {
        if receipt == .queued || receipt == .saved { return .saved }
        if receipt != nil || ticket.isFinished { return .waiting }
        if reading { return .reading(activity) }
        if ticket.media != nil || ticket.findings.isEmpty { return .review }
        if searching { return .locating }
        if stage == .caption { return .watching }
        if request == nil { return .review }
        return ticket.findings.recipes.isEmpty ? .cafe : .recipe
    }

    @ViewBuilder private var header: some View {
        let image = cover ?? ticket.findings.recipes.first?.cover
        let artwork = ticket.findings.recipes.isEmpty ? "MugsyPoseGuide" : "MugsyPoseTasting"
        if receipt != nil || ticket.isFinished || ticket.findings.isEmpty || ticket.media != nil {
            VStack(spacing: 8) {
                if let image, !reading, receipt == nil {
                    SocialArtwork(cover: image, name: artwork).frame(width: 158, height: 158)
                } else {
                    SocialMugsy(moment: moment).frame(width: 190, height: 190)
                }
                Text(sourceLabel).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                heading
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
        } else {
            let cities = Set(ticket.findings.cafes.map(\.city))
            let featureCafe = singleCafe != nil && !textSize.isAccessibilitySize && heightClass != .compact
            let layout = featureCafe ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if let image {
                    SocialArtwork(cover: image, name: artwork).frame(width: 62, height: 62)
                } else {
                    let size: CGFloat = featureCafe ? 144 : 76
                    SocialMugsy(moment: moment).frame(width: size, height: size)
                }
                VStack(alignment: featureCafe ? .center : .leading, spacing: 4) {
                    if cities.count == 1, let city = cities.first, !city.isEmpty {
                        Text(city).font(.subheadline.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                    }
                    heading
                    Text(sourceLabel).font(.subheadline).foregroundStyle(Color.roastBrown)
                    if let cafe = ticket.taggedCafe {
                        Label(cafe.tag?.cityOnly == true ? "Location from \(ticket.platform)" : "Tagged on \(ticket.platform)",
                              systemImage: "mappin.and.ellipse")
                            .font(.footnote.weight(.medium)).foregroundStyle(Color.mugshotSageText)
                            .accessibilityIdentifier("social.taggedLocation")
                    }
                    if let stage {
                        HStack(spacing: 5) {
                            switch stage {
                            case .caption:
                                ProgressView().controlSize(.mini)
                                switch activity {
                                case .scanning:
                                    Text("Scanning the video")
                                case .frames(let done, let total):
                                    Text("Reading on-screen text · \((100 * done) / max(1, total))%")
                                        .monospacedDigit()
                                case .speech:
                                    Text("Checking the audio")
                                case .location:
                                    Text("Checking places")
                                default:
                                    Text("Checking video")
                                }
                            case .video:
                                Label("Video checked", systemImage: "film")
                            case .photos:
                                Label("Photos checked", systemImage: "photo.on.rectangle")
                            case .frames:
                                Label("Video frames checked", systemImage: "film")
                                    .accessibilityHint("Speech wasn’t available for this video.")
                            case .captionOnly:
                                if ticket.taggedCafe == nil {
                                    Label("From the caption", systemImage: "text.alignleft")
                                } else if ticket.taggedCafe?.tag?.cityOnly == true {
                                    Label("From the post · Video unavailable", systemImage: "text.alignleft")
                                }
                            case .details:
                                if ticket.findings.credit?.canonical.contains("/photo/") == true {
                                    Label("From photo descriptions", systemImage: "text.viewfinder")
                                } else {
                                    Label("Post details · Video unavailable", systemImage: "text.viewfinder")
                                }
                            case .partial:
                                Label("Partial read · Check details", systemImage: "exclamationmark.circle")
                            }
                        }
                        .font(.footnote.weight(.medium)).foregroundStyle(Color.mugshotSageText)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("social.readStatus")
                    }
                }
                if !featureCafe { Spacer(minLength: 0) }
            }
            .multilineTextAlignment(featureCafe ? .center : .leading)
            .frame(maxWidth: .infinity)
            if !inExtension { original }
            if receipt == nil, !ticket.source.isEmpty, !ticket.isFinished, ticket.action != .linkOnly {
                Text(socialCoverNotice).font(.footnote).foregroundStyle(Color.roastBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var savedItemRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ticket.savedItems) { item in
                let icon = item.kind == .cafe ? "bookmark" : item.kind == .drink ? "cup.and.saucer" : "drop"
                Label(item.name, systemImage: icon).font(.headline)
                ForEach(Array(item.parts.enumerated()), id: \.offset) { _, part in
                    Label(part, systemImage: "drop").font(.subheadline).padding(.leading, 24)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 12) {
            if receipt == .link {
                Label("Find the original under Saved links.", systemImage: "link")
            } else if ticket.isFinished || receipt == .saved || receipt == .existing {
                if ticket.savedItems.isEmpty {
                    let saved = ticket.completed.count
                    Label(saved > 1 ? "\(saved) saved privately in Mugshot" : "Saved privately in Mugshot",
                          systemImage: "checkmark.circle.fill")
                } else {
                    savedItemRows
                    Label("Private · Only you", systemImage: "lock")
                        .font(.caption.weight(.medium)).foregroundStyle(Color.mugshotSageText)
                }
            } else if inExtension && receipt == .queued {
                Text(queuedMessage).font(.callout)
                ForEach(ticket.findings.recipes.filter { ticket.selectedIDs.contains($0.id) }) { recipe in
                    Label(recipe.drink.name, systemImage: "book.closed").font(.headline)
                    ForEach(recipe.selected) { component in
                        Label(component.name, systemImage: "drop").font(.subheadline).padding(.leading, 24)
                    }
                }
                ForEach(ticket.findings.cafes.filter { ticket.selectedIDs.contains($0.id) }) { cafe in
                    Label(cafe.chosen?.name ?? cafe.name, systemImage: "bookmark").font(.headline)
                }
                if !ticket.pendingIDs.subtracting(ticket.selectedIDs).isEmpty {
                    Text("You can check the rest in Saved.").font(.callout)
                }
            } else {
                Label("Open Saved in Mugshot to review the details.", systemImage: "tray")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16).background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("social.receipt")
    }

    private var queuedMessage: String {
        if ticket.findings.recipes.isEmpty && count == 1 {
            return "Open Mugshot to add this cafe to Want to Try."
        }
        if ticket.findings.cafes.isEmpty && count == 1 {
            return "Open Mugshot to save this recipe to your private library."
        }
        return "Open Mugshot to finish saving your picks privately."
    }

    private var unavailable: some View {
        VStack(spacing: 16) {
            if stage == .frames {
                Text("We checked the video frames without a transcript. You can keep the link in Saved.")
                    .accessibilityIdentifier("social.noVideoMatch")
            } else if stage != nil {
                Text(!partialCheck
                     ? "Mugshot checked this post and couldn’t identify a cafe or drink recipe. You can keep the original in Saved."
                     : "We could only read part of this post. You can keep the link and come back to it in Saved.")
                    .accessibilityIdentifier("social.noVideoMatch")
            } else if lostConnection && canReadHere {
                Text("We couldn’t open the public post. Save the link and we’ll try again when you open Mugshot.")
                    .accessibilityIdentifier("social.deviceUnavailable")
            } else if lostConnection {
                Text("The paired Mac couldn’t finish reading this post. Save it now and Mugshot will try again when you open the app.")
            } else if ticket.unavailable {
                Text("Mugshot couldn’t get enough detail from this video to save a cafe or recipe.")
            } else if ticket.source.isEmpty {
                Text("We couldn’t find a cafe or a drink recipe in this file.")
            } else if ticket.previewStatus == .unavailable {
                Text(canReadHere ? "We couldn’t open the post. Your link is safe in Saved."
                     : "The preview didn’t open. Your link is safe in Saved.")
            } else if ticket.checkedPartOfLink {
                Text("We could only check part of the post. Your link is saved. You can try again.")
            } else if ticket.previewStatus == .noDetails {
                Text(canReadHere ? "We checked the post and couldn’t identify a cafe or recipe. Your link is in Saved."
                     : "The preview didn’t show enough to identify a cafe or recipe. Your link is in Saved.")
            } else if canReadHere {
                Text("Check this post for cafes and recipes. Your original link stays in Saved.")
            } else {
                Text(inExtension
                     ? "Open Mugshot later and we’ll check the preview for cafes and recipes. Either way, you’ll have the link."
                     : "We’ll check the preview for cafes and recipes and keep the link in Saved.")
            }
            if ticket.canCheckLink && stage == nil {
                Label((canReadHere ? "Checking the post connects to " : "Checking the preview connects to ") + ticket.platform + ".", systemImage: "globe")
                    .font(.footnote).foregroundStyle(Color.roastBrown)
            }
            original
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
            .padding(.horizontal, 8).foregroundStyle(Color.roastBrown)
    }

    private var canDeferCaption: Bool {
        ticket.revision == 0 && ticket.captionForConfirmation != nil
    }

    private var choosingRecipes: Bool {
        ticket.findings.draftSource != nil && !ticket.findings.incomplete &&
            ticket.findings.cafes.isEmpty && ticket.findings.recipes.count > 1 &&
            ticket.findings.recipes.allSatisfy { $0.warnings.count == 1 && $0.drink.hasMethod }
    }

    private var privateDestination: String {
        if reading { return canReadHere ? "Private · On this iPhone" : "Private · Paired Mac" }
        if choosingRecipes {
            return ticket.findings.recipes.allSatisfy(\.asComponent) ? "Private · Components" : "Private · Recipes"
        }
        guard let recipe = ticket.captionForConfirmation ?? ticket.draftForConfirmation else { return "Private · Only you" }
        if recipe.asComponent { return "Private · Components" }
        if let first = recipe.selected.first, recipe.selected.count == 1 {
            return "Private · Drink + " + first.name
        }
        return "Private · Recipes"
    }

    private func correctionMessage(_ update: SocialTicket) -> String {
        let before = ticket.senderRejections
        let after = update.senderRejections
        let recipes = after.recipes && !before.recipes
        let cafes = after.cafes && !before.cafes
        if recipes && !cafes && after.titleChecks == before.titleChecks {
            return "These instructions may be for something you can’t drink. Skip recipes from this post?"
        }
        if !recipes && !cafes {
            return "New details rule out a possible match. Skip that result and keep checking the rest?"
        }
        if !recipes {
            return "This share suggests the location isn’t a public cafe. Skip cafes from this post?"
        }
        return "New details in this share rule out possible cafe and recipe matches. Skip those results?"
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let problem {
                Text(problem).font(.callout).accessibilityIdentifier("social.issue")
            }
            if receipt == nil, let pendingCorrection {
                Button("Update check") {
                    guard !committing else { return }
                    committing = true
                    write = Task { await persist(pendingCorrection, action: .whenReady) }
                }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.updatePending")
                Button("Keep current check", action: close).frame(minHeight: 44)
            } else if receipt != nil || ticket.isFinished || ticket.awaitingAssist || ticket.media == .preview ||
                        (noResult && !ticket.canCheckLink) {
                Button("Done", action: close).buttonStyle(RecipeActionStyle())
            } else {
                Label(privateDestination, systemImage: "lock").font(.caption.weight(.medium))
                    .multilineTextAlignment(.center).lineLimit(2)
                if reading {
                    Button("Save when ready") { submit(.whenReady) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.delayed")
                } else if noResult && stage != nil {
                    if ticket.revision == 0 {
                        if partialCheck && canReadHere && ticket.canCheckLink {
                            Button("Save when ready") { submit(.whenReady) }.buttonStyle(RecipeActionStyle())
                                .accessibilityIdentifier("social.delayed")
                            Button("Keep just the link") { submit(.linkOnly) }.frame(minHeight: 44)
                                .accessibilityIdentifier("social.keep")
                        } else {
                            Button("Keep just the link") { submit(.linkOnly) }.buttonStyle(RecipeActionStyle())
                                .accessibilityIdentifier("social.keep")
                        }
                    } else {
                        Button("Done", action: close).buttonStyle(RecipeActionStyle())
                    }
                } else if noResult {
                    Button(ticket.revision == 0 ? "Save when ready" : canReadHere ? "Check again" : "Check preview") { submit(.whenReady) }
                        .buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.checkPreview")
                    if ticket.revision == 0 {
                        Button("Keep just the link") { submit(.linkOnly) }.frame(minHeight: 44)
                            .accessibilityIdentifier("social.keep")
                    }
                } else if delayed {
                    Button("Save when ready") { submit(.whenReady) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.delayed")
                } else if let place = ticket.taggedPlaceToConfirm {
                    Button("Confirm & save to Want to Try") {
                        submit(.selection, confirmingPlace: place)
                    }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.confirmPlace")
                    if canFinishLater {
                        Button("Save when ready") { submit(.whenReady) }.frame(minHeight: 44)
                            .accessibilityIdentifier("social.delayed")
                    } else if ticket.revision == 0 {
                        Button("Keep for review") { submit(.review) }.frame(minHeight: 44)
                            .accessibilityIdentifier("social.review")
                    }
                } else if let recipe = ticket.captionForConfirmation ?? (canFinishLater ? nil : ticket.draftForConfirmation) {
                    Button(recipe.selected.isEmpty ? "Confirm & save" :
                           (recipe.selected.count == 1 ? "Confirm & save both" : "Confirm & save all")) {
                        submit(.selection, confirming: recipe.id)
                    }.buttonStyle(RecipeActionStyle()).accessibilityIdentifier("social.confirmRecipe")
                    if canFinishLater {
                        Button("Save when ready") { submit(.whenReady) }.frame(minHeight: 44)
                            .accessibilityIdentifier("social.delayed")
                    } else if ticket.draftForConfirmation != nil && ticket.revision == 0 {
                        Button("Keep for review") { submit(.review) }.frame(minHeight: 44)
                            .accessibilityIdentifier("social.review")
                    }
                } else if canFinishLater {
                    Button("Save when ready") { submit(.whenReady) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.delayed")
                } else if count > 0 {
                    Button(saveLabel) { submit(.selection) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.save")
                } else if searching {
                    ProgressView("Checking locations…").frame(minHeight: 44)
                } else if !ticket.pendingIDs.isEmpty && ticket.revision == 0 {
                    Button("Keep for review") { submit(.review) }.buttonStyle(RecipeActionStyle())
                        .accessibilityIdentifier("social.review")
                } else {
                    Button("Close", action: close).buttonStyle(RecipeActionStyle(primary: false))
                }
            }
        }
        .disabled(committing)
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Color.creamWhite)
    }

    private var saveLabel: String {
        let recipes = ticket.findings.recipes.filter { ticket.selectedIDs.contains($0.id) }
        if choosingRecipes && !recipes.isEmpty {
            let noun = recipes.allSatisfy(\.asComponent) ? "component" : "recipe"
            return "Confirm & save \(count) \(noun)\(count == 1 ? "" : "s")"
        }
        if recipes.isEmpty { return count == 1 ? "Save to Want to Try" : "Save \(count) cafes" }
        if recipes.count < count { return count == 2 ? "Save both" : "Save \(count) items" }
        if let first = recipes.first, recipes.count == 1 {
            if first.asComponent { return "Save to Components" }
            if first.selected.count > 1 { return "Save all \(first.selected.count + 1) to Recipes" }
            return first.selected.count == 1 ? "Save both to Recipes" : "Save to Recipes"
        }
        return "Save \(recipes.count) recipes"
    }

    private func mayDeliver(_ original: SocialTicket, from request: SocialPostRequest) async -> Bool {
        guard await Self.mayApplyRead(original, after: committing ? write : nil, current: {
            !committing && receipt == nil ? ticket : nil
        }) else { return false }
        guard (try? request.inbox.activeOwner()) == original.owner else {
            close()
            return false
        }
        return true
    }

    private func readPost() async {
        guard reading, let request, !Task.isCancelled else { return }
        feedback.begin()?.play(isEnabled: active)
        var activeRead = ticket
        do {
            let first = try await request.resolve(activeRead, wait: 12) { step in
                guard reading, !committing, receipt == nil, !Task.isCancelled else { return }
                activity = step
            }
            guard await mayDeliver(activeRead, from: request) else { return }
            reading = false
            guard let first else { return }
            ticket = first.ticket
            stage = first.reading?.stage
            signs = first.reading?.signs ?? [:]
            feedback.discovery(hasResult: !ticket.findings.isEmpty && !ticket.isFinished)?.play(isEnabled: active)
            guard stage == .caption else { return }
            initialCaption = first.ticket
            activeRead = first.ticket
            // Leave the first results interactive while the reader checks the
            // actual film. Never replace an open editor or a branch selection.
            let full = try await request.resolve(first.ticket, wait: 30, finalOnly: true) { step in
                guard stage == .caption, !committing, receipt == nil, !Task.isCancelled else { return }
                activity = step
            }
            guard await mayDeliver(activeRead, from: request) else { return }
            guard let checked = full?.reading else {
                ticket.finalReadUnavailable()
                stage = .partial
                return
            }
            signs = checked.signs
            stage = checked.stage
            let previousCount = ticket.findings.cafes.count
            ticket.checkVideo(checked, against: first.ticket, keepOrder: inspectedLocation,
                              keepRecipeCard: openedRecipeEditor)
            feedback.discovery(hasResult: !ticket.findings.isEmpty && !ticket.isFinished)?.play(isEnabled: active)
            if previousCount != ticket.findings.cafes.count || ticket.needsLookup { await lookup() }
        } catch {
            guard await mayDeliver(activeRead, from: request), ticket.retainVerifiedIdentity(from: error) else { return }
            if stage == .caption {
                ticket.finalReadUnavailable()
                stage = .partial
            } else { lostConnection = true }
            reading = false
        }
    }

    private func lookup() async {
        guard ticket.needsLookup, ticket.revision == 0 || (stage != nil && ticket.taggedCafe != nil),
              !searching, !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        let ticketID = ticket.id
        // A caption already supplied by the sender may have no remote
        // request. Its directory queries still belong to the active owner.
        let owner = request?.owner ?? ticket.owner
        guard let inbox = request?.inbox ?? RecipeInbox.shared else { return }
        func ownerActive() -> Bool {
            ticket.owner == owner && (try? inbox.activeOwner()) == owner
        }
        var failed = false
        await SocialMapLookup.lookupPending(current: {
            ticket.id == ticketID && !committing && receipt == nil && ownerActive() ? ticket.findings.cafes : []
        }, search: { query in
            guard ownerActive() else { throw RecipeImportError.changedAccount }
            return try await SocialMapLookup.search(query)
        }) { clue, hits in
            guard ticket.id == ticketID, !committing, receipt == nil, ownerActive() else { return false }
            guard let index = ticket.findings.cafes.firstIndex(of: clue) else { return true }
            if let hits {
                ticket.findings.cafes[index].resolve(hits)
            } else {
                failed = true
                problem = "Couldn’t check every location. Choose a place or keep it for review."
            }
            return true
        }
        if ticket.id == ticketID, !Task.isCancelled, !committing, receipt == nil, ownerActive() {
            ticket.combineCafeMatches()
            ticket.needsLookup = failed
        }
    }

    private func submit(_ action: SocialTicket.Action, confirming recipe: UUID? = nil,
                        confirmingPlace place: SocialMapPlace? = nil) {
        guard !committing, receipt == nil else { return }
        var next = ticket
        if let place {
            guard action == .selection, next.taggedPlaceToConfirm == place else { return }
            next.confirmTaggedPlace(place)
        } else if let recipe {
            guard action == .selection else { return }
            if next.draftForConfirmation?.id == recipe { next.confirmDraft(recipe) }
            else if next.captionForConfirmation?.id == recipe {
                next.confirmCaption(recipe, checking: stage == .caption ? initialCaption?.captionForConfirmation : nil)
            } else { return }
        } else if action == .linkOnly, stage != nil, next.canCheckLink {
            next.keepCheckedLink(incomplete: partialCheck)
        } else if action == .whenReady && next.canCheckLink { next.requestPreview() }
        else if action == .whenReady && stage == .caption && request?.onDevice == true {
            next.saveWhenReady(continuing: initialCaption)
        }
        else { next.confirm(action) }
        if SocialTicket.analysisPilot && next.mayRequestAnalysis && assist && action == .whenReady {
            next.requestAnalysis = true
        }
        guard next.action == action else { return }
        if next.media == .preview || next.checkingConfirmedRecipe {
            next.sharedReadSession = request?.sharedSession
            if canReadHere { next.readOnDevice = true }
        }
        committing = true
        write = Task { await persist(next, action: action) }
    }

    private func persist(_ next: SocialTicket, action: SocialTicket.Action) async {
        defer { committing = false }
        do {
            try Task.checkCancellation()
            let accepted = try await save(next)
            guard !Task.isCancelled else { return }
            SocialShareFeedback.accepted(action, current: accepted.id == next.id)?.play(isEnabled: active)
            if action == .whenReady && accepted.id == next.id {
                receipt = .queued
                close()
                return
            }
            problem = nil
            // The accepted value includes the explicit confirmation and can
            // also be an existing receipt from a concurrent share.
            ticket = accepted
            if accepted.id != next.id {
                receipt = accepted.isFinished ? .existing : .pending
            } else if action == .linkOnly {
                receipt = .link
            } else if inExtension {
                receipt = action == .review ? .review : .queued
            } else {
                receipt = accepted.isFinished ? .saved : .partial
            }
            committing = false
            if inExtension && !voiceOver {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                if !Task.isCancelled { close() }
            }
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            MugshotHaptic.warning.play(isEnabled: active)
            problem = pendingCorrection == nil ? "Couldn’t keep this import. Your changes are still here. Try again." :
                "Couldn’t update this check. Open Saved in Mugshot to see its latest details."
        }
    }
}

private struct SocialArtwork: View {
    let cover: Data?
    let name: String
    var body: some View {
        Group {
            if let cover, let photo = UIImage(data: cover) {
                Image(uiImage: photo).resizable().scaledToFill()
            } else if let path = Bundle.main.path(forResource: name, ofType: "png"),
                      let image = UIImage(contentsOfFile: path) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(name).resizable().scaledToFit()
            }
        }.clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
    }
}

private struct SocialSelection: View {
    let id: UUID
    let label: String
    @Binding var excluded: Set<UUID>

    var body: some View {
        Button {
            MugshotHaptic.selection.play()
            if excluded.contains(id) { excluded.remove(id) } else { excluded.insert(id) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: excluded.contains(id) ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(Color.mugshotSageText)
                Text(label).font(.headline).multilineTextAlignment(.leading)
                Spacer()
            }.frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(excluded.contains(id) ? "Not selected" : "Selected")
    }
}

private struct SocialRecipeCard: View {
    @Binding var recipe: RecipeImport
    @Binding var excluded: Set<UUID>
    @Binding var reviewed: Set<UUID>
    @Binding var openedEditor: Bool
    let requiresReview: Bool
    let confirmInFooter: Bool
    let choosing: Bool
    let showName: Bool
    var showFullRecipe = false
    @State private var expanded: Bool?
    @State private var inspecting = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var showAmounts: Bool {
        expanded ?? (showFullRecipe || requiresReview ||
                     (!showName && recipe.drink.items.count <= 6 && recipe.drink.steps.count <= 3))
    }

    private var summary: String {
        let count = recipe.drink.items.count, steps = recipe.drink.steps.count
        return "\(count) \(count == 1 ? "ingredient" : "ingredients") · \(steps) \(steps == 1 ? "step" : "steps")"
    }

    private var recipeChoice: some View {
        HStack(spacing: 6) {
            let selected = reviewed.contains(recipe.id)
            Button {
                MugshotHaptic.selection.play()
                if selected { reviewed.remove(recipe.id) } else { reviewed.insert(recipe.id) }
            } label: {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2).foregroundStyle(Color.mugshotSageText)
                    .frame(width: 44, height: 48).contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(!recipe.canSave)
                .accessibilityLabel("Select " + recipe.drink.name)
                .accessibilityValue(selected ? "Selected" : "Not selected")
                .accessibilityIdentifier("social.selectRecipe")
            Button {
                inspecting.toggle()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(recipe.drink.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                        Text(summary).font(.subheadline).foregroundStyle(Color.roastBrown)
                        if let component = recipe.selected.first {
                            Label(component.name, systemImage: "drop").font(.footnote.weight(.medium))
                                .foregroundStyle(Color.mugshotSageText)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: inspecting ? "chevron.up" : "chevron.down").font(.subheadline)
                }.multilineTextAlignment(.leading).frame(minHeight: 48).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityValue(inspecting ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("social.showRecipe")
        }.padding(.leading, -8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if choosing {
                recipeChoice
                if inspecting { Divider() }
            } else if showName {
                SocialSelection(id: recipe.id, label: recipe.drink.name, excluded: $excluded)
            }
            if !excluded.contains(recipe.id) && (!choosing || inspecting) {
                HStack {
                    Text("Ingredients & steps").font(.headline)
                    Spacer()
                    NavigationLink {
                        RecipePortionEditor(part: $recipe.drink)
                            .onAppear { openedEditor = true }
                    } label: {
                        Text("Edit").font(.subheadline.bold()).frame(minWidth: 44, minHeight: 44)
                    }.accessibilityIdentifier("social.recipe.edit")
                }
                DisclosureGroup(isExpanded: Binding(get: { showAmounts },
                                                     set: { expanded = $0 })) {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(recipe.drink.items) { ingredient in
                            let row = typeSize.isAccessibilitySize
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                            row {
                                Text(ingredient.name).frame(maxWidth: .infinity, alignment: .leading)
                                if SocialRecipeDrafts.isMissingNumber(ingredient) {
                                    Text("Unclear (\(ingredient.unit))")
                                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.roastBrown)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .accessibilityLabel("Amount unclear, measured in \(ingredient.unit)")
                                } else if !ingredient.quantity.isEmpty {
                                    Text(ingredient.quantity).fontWeight(.semibold)
                                        .foregroundStyle(Color.mugshotSageText).layoutPriority(1)
                                }
                            }.accessibilityElement(children: .combine)
                        }
                        if let tools = recipe.drink.tools { Text("Use " + tools.joined(separator: ", ")).font(.callout) }
                        if !recipe.drink.steps.isEmpty { Divider() }
                        ForEach(Array(recipe.drink.steps.enumerated()), id: \.offset) { index, text in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(index + 1)").font(.footnote.bold()).foregroundStyle(Color.mugshotSageText)
                                Text(text).font(.callout)
                            }.accessibilityElement(children: .combine)
                        }
                        if let choices = recipe.drink.alternatives {
                            Text("Variations").font(.headline)
                            ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in Text(choice) }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(summary)
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.roastBrown)
                        .frame(minHeight: 44)
                }.accessibilityIdentifier("social.amounts")
                if !recipe.components.isEmpty {
                    Text("Save with this drink").font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.roastBrown).padding(.top, 4)
                }
                ForEach(recipe.components) { component in
                    let part = $recipe.components.socialItem(component)
                    HStack(spacing: 8) {
                        SocialArtwork(cover: nil, name: "MugsyPoseTasting")
                            .frame(width: 48, height: 48)
                        NavigationLink {
                            RecipePortionEditor(part: part)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(component.name).font(.headline).multilineTextAlignment(.leading)
                                let use = recipe.drink.items.first { $0.componentID == component.id }?.quantity ?? ""
                                    Text(use.isEmpty ? "Reusable component" : "\(use) in the drink")
                                    .font(.caption).foregroundStyle(Color.roastBrown)
                                if !component.yield.isEmpty {
                                    Text("Makes " + component.yield).font(.caption).foregroundStyle(Color.roastBrown)
                                }
                                if let tools = component.tools, !tools.isEmpty {
                                    Text("Use " + tools.joined(separator: ", ")).font(.caption).foregroundStyle(Color.roastBrown)
                                }
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }.buttonStyle(.plain)
                        if showFullRecipe && recipe.drink.items.contains(where: { $0.componentID == component.id }) {
                            Image(systemName: "link").foregroundStyle(Color.mugshotSageText)
                                .accessibilityLabel("Included with this recipe")
                        } else {
                            Toggle("Save " + component.name, isOn: part.included)
                                .labelsHidden().frame(minHeight: 44)
                        }
                    }
                    .padding(10).background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 14))
                }
                if requiresReview && !confirmInFooter && !choosing {
                    ForEach(Array(recipe.warnings.enumerated()), id: \.offset) { _, warning in
                        Text(warning).font(.callout).foregroundStyle(Color.roastBrown)
                    }
                    Button {
                        MugshotHaptic.selection.play()
                        if reviewed.contains(recipe.id) { reviewed.remove(recipe.id) }
                        else { reviewed.insert(recipe.id) }
                    } label: {
                        Label("I checked these details", systemImage: reviewed.contains(recipe.id) ? "checkmark.circle.fill" : "circle")
                            .frame(minHeight: 44)
                    }.disabled(!recipe.canSave).accessibilityIdentifier("social.reviewed")
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.mugshotLine))
        .onChange(of: recipe.drink) { _, _ in reviewed.remove(recipe.id) }
        .onChange(of: recipe.components) { _, _ in reviewed.remove(recipe.id) }
    }
}

private extension SocialCafe {
    var displayName: String {
        if let chosen { return chosen.name }
        if let taggedMatch { return taggedMatch.name }
        if choices.count == 1, let first = choices.first, first.name.placeWords == name.placeWords {
            return first.name
        }
        return name
    }
}

private struct SocialCafeCard: View {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var cafe: SocialCafe
    @Binding var excluded: Set<UUID>
    let sign: String?
    let single: Bool
    let searching: Bool
    let manualSearch: Bool
    let canLookup: @MainActor () -> Bool
    let reveal: () -> Void
    @State private var expanded = false
    @State private var sawChoices = false
    @State private var editing = false
    @State private var search = ""
    private struct ManualSearch: Equatable {
        let query: String
        let snapshot: SocialCafe
    }

    @State private var pendingSearch: ManualSearch?
    private var looking: Bool { pendingSearch != nil }
    @State private var message: String?

    @State private var firstChoice: String?
    @State private var checkedBranches: SocialCafe?

    private var branchRequest: SocialCafe? {
        // A save disables the sheet. If persistence fails, re-enabling it
        // restarts any branch check interrupted by that save.
        guard isEnabled, SocialDeviceReader.enabled, !skipped, !editing, !looking,
              expanded || sign != nil, cafe.branchAnchor != nil else { return nil }
        return cafe
    }

    // Once expanded, append any later addresses without moving a button
    // under the person's finger. The next expansion can lead with the match.
    private var orderedChoices: [SocialMapPlace] {
        if let alternative = cafe.differentDistrict, cafe.choices.isEmpty { return [alternative] }
        guard let first = cafe.choices.first(where: { $0.id == firstChoice }) else { return cafe.choices }
        return [first] + cafe.choices.filter { $0.id != first.id }
    }

    private var skipped: Bool { excluded.contains(cafe.id) }
    private var selected: Bool { cafe.chosen != nil && !skipped }
    private var location: String {
        if skipped { return "Skipped" }
        if let place = cafe.chosen { return place.address }
        if cafe.differentDistrict != nil { return "Check the neighborhood" }
        if searching { return "Checking location…" }
        if let place = cafe.addressForConfirmation { return place.address }
        if let place = cafe.branchMatching(sign), let street = place.address.split(separator: ",").first {
            return "Review \(street)"
        }
        if let branchRequest, checkedBranches != branchRequest { return "Checking other branches…" }
        if sign != nil, cafe.branchAnchor != nil { return "Check the branch" }
        if cafe.choices.count > 1 { return "Choose from \(cafe.choices.count) locations" }
        if cafe.choices.count == 1 { return expanded ? "Check the address below" : "Confirm location" }
        if !manualSearch { return "Address unconfirmed" }
        if let tag = cafe.tag, !tag.street.isEmpty {
            return [tag.street, cafe.area, cafe.city].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        let context = [cafe.area, cafe.city].filter { !$0.isEmpty }.joined(separator: ", ")
        return context.isEmpty ? "Find a location" : "Find in \(context)"
    }

    private func toggleDetails() {
        if expanded {
            pendingSearch = nil
            editing = false
            expanded = false
        } else {
            firstChoice = cafe.chosen?.id ?? cafe.branchMatching(sign)?.id
            expanded = true
            if manualSearch, !cafe.hasAddressToReview && !searching { startEditing() }
        }
    }

    private func startEditing() {
        search = cafe.name == "Choose a cafe" ? "" : cafe.query
        editing = true
        message = nil
    }

    private func toggleSelection() {
        MugshotHaptic.selection.play()
        if skipped { excluded.remove(cafe.id) } else { excluded.insert(cafe.id) }
        if expanded { toggleDetails() }
    }

    var body: some View {
        let snapshot = branchRequest
        let signMatch = cafe.branchMatching(sign)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Button(action: toggleDetails) {
                    HStack(alignment: .center, spacing: 12) {
                        Image(systemName: "cup.and.saucer")
                            .font(.title3).foregroundStyle(Color.roastBrown)
                            .frame(width: 46, height: 50)
                            .background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cafe.displayName).font(.headline)
                            if !single, !skipped, let taggedName = cafe.distinctTaggedName {
                                Text("Tagged as \(taggedName)")
                                    .font(.subheadline).foregroundStyle(Color.roastBrown)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if !skipped, cafe.taggedMatch != nil {
                                Text(cafe.tag?.cityOnly == true
                                     ? (cafe.tag?.street.isEmpty == true ? "Apple Maps · Name and city match" : "Apple Maps · Matches the caption")
                                     : "Apple Maps · Matches the tagged address")
                                    .font(.footnote).foregroundStyle(Color.roastBrown)
                            }
                            if !cafe.tip.isEmpty && !skipped {
                                Text(cafe.tip).font(.subheadline).foregroundStyle(Color.roastBrown)
                                    .lineLimit(expanded ? nil : 2).fixedSize(horizontal: false, vertical: true)
                            }
                            if let sign, !skipped {
                                Label(sign, systemImage: "film")
                                    .accessibilityLabel("From the video, " + sign)
                                    .font(.footnote).foregroundStyle(Color.roastBrown)
                            }
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(location).font(.footnote.weight(.medium))
                                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2.bold()).accessibilityHidden(true)
                            }.foregroundStyle(Color.mugshotSageText)
                        }
                        Spacer(minLength: 0)
                    }.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .multilineTextAlignment(.leading)
                .accessibilityIdentifier("social.placeDetails")
                .accessibilityHint(expanded ? "Hide locations" : "Show locations")
                if !single, !skipped, cafe.chosen == nil, let offered = cafe.addressForConfirmation {
                    Button {
                        MugshotHaptic.selection.play()
                        cafe.choose(offered)
                        if expanded { toggleDetails() }
                    } label: {
                        Image(systemName: "circle")
                            .font(.title2).foregroundStyle(Color.mugshotSageText)
                            .frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Select \(offered.name), \(offered.address)")
                    .accessibilityIdentifier("social.acceptPlace")
                } else if cafe.chosen != nil || skipped {
                    Button(action: toggleSelection) {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(Color.mugshotSageText)
                            .frame(width: 44, height: 48).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(cafe.chosen?.name ?? cafe.name)
                    .accessibilityValue(selected ? "Selected" : "Skipped")
                    .accessibilityIdentifier("social.togglePlace")
                }
            }
            if expanded {
                Divider()
                if let area = cafe.differentDistrict?.district, !cafe.area.isEmpty {
                    Label("The post says \(cafe.area). Apple Maps lists \(area).", systemImage: "map")
                        .font(.footnote).foregroundStyle(Color.roastBrown)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(orderedChoices) { choice in
                    Button {
                        MugshotHaptic.selection.play()
                        cafe.choose(choice)
                        excluded.remove(cafe.id)
                        toggleDetails()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: cafe.chosen == choice ? "checkmark.circle.fill" : "circle")
                            VStack(alignment: .leading, spacing: 3) {
                                if choice.id == signMatch?.id {
                                    Label("Matches the sign", systemImage: "film")
                                        .font(.caption.weight(.semibold)).foregroundStyle(Color.mugshotSageText)
                                }
                                Text(choice.name).font(.callout.bold())
                                Text(choice.address).font(.footnote).foregroundStyle(Color.roastBrown)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .contentShape(Rectangle())
                    }.multilineTextAlignment(.leading).accessibilityIdentifier("social.placeOption")
                }
                if manualSearch && editing {
                    HStack {
                        TextField("Cafe and city", text: $search)
                            .submitLabel(.search).onSubmit(find)
                            .accessibilityIdentifier("social.placeQuery")
                        Button("Search", action: find).frame(minWidth: 44, minHeight: 44)
                            .disabled(looking || search.recipeTrim.isEmpty)
                    }.padding(.horizontal, 10).background(Color.creamWhite, in: RoundedRectangle(cornerRadius: 12))
                    if looking { ProgressView("Looking up the address…") }
                    if let message { Text(message).font(.footnote) }
                }
                HStack {
                    if manualSearch && !editing {
                        Button("Search Maps", action: startEditing).frame(minHeight: 44)
                    }
                    Spacer(minLength: 4)
                    Button(skipped ? "Include for review" : "Skip this cafe", action: toggleSelection)
                        .frame(minHeight: 44).accessibilityIdentifier("social.skipPlace")
                }.font(.subheadline.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 12)
        .background(Color.foamWhite, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.mugshotLine))
        .task(id: snapshot) {
            guard let snapshot, checkedBranches != snapshot else { return }
            let places = await SocialMapLookup.otherBranches(for: snapshot) {
                branchRequest == snapshot && canLookup()
            }
            guard !Task.isCancelled, branchRequest == snapshot, canLookup() else { return }
            checkedBranches = snapshot
            cafe.includeBranches(places, for: snapshot)
        }
        .onAppear { if manualSearch && cafe.choices.isEmpty { expanded = true; startEditing() } }
        .onChange(of: cafe.hasAddressToReview, initial: true) { _, available in
            guard (single || !manualSearch), available, !sawChoices else { return }
            sawChoices = true
            if !editing, !skipped, cafe.addressForConfirmation == nil {
                expanded = true
            }
        }
        .onChange(of: expanded) { _, visible in
            if visible { reveal() }
        }
        .task(id: isEnabled ? pendingSearch : nil) {
            if isEnabled, let pendingSearch { await perform(pendingSearch) }
        }
        .onChange(of: search) { _, text in
            if pendingSearch?.query != text {
                pendingSearch = nil
                message = nil
            }
        }
        .onChange(of: cafe) { _, row in
            if let pendingSearch, pendingSearch.snapshot != row { self.pendingSearch = nil }
        }
        .onDisappear { pendingSearch = nil }
    }

    private func find() {
        guard !search.recipeTrim.isEmpty, !looking else { return }
        message = nil
        pendingSearch = ManualSearch(query: search, snapshot: cafe)
    }

    private func perform(_ lookup: ManualSearch) async {
        func current() -> Bool {
            editing && expanded && pendingSearch == lookup && search == lookup.query &&
                cafe == lookup.snapshot && canLookup()
        }
        defer {
            if !Task.isCancelled, pendingSearch == lookup { pendingSearch = nil }
        }
        do {
            let places = try await SocialMapLookup.searchIfCurrent(lookup.query, current: current)
            guard !Task.isCancelled, current() else { return }
            if !places.isEmpty { cafe.differentDistrict = nil }
            if let selected = cafe.chosen, !places.contains(selected) {
                cafe.choices = [selected] + Array(places.prefix(11))
            } else {
                cafe.choices = places
            }
            message = places.isEmpty ? "No match yet. Try a street or neighborhood." : nil
        } catch {
            guard !Task.isCancelled, current() else { return }
            message = "Apple Maps couldn’t check that location. Try again."
        }
    }
}

#endif
