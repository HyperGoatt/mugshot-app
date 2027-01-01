#if DEBUG
import Foundation
import Testing
@testable import testMugshot

@MainActor
struct SocialAssistTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let suite = "social.assist." + UUID().uuidString
    let actorID = UUID()
    let source = "https://www.tiktok.com/@fixture/video/685101"
    var scope: LocalAccountScope { .user(actorID) }

    private func fixture(_ jobs: SocialAssistClient) throws -> (RecipeInbox, SocialImportCenter) {
        let inbox = RecipeInbox(root: root.appendingPathComponent("inbox"))
        try inbox.activate(scope.defaultsComponent)
        let store = HomeRecipeWorkspaceStore(root: root.appendingPathComponent("recipes"))
        store.activate(scope)
        let data = DataManager(defaults: try #require(UserDefaults(suiteName: suite)))
        data.preserveAuthenticatedAccountScope(userID: actorID)
        let center = SocialImportCenter(inbox: inbox, store: store, data: data, search: { _ in [] },
                                        sync: { _, _ in }, jobs: jobs)
        return (inbox, center)
    }

    private func clean() {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func staged(_ inbox: RecipeInbox) throws -> SocialTicket {
        let link = try #require(SocialPostLink(source))
        let handoff = try SocialShareHandoff.begin(link, host: nil, owner: scope.defaultsComponent, inbox: inbox)
        let credit = try #require(SocialPreviewCredit(request: link, original: source, resolved: source))
        let evidence = [SocialReadingInput(kind: "frame", position: 320, text: "Spruce Coffee")]
        try inbox.stageEvidence(evidence, for: handoff.ticket, credit: credit)
        let reading = SocialPostReader.Reading(findings: .init(credit: credit), stage: .frames,
                                               packetProof: try SocialAssistState.proof(evidence))
        return try handoff.record(reading, in: inbox).ticket
    }

    @Test func serverConsentPrecedesNewSharesAndAckFollowsDurableReview() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        var events = [String]()
        var file: URL?
        let jobs = SocialAssistClient(perform: { request, gate in
            #expect(request.owner == actorID)
            events.append(request.action.rawValue)
            switch request.action {
            case .consent: return .init(state: .enabled)
            case .enqueue:
                let url = try #require(try gate?())
                file = url
                let body = try Data(contentsOf: url)
                let packet = try JSONDecoder().decode(SocialAssistState.Packet.self, from: body)
                #expect(packet.version == 2 && packet.job == request.job && packet.owner == actorID)
                #expect(!String(decoding: body, as: UTF8.self).contains("tiktok.com"))
                return .init(state: .queued)
            case .status:
                #expect(gate == nil)
                return .init(state: .finished, result: .init(cafes: [
                    .init(name: "Spruce Coffee", city: "", area: "", tip: "", refs: [1])
                ], recipes: [], partial: false))
            case .ack:
                let persisted = try #require(file)
                #expect(!FileManager.default.fileExists(atPath: persisted.path))
                return .init(state: .finished)
            case .cancel: throw RecipeImportError.unavailable
            }
        })
        let (inbox, center) = try fixture(jobs)
        center.activate(scope)
        await center.finishCurrentWork()
        await center.chooseEnhanced(true)
        await center.finishCurrentWork()
        let ticket = try staged(inbox)
        #expect(ticket.importSection == .processing && ticket.action == .linkOnly)
        center.refresh()
        await center.finishCurrentWork()
        #expect(center.tickets.first?.assistState == .processing)
        let again = try SocialShareHandoff.begin(try #require(SocialPostLink(source)), host: nil,
                                                 owner: scope.defaultsComponent, inbox: inbox)
        #expect(!again.ownsRequest && again.ticket.id == ticket.id)
        center.activate(scope)
        await center.finishCurrentWork()
        let saved = try #require(center.tickets.first)
        #expect(saved.assistState == .checked && saved.importSection == .review)
        #expect(saved.findings.cafes.first?.name == "Spruce Coffee")
        #expect(saved.completed.isEmpty && center.issue == nil)
        center.refresh()
        await center.finishCurrentWork()
        #expect(events == ["consent", "enqueue", "status", "ack"])
        center.activate(nil)
    }

    @Test func serverJobFollowsTheVerifiedPostAcrossDevicesAndShortLinks() throws {
        let short = "https://www.tiktok.com/t/ZTY42/"
        let direct = try #require(SocialPostLink(source))
        let alias = try #require(SocialPostLink(short))
        let canonical = try #require(SocialPreviewCredit(request: direct, original: source, resolved: source))
        let resolved = try #require(SocialPreviewCredit(request: alias, original: short, resolved: source))
        let first = SocialTicket(owner: scope.defaultsComponent, source: short, findings: .init(credit: resolved))
        let second = SocialTicket(owner: scope.defaultsComponent, source: source, findings: .init(credit: canonical))
        let other = SocialTicket(owner: LocalAccountScope.user(UUID()).defaultsComponent,
                                 source: source, findings: .init(credit: canonical))
        #expect(first.id != second.id)
        let job = try #require(first.assistJob)
        #expect(job != first.id && job == second.assistJob && job != other.assistJob)
        let missing = SocialTicket(owner: scope.defaultsComponent, source: short, findings: .init())
        #expect(missing.assistJob == nil)
    }

    @Test func budgetExhaustionClearsPacketAndDoesNotRetry() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        var requests = 0
        let (inbox, center) = try fixture(.init(perform: { request, gate in
            requests += 1
            #expect(request.action == .enqueue)
            _ = try #require(try gate?())
            return .init(state: .limited)
        }))
        try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
        let ticket = try staged(inbox)
        let url = try inbox.assistPacket(ticket).1
        center.activate(scope)
        await center.finishCurrentWork()
        center.refresh()
        await center.finishCurrentWork()
        #expect(requests == 1 && center.tickets.first?.assistState == .limited)
        #expect(center.tickets.first?.importSection == .links)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        center.activate(nil)
    }

    @Test func pendingLinkCannotBeReplacedByAnotherShareOrAbandonedEvidence() throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        let (inbox, _) = try fixture(.init(perform: { _, _ in throw RecipeImportError.unavailable }))
        try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
        let ticket = try staged(inbox)
        var competing = SocialTicket(owner: scope.defaultsComponent, source: source, findings: .init())
        competing.requestPreview()
        competing.readOnDevice = true
        let accepted = try inbox.submitSocial(competing)
        #expect(accepted.id == ticket.id && accepted.awaitingAssist)
        try inbox.discardSocial(accepted)

        let link = try #require(SocialPostLink(source))
        let first = try SocialShareHandoff.begin(link, host: nil, owner: scope.defaultsComponent, inbox: inbox)
        let credit = try #require(SocialPreviewCredit(request: link, original: source, resolved: source))
        try inbox.stageEvidence([.init(kind: "caption", position: 0, text: "Superseded")], for: first.ticket, credit: credit)
        // A different read finished but produced no eligible evidence. An old
        // packet must never be promoted by the new result.
        let updated = try first.record(.init(findings: .init(credit: credit), stage: .frames), in: inbox)
        #expect(!updated.ticket.awaitingAssist)
        #expect(throws: RecipeImportError.self) { _ = try inbox.assistPacket(updated.ticket) }
    }

    @Test func offlineWithdrawalStopsUploadsBeforeServerRetry() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        var cancelled = false
        var attempts = 0
        let (inbox, center) = try fixture(.init(perform: { request, _ in
            #expect(request.action == .consent && request.enabled == false)
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            return .init(state: .disabled)
        }, cancelTransfer: { _ in cancelled = true }))
        let version = UUID()
        try inbox.setAssist(.init(version: version), owner: scope.defaultsComponent)
        center.activate(scope)
        await center.finishCurrentWork()
        let ticket = try staged(inbox)
        let url = try inbox.assistPacket(ticket).1
        await center.chooseEnhanced(false)
        await center.finishCurrentWork()
        #expect(cancelled && !FileManager.default.fileExists(atPath: url.path))
        #expect(center.preference.revoking == version && center.preference.version == nil)
        #expect(center.tickets.first?.assistState == .unavailable)
        #expect(center.assistIssue != nil)
        center.activate(scope)
        await center.finishCurrentWork()
        #expect(attempts == 2 && center.preference.revoking == nil && center.preference.choseDevice)
        #expect(center.assistIssue == nil)
        center.activate(nil)
    }

    @Test func changedAccountAndRemovedRequestInvalidateTransferGate() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        var queued: SocialTicket?
        var activeInbox: RecipeInbox?
        var attempts = 0
        let (inbox, center) = try fixture(.init(perform: { request, gate in
            let store = try #require(activeInbox)
            let ticket = try #require(queued)
            #expect(request.action == .enqueue)
            attempts += 1
            _ = try #require(try gate?())
            try store.discardSocial(ticket)
            #expect(throws: RecipeImportError.self) { _ = try gate?() }
            return .init(state: .finished, result: .init(cafes: [], recipes: [], partial: false))
        }))
        activeInbox = inbox
        try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
        let ticket = try staged(inbox)
        queued = ticket
        try inbox.activate("guest")
        #expect(throws: RecipeImportError.self) { _ = try inbox.assistPacket(ticket) }
        try inbox.activate(scope.defaultsComponent)
        center.activate(scope)
        await center.finishCurrentWork()
        #expect(attempts == 1 && center.tickets.isEmpty)
        #expect(try inbox.socialReport(owner: scope.defaultsComponent).tickets.isEmpty)
        center.activate(nil)
    }

    @Test func approvedSheetChecksInPlaceThenFilesOnceWithoutAnotherRequestOrReview() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        let (inbox, center) = try fixture(.init(perform: { _, _ in
            Issue.record("The completed check must not be posted again")
            throw RecipeImportError.unavailable
        }))
        try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
        let initial = try staged(inbox)
        let origin = SocialShareHandoff(initial, originated: initial.id)
        var events: [String] = []
        let assist = SocialSheetAssist { action, packet in
            #expect(packet.owner == actorID && packet.job == initial.assistJob)
            events.append(action.rawValue)
            switch action {
            case .enqueue: return .init(state: .queued)
            case .status: return .init(state: .finished, result: .init(cafes: [
                .init(name: "Spruce Coffee", city: "", area: "", tip: "", refs: [1])
            ], recipes: [], partial: false))
            case .ack:
                #expect(try inbox.socialReport(owner: scope.defaultsComponent).tickets.first?.assistState == .checked)
                return .init(state: .expired)
            case .cancel: throw RecipeImportError.unavailable
            }
        }
        let processing = try await assist.advance(origin, in: inbox)
        #expect(processing.ticket.assistState == .processing)
        let found = try await assist.advance(processing, in: inbox)
        await Task.yield()
        var form = found.ticket
        #expect(form.assistState == .checked && form.findings.cafes.count == 1)
        let selected = SocialMapPlace(id: "spruce-place", name: "Spruce", address: "12 Pine Ave, Portland, ME",
                                      latitude: 43.65, longitude: -70.25, coffeeCategory: true)
        form.findings.cafes[0].choose(selected)
        let choice = try #require(form.sheetSelection(offering: false))
        let receipt = try found.commit(choice, in: inbox)
        #expect(receipt.ticket.completed.isEmpty)
        #expect(throws: RecipeImportError.self) { try found.commit(choice, in: inbox) }
        #expect(throws: RecipeImportError.self) { try origin.undo(in: inbox) }
        center.activate(scope)
        await center.finishCurrentWork()
        #expect(center.tickets.first?.isFinished == true)
        #expect(center.newlyFiled.map(\.name) == ["Spruce"])
        center.dismissNewSaves()
        center.refresh()
        await center.finishCurrentWork()
        #expect(center.newlyFiled.isEmpty)
        #expect(events == ["enqueue", "status", "ack"])
        center.activate(nil)
    }

    @Test func sheetResponseCannotResurrectUndoOrOverruleRevocation() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        let (inbox, _) = try fixture(.init(perform: { _, _ in throw RecipeImportError.unavailable }))
        for undo in [true, false] {
            try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
            let initial = try staged(inbox)
            let origin = SocialShareHandoff(initial, originated: initial.id)
            let assist = SocialSheetAssist { _, _ in
                if undo { try origin.undo(in: inbox) }
                else { try inbox.setAssist(.init(choseDevice: true), owner: scope.defaultsComponent) }
                return .init(state: .finished, result: .init(cafes: [], recipes: [], partial: false))
            }
            await #expect(throws: RecipeImportError.self) { try await assist.advance(origin, in: inbox) }
            let report = try inbox.socialReport(owner: scope.defaultsComponent)
            #expect(undo ? report.tickets.isEmpty : report.tickets == [initial])
        }
    }

    @Test func timedOutSheetPreservesTheSamePacketForTheApp() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        let (inbox, _) = try fixture(.init(perform: { _, _ in throw RecipeImportError.unavailable }))
        try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
        let initial = try staged(inbox)
        let origin = SocialShareHandoff(initial, originated: initial.id)
        let assist = SocialSheetAssist { _, _ in throw URLError(.timedOut) }
        await #expect(throws: URLError.self) { try await assist.advance(origin, in: inbox) }
        #expect(try inbox.assistPacket(initial).0.job == initial.assistJob)
    }

    @Test func repeatedShareChecksExistingJobAndNeverGainsUndo() async throws {
        guard SocialTicket.analysisPilot else { return }
        defer { clean() }
        let (inbox, _) = try fixture(.init(perform: { _, _ in throw RecipeImportError.unavailable }))
        try inbox.setAssist(.init(version: UUID()), owner: scope.defaultsComponent)
        let initial = try staged(inbox)
        var calls: [String] = []
        let assist = SocialSheetAssist { action, packet in
            calls.append(action.rawValue)
            #expect(packet.job == initial.assistJob)
            if action == .enqueue { return .init(state: .queued) }
            if action == .status {
                return .init(state: .finished, result: .init(cafes: [
                    .init(name: "Spruce Coffee", city: "", area: "", tip: "", refs: [1])
                ], recipes: [], partial: false))
            }
            return .init(state: .expired)
        }
        _ = try await assist.advance(.init(initial, originated: initial.id), in: inbox)
        let link = try #require(SocialPostLink(source))
        let repeatShare = try SocialShareHandoff.begin(link, host: nil, owner: scope.defaultsComponent, inbox: inbox)
        let result = try await assist.advance(repeatShare, in: inbox)
        await Task.yield()
        #expect(result.canContinue && !result.ownsRequest)
        #expect(result.ticket.findings.cafes.first?.name == "Spruce Coffee")
        #expect(throws: RecipeImportError.self) { try result.undo(in: inbox) }
        #expect(calls == ["enqueue", "status", "ack"])
    }
}
#endif
