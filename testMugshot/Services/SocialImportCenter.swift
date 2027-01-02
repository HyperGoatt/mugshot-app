#if DEBUG
import Combine
import Foundation

/// The extension records intent. Only the owning foreground app can file
/// items, and every async result must match the current owner and revision.
@MainActor
final class SocialImportCenter: ObservableObject {
    typealias Search = @MainActor (String) async throws -> [SocialMapPlace]
    typealias Sync = @MainActor (Cafe, UUID) async throws -> Void
    typealias ReadMovie = (URL, Bool) async throws -> SocialMovieReader.Result
    typealias ReadPreview = @MainActor (SocialPostLink) async throws -> SocialFindings
    typealias ReadResult = (ticket: SocialTicket, rejected: SocialReader.Rejections)
    typealias ReadPost = @MainActor (SocialTicket, RecipeInbox, TimeInterval, SocialDeviceReader.Progress?) async throws -> ReadResult?

    static let shared: SocialImportCenter = {
        let inbox = RecipeInboxCoordinator.shared.socialInbox
        #if targetEnvironment(simulator)
        if MugshotLaunchEnvironment.isUITesting,
           ProcessInfo.processInfo.arguments.contains("--ui-testing-empty-post-preview") {
            return SocialImportCenter(inbox: inbox, readPreview: { _ in
                try await Task.sleep(for: .seconds(2))
                return .init()
            })
        }
        #endif
        return SocialImportCenter(inbox: inbox)
    }()
    @Published private(set) var tickets: [SocialTicket] = []
    @Published private(set) var issue: String?
    @Published private(set) var newlyFiled: [SocialTicket.SavedItem] = []

    func dismissNewSaves() { newlyFiled.removeAll() }

    private func announce(_ saved: SocialTicket, since prior: [SocialTicket.SavedItem]) {
        guard saved.owner == owner?.defaultsComponent else { return }
        let known = Set((prior + newlyFiled).map(\.id))
        let added = saved.savedItems.filter { !known.contains($0.id) }
        if !added.isEmpty { newlyFiled.append(contentsOf: added) }
    }
    @Published private(set) var owner: LocalAccountScope?
    @Published private(set) var processing: Set<UUID> = []
    @Published private(set) var activity: [UUID: SocialDeviceReader.Activity] = [:]

    private let inbox: RecipeInbox?
    private let store: HomeRecipeWorkspaceStore
    private let data: DataManager
    private let search: Search
    private let sync: Sync
    private let readMovie: ReadMovie
    private let readPreview: ReadPreview
    private let readPost: ReadPost
    // A pause belongs to one exact revision in the current activation.
    // A later edit or a second share may have already finished the read.
    private var interrupted: [UUID: Int] = [:]
    @Published private(set) var preference = SocialAssistState()
    @Published private(set) var changingPreference = false
    @Published private(set) var assistIssue: String?
    private let jobs: SocialAssistClient
    private var polling: Task<Void, Never>?
    private var pollDelay = 2
    private var passRenewal: Task<Void, Never>?

    private func prepareSheetAccess() {
        guard SocialTicket.analysisPilot, self === SocialImportCenter.shared else { return }
        passRenewal?.cancel()
        passRenewal = nil
        guard let owner, let actor = owner.userID, let inbox, store.scope == owner,
              let version = try? inbox.assistPreference(owner.defaultsComponent).version else {
            SocialSheetPass.clear()
            return
        }
        if let pass = SocialSheetPass.current(), pass.permits(actor, version),
           pass.expires > Date().timeIntervalSince1970 + 43_200 { return }
        passRenewal = Task { [weak self] in
            guard let grant = try? await SocialAssistClient.renewSheetAccess(owner: actor, version: version),
                  let self, !Task.isCancelled, self.owner == owner, store.scope == owner,
                  (try? inbox.assistPreference(owner.defaultsComponent).version) == version else { return }
            try? grant.store()
        }
    }
    private let analysis: SocialAnalysisClient
    private var generation = UUID()
    private var work: Task<Void, Never>?
    private var rescanAfterWork = false

    init(inbox: RecipeInbox? = .shared, store: HomeRecipeWorkspaceStore? = nil,
         data: DataManager = .shared, search: @escaping Search = SocialMapLookup.search,
         sync: @escaping Sync = SocialCafeSync.submit, readMovie: @escaping ReadMovie = SocialMovieReader.read,
         readPreview: @escaping ReadPreview = SocialPreviewReader.read,
         readPost: @escaping ReadPost = { ticket, inbox, wait, progress in
             guard let result = try await SocialPostRequest(ticket, inbox: inbox)?
                 .resolve(ticket, wait: wait, progress: progress) else { return nil }
             return (result.ticket, result.reading?.rejected ?? .init())
         }, analysis: SocialAnalysisClient = .configured, jobs: SocialAssistClient = .configured) {
        self.inbox = inbox
        self.store = store ?? .shared
        self.data = data
        self.search = search
        self.sync = sync
        self.readMovie = readMovie
        self.readPreview = readPreview
        self.readPost = readPost
        self.analysis = analysis
        self.jobs = jobs
    }

    func activate(_ next: LocalAccountScope?) {
        // Cold launch and foreground activation can announce the same owner
        // several times. Keep the in-flight check and drain any later arrivals
        // once. Explicit edits, removal or an owner change still invalidate it.
        if let next, next == owner, store.scope == next, work != nil {
            rescanAfterWork = true
            return
        }
        interrupted.removeAll()
        if next != owner {
            if self === SocialImportCenter.shared { SocialPosterGallery.shared.clear() }
            if owner?.userID != nil, SocialTicket.analysisPilot { jobs.cancelTransfer(nil) }
            pollDelay = 2
            preference = .init()
            assistIssue = nil
            owner = next
            tickets = []
            dismissNewSaves()
            issue = nil
            let prefix = "--connect-social-reader="
            if let next, let inbox,
               let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }),
               self === SocialImportCenter.shared,
               let id = UUID(uuidString: String(argument.dropFirst(prefix.count))) {
                _ = try? inbox.acceptReader(id, owner: next.defaultsComponent)
            }
        }
        prepareSheetAccess()
        refresh()
    }

    func refresh() {
        polling?.cancel()
        polling = nil
        work?.cancel()
        work = nil
        rescanAfterWork = false
        generation = UUID()
        processing = []
        activity = [:]
        guard let owner, let inbox, store.scope == owner else { return }
        preference = (try? inbox.assistPreference(owner.defaultsComponent)) ?? .init()
        let key = generation
        work = Task { [weak self] in
            guard let self, self.generation == key else { return }
            defer {
                if self.generation == key {
                    self.work = nil
                    self.pollIfNeeded()
                }
            }
            await self.retryRevocation(for: owner, inbox: inbox)
            repeat {
                self.rescanAfterWork = false
                await self.resume(owner: owner, inbox: inbox, key: key)
            } while self.rescanAfterWork && self.active(owner, key, inbox)
        }
    }

    func finishCurrentWork() async { await work?.value }

    func canRetry(_ ticket: SocialTicket) -> Bool {
        let paused = ticket.media == .preview && ticket.readOnDevice == true &&
            ticket.action == .whenReady && interrupted[ticket.id] == ticket.revision
        return (ticket.waitingForConnection || paused) && !processing.contains(ticket.id) &&
            ticket.owner == owner?.defaultsComponent && store.scope == owner && tickets.contains(ticket)
    }

    func retry(_ ticket: SocialTicket) {
        guard canRetry(ticket) else { return }
        interrupted[ticket.id] = nil
        if work != nil { rescanAfterWork = true }
        else { refresh() }
    }

    @discardableResult
    func submit(_ ticket: SocialTicket) throws -> SocialTicket {
        guard let inbox, let owner, store.scope == owner, ticket.owner == owner.defaultsComponent else {
            throw RecipeImportError.changedAccount
        }
        guard !ticket.awaitingAssist else { throw RecipeImportError.unavailable }
        var accepted = try ticket.revision == 0 ? inbox.submitSocial(ticket) : inbox.replaceSocial(ticket)
        defer { refresh() }
        if accepted.id == ticket.id, !accepted.readyIDs(automatic: false).isEmpty {
            let writer = SocialDelivery(inbox: inbox, recipes: store, data: data)
            accepted = try writer.apply(accepted, owner: owner, automatic: false)
            if self === SocialImportCenter.shared {
                if let index = tickets.firstIndex(where: { $0.id == accepted.id }) { tickets[index] = accepted }
                else { tickets.append(accepted) }
                SocialPosterGallery.shared.filed(accepted, owner: owner)
            }
            if owner.userID != nil, !ticket.findings.recipes.isEmpty {
                Task { if self.owner == owner && store.scope == owner { await store.synchronize() } }
            }
        }
        return accepted
    }

    func discard(_ ticket: SocialTicket) throws {
        guard let inbox, let owner, owner.defaultsComponent == ticket.owner else { throw RecipeImportError.changedAccount }
        try inbox.discardSocial(ticket)
        if self === SocialImportCenter.shared {
            SocialPosterGallery.shared.removeSource(ticket, owner: owner)
        }
        if let version = ticket.assistVersion, let user = owner.userID, ticket.awaitingAssist, let job = ticket.assistJob {
            jobs.cancelTransfer(job)
            Task { [jobs] in
                _ = try? await jobs.perform(.init(action: .cancel, owner: user, consentVersion: version,
                                                  job: job), nil)
            }
        }
        refresh()
    }

    private func active(_ scope: LocalAccountScope, _ key: UUID, _ inbox: RecipeInbox) -> Bool {
        !Task.isCancelled && generation == key && owner == scope && store.scope == scope &&
            (try? inbox.activeOwner()) == scope.defaultsComponent
    }

    private func publish(_ report: RecipeInbox.SocialReport) {
        tickets = report.tickets
        if self === SocialImportCenter.shared { SocialPosterGallery.shared.reconcile(tickets) }
        if let owner {
            let acknowledged = Set(tickets.filter { $0.needsSync.isEmpty }.flatMap { $0.completed.keys })
            data.acknowledgeSocialCafes(acknowledged, owner: owner)
        }
        if report.unreadable > 0 { issue = "Some shared posts couldn’t be opened. They’re still on this device." }
    }

    /// A missing preview can use a fallback. A provider that lost its
    /// owner or was cancelled cannot authorize another operation.
    private func optionalRead<Value: Sendable>(_ read: @MainActor () async throws -> Value?) async throws -> Value? {
        do { return try await read() }
        catch {
            if SocialTicket.isReadCancellation(error) { throw error }
            return nil
        }
    }

    private func resume(owner: LocalAccountScope, inbox: RecipeInbox, key: UUID) async {
        func current() -> Bool { active(owner, key, inbox) }
        func reload() async throws -> RecipeInbox.SocialReport {
            try await Task.detached(priority: .utility) { try inbox.socialReport(owner: owner.defaultsComponent) }.value
        }
        guard current() else { return }
        do {
            let report = try await reload()
            guard current() else { return }
            issue = nil
            publish(report)
            var saveRecipes = false
            let writer = SocialDelivery(inbox: inbox, recipes: store, data: data)
            // One slow movie should never hold up an already confirmed selection.
            let ordered = report.tickets.filter { $0.media == nil && !$0.checkingConfirmedRecipe } +
                report.tickets.filter { $0.media != nil || $0.checkingConfirmedRecipe }
            var pending = Array(ordered.reversed())
            while var ticket = pending.popLast() {
                guard current() else { return }
                guard !ticket.isFinished, ticket.action != .linkOnly || ticket.awaitingAssist, interrupted[ticket.id] != ticket.revision else { continue }
                let id = ticket.id
                let samples = self === SocialImportCenter.shared && ticket.media != nil
                    ? SocialPosterGallery.shared.collect(for: ticket) : nil
                processing.insert(id)
                defer {
                    if generation == key {
                        processing.remove(id)
                        activity[id] = nil
                    }
                }
                let progress: SocialDeviceReader.Progress = { [weak self] step in
                    guard let self, self.active(owner, key, inbox), self.processing.contains(id),
                          self.activity[id] != step else { return }
                    self.activity[id] = step
                }
                do {
                    if ticket.checkingConfirmedRecipe {
                        let checked = try await optionalRead { try await SocialPosterSamples.$active.withValue(samples, operation: { try await self.readPost(ticket, inbox, 25, progress) }) }
                        guard current() else { return }
                        if let checked { ticket = checked.ticket }
                        else { ticket.finishConfirmedVideo(nil) }
                        ticket = try inbox.replaceSocial(ticket)
                    } else if ticket.media == .preview, let link = SocialPostLink(ticket.source) {
                        var rejected = SocialReader.Rejections()
                        var bindingPause = false
                        if ticket.readOnDevice == true {
                            do {
                                guard let verified = try await SocialPosterSamples.$active.withValue(samples, operation: { try await self.readPost(ticket, inbox, 40, progress) }) else {
                                    throw RecipeImportError.unavailable
                                }
                                ticket = verified.ticket
                                rejected = verified.rejected
                            } catch {
                                guard current() else { return }
                                if case RecipeImportError.changedAccount = error { continue }
                                if SocialTicket.isReadCancellation(error) {
                                    // The provider stopped while the owner and task are
                                    // still current. Allow an explicit retry from Saved.
                                    guard ticket.retainPausedIdentity(from: error) else {
                                        interrupted[ticket.id] = ticket.revision
                                        continue
                                    }
                                    bindingPause = true
                                } else {
                                    ticket.interruptRead(error)
                                }
                            }
                        } else if let verified = try await optionalRead({ try await SocialPosterSamples.$active.withValue(samples, operation: { try await self.readPost(ticket, inbox, 40, nil) }) }) {
                            ticket = verified.ticket
                        } else {
                            guard current() else { return }
                            let result = try await optionalRead { try await SocialPosterSamples.$active.withValue(samples, operation: { try await self.readPreview(link) }) }
                            guard current() else { return }
                            ticket.finishPreview(result)
                        }
                        guard current() else { return }
                        let saved = try inbox.replaceSocial(ticket, rejected: rejected)
                        if saved.id != ticket.id {
                            tickets.removeAll { $0.id == ticket.id }
                            // The other link can now have stricter warnings
                            // or a completed read. Never fetch its obsolete
                            // preview again. If it already ran, finish just
                            // the newly recovered location lookup this pass.
                            if let index = tickets.firstIndex(where: { $0.id == saved.id }) {
                                let recovered = tickets[index].media == .preview &&
                                    saved.media == nil && saved.action == .review
                                tickets[index] = saved
                                if recovered { interrupted[saved.id] = nil }
                                if let queued = pending.firstIndex(where: { $0.id == saved.id }) {
                                    pending[queued] = saved
                                } else if recovered && saved.needsLookup {
                                    pending.append(saved)
                                }
                            }
                            continue
                        }
                        // A cold start can announce the same owner twice.
                        // Never consume the retry on the immediate rescan.
                        if saved.waitingForConnection || (bindingPause && saved.media == .preview) {
                            interrupted[saved.id] = saved.revision
                        }
                        if bindingPause {
                            if let index = tickets.firstIndex(where: { $0.id == saved.id }) { tickets[index] = saved }
                            continue
                        }
                        ticket = saved
                    } else if ticket.media == .movie {
                        do {
                            let wantsAnalysis = ticket.requestAnalysis == true
                            var eligible = false
                            if wantsAnalysis, let user = owner.userID {
                                eligible = (try? await analysis.eligible(user)) == true
                                guard current() else { return }
                            }
                            let input = try inbox.socialMovie(ticket)
                            let reading = try await SocialPosterSamples.$active.withValue(samples, operation: { try await self.readMovie(input, eligible) })
                            guard current() else { return }
                            var suggestions: SocialFindings?
                            if eligible, let user = owner.userID {
                                let parts = SocialReadingInput.build(evidence: reading.evidence, images: reading.images)
                                if !parts.isEmpty {
                                    // Revalidate the file, owner and revision just before sending.
                                    _ = try inbox.socialMovie(ticket)
                                    let reply = try? await analysis.analyze(user, ticket.id, parts)
                                    guard current() else { return }
                                    suggestions = try? reply?.findings(source: ticket.source, evidence: parts)
                                }
                            }
                            guard current() else { return }
                            ticket.analysisUnavailable = wantsAnalysis && suggestions == nil ? true : nil
                            ticket.incorporate(reading, suggestions: suggestions)
                        } catch {
                            guard current() else { return }
                            if SocialTicket.isReadCancellation(error) { continue }
                            ticket.unavailable = true
                            ticket.findings.incomplete = true
                        }
                        ticket.requestAnalysis = nil
                        ticket.media = nil
                        ticket = try inbox.replaceSocial(ticket)
                    }
                    if ticket.awaitingAssist {
                        ticket = try await processAssist(ticket, inbox: inbox, owner: owner, key: key)
                        guard current() else { return }
                        if let index = tickets.firstIndex(where: { $0.id == ticket.id }) { tickets[index] = ticket }
                        if ticket.awaitingAssist || ticket.action == .linkOnly { continue }
                    }
                    let previousCount = ticket.findings.cafes.count
                    ticket.combineCafeMatches()
                    if ticket.needsLookup {
                        var failed = false
                        for index in ticket.findings.cafes.indices {
                            let clue = ticket.findings.cafes[index]
                            guard clue.awaitsLookup, ticket.pendingIDs.contains(clue.id) else { continue }
                            progress(.location)
                            do {
                                let matches = try await SocialMapLookup.matches(for: clue) { query in
                                    try await SocialMapLookup.searchIfCurrent(query, current: current, search: self.search)
                                }
                                guard current() else { return }
                                ticket.findings.cafes[index].resolve(matches)
                            } catch {
                                guard current() else { return }
                                if SocialTicket.isReadCancellation(error) { throw error }
                                failed = true
                                issue = "Some locations couldn’t be checked. Try again when you’re connected."
                            }
                        }
                        ticket.combineCafeMatches()
                        ticket.needsLookup = failed
                        ticket = try inbox.replaceSocial(ticket)
                    } else if ticket.findings.cafes.count != previousCount {
                        ticket = try inbox.replaceSocial(ticket)
                    }
                    if !ticket.readyIDs(automatic: true).isEmpty {
                        let hadRecipes = !ticket.findings.recipes.isEmpty
                        let prior = ticket.savedItems
                        ticket = try writer.apply(ticket, owner: owner, automatic: true)
                        if self === SocialImportCenter.shared { SocialPosterGallery.shared.filed(ticket, owner: owner) }
                        announce(ticket, since: prior)
                        saveRecipes = saveRecipes || hadRecipes
                    }
                    if let index = tickets.firstIndex(where: { $0.id == ticket.id }) { tickets[index] = ticket }
                } catch {
                    guard current() else { return }
                    if SocialTicket.isReadCancellation(error) { continue }
                    issue = "Some items still need saving. Try again or open the post to review."
                }
            }
            guard current() else { return }
            if let userID = owner.userID {
                if saveRecipes { await store.synchronize() }
                for var ticket in tickets where !ticket.needsSync.isEmpty {
                    for place in ticket.needsSync {
                        guard current(), data.keepsSocialData(for: owner) else { return }
                        do {
                            guard let cafe = data.appData.cafes.first(where: { $0.appleMapsPlaceID == place }) else {
                                throw RecipeImportError.unavailable
                            }
                            // An explicit removal while offline takes precedence.
                            if cafe.wantToTry { try await sync(cafe, userID) }
                            guard current() else { return }
                            ticket.needsSync.remove(place)
                            ticket = try inbox.replaceSocial(ticket)
                            let operationIDs = Set(ticket.completed.filter { $0.value == cafe.id }.keys)
                            data.acknowledgeSocialCafes(operationIDs, owner: owner)
                        } catch {
                            guard current() else { return }
                            issue = "A cafe is saved on this device. Try again to sync it."
                        }
                    }
                }
            }
            guard current() else { return }
            let latest = try await reload()
            guard current() else { return }
            publish(latest)
        } catch {
            guard current() else { return }
            issue = "Couldn’t open shared posts. Try again."
        }
    }
}
#endif
#if DEBUG
extension SocialImportCenter {
    /// A new consent version authorizes future shares only. Revocation is
    /// committed locally before networking and repeated on the next activation.
    func chooseEnhanced(_ enabled: Bool) async {
        guard !changingPreference, let scope = owner, let actor = scope.userID, let inbox,
              store.scope == scope, (try? inbox.activeOwner()) == scope.defaultsComponent else { return }
        changingPreference = true
        assistIssue = nil
        defer { changingPreference = false; prepareSheetAccess() }
        let name = scope.defaultsComponent
        do {
            let current = try inbox.assistPreference(name)
            if enabled {
                guard current.version == nil, current.revoking == nil else { return }
                let version = UUID()
                let response = try await jobs.perform(.init(action: .consent, owner: actor,
                                                            consentVersion: version, enabled: true), nil)
                guard response.state == .enabled else { throw RecipeImportError.unavailable }
                do {
                    guard owner == scope, store.scope == scope,
                          try inbox.assistPreference(name) == current else { throw RecipeImportError.changedAccount }
                    try inbox.setAssist(.init(version: version), owner: name)
                } catch {
                    _ = try? await jobs.perform(.init(action: .consent, owner: actor,
                                                      consentVersion: version, enabled: false), nil)
                    throw error
                }
            } else {
                let local = SocialAssistState(revoking: current.version ?? current.revoking, choseDevice: true)
                try inbox.setAssist(local, owner: name)
                preference = local
                if current.version != nil { jobs.cancelTransfer(nil) }
            }
            if owner == scope { refresh() }
        } catch {
            if owner == scope {
                assistIssue = enabled ? "Enhanced imports aren’t available. This iPhone will keep checking posts."
                    : "Couldn’t change your import setting. Please try again."
            }
        }
    }

    private func retryRevocation(for scope: LocalAccountScope, inbox: RecipeInbox) async {
        guard let version = preference.revoking, let actor = scope.userID else { return }
        do {
            let reply = try await jobs.perform(.init(action: .consent, owner: actor, consentVersion: version,
                                                     enabled: false), nil)
            guard reply.state == .disabled, owner == scope, preference.revoking == version,
                  try inbox.assistPreference(scope.defaultsComponent).revoking == version else {
                throw RecipeImportError.unavailable
            }
            try inbox.setAssist(.init(choseDevice: true), owner: scope.defaultsComponent)
            preference = .init(choseDevice: true)
            assistIssue = nil
        } catch {
            if owner == scope && preference.revoking == version {
                assistIssue = "Device only. We’ll finish turning off cloud processing when connected."
            }
        }
    }

    private func pollIfNeeded() {
        guard tickets.contains(where: \.awaitingAssist) else { pollDelay = 2; return }
        let pause = pollDelay
        pollDelay = min(30, pollDelay * 2)
        let key = generation
        polling = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(pause)) } catch { return }
            guard let self, self.generation == key, self.work == nil else { return }
            self.refresh()
        }
    }

    /// Queue only the exact packet produced by this read. The gate in
    /// readyIDs prevents an automatic library write while a result is pending.
    private func processAssist(_ ticket: SocialTicket, inbox: RecipeInbox, owner: LocalAccountScope,
                               key: UUID) async throws -> SocialTicket {
        var next = ticket
        guard SocialTicket.analysisPilot, let actor = owner.userID, let version = ticket.assistVersion,
              ticket.assistOwner == actor, preference.version == version,
              let (packet, _) = try? inbox.assistPacket(ticket) else {
            next.assistState = .unavailable
            return try inbox.replaceSocial(next)
        }
        let enqueue = ticket.assistState == .ready
        let action: SocialAssistClient.Request.Action = enqueue ? .enqueue : .status
        let request = SocialAssistClient.Request(action: action, owner: actor,
                                                consentVersion: version, job: packet.job)
        do {
            let validate: SocialAssistClient.Authorize = {
                guard self.active(owner, key, inbox), self.preference.version == version else {
                    throw RecipeImportError.changedAccount
                }
                let (current, file) = try inbox.assistPacket(ticket)
                guard current.evidence == packet.evidence else { throw RecipeImportError.unreadable }
                return file
            }
            let reply = try await jobs.perform(request, enqueue ? validate : nil)
            _ = try validate()
            switch reply.state {
            case .queued, .processing:
                if !enqueue { return ticket }
                next.assistState = .processing
            case .finished:
                guard let reading = reply.result else { throw RecipeImportError.unreadable }
                try next.applyReading(reading, evidence: packet.evidence)
            case .limited: next.assistState = .limited
            default: next.assistState = .unavailable
            }
        } catch {
            guard active(owner, key, inbox) else { throw CancellationError() }
            if case RecipeImportError.changedAccount = error { throw error }
            if let url = error as? URLError,
               [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost].contains(url.code) {
                return ticket
            }
            next.assistState = .unavailable
        }
        guard active(owner, key, inbox) else { throw CancellationError() }
        let accepted = try inbox.replaceSocial(next)
        if accepted.assistState == .checked {
            _ = try? await jobs.perform(.init(action: .ack, owner: actor, consentVersion: version, job: packet.job), nil)
        }
        return accepted
    }
}
#endif
