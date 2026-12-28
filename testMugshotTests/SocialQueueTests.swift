#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialQueueTests {
    @Test func concurrentWithdrawalsRespectTheOriginalCardAndThePersonsOwnChanges() throws {
        let caption = "Peach Latte\n40 ml espresso\n140 ml milk\n2 tsp peach syrup\nMix well.\n\nPeach Syrup\n1 cup water\n1 cup sugar\nSimmer well."
        var input = SocialReader.read(source: link, caption: caption)
        input.credit = try #require(earlyCafeList().findings.credit)
        let old = try #require(input.recipes.first)
        try #require(old.selected.count == 1)
        let first = SocialTicket(owner: alice, source: link, findings: input)
        let notice = SocialReader.Rejections(drinkTitles: ["peach latte", "peach syrup"])
        let check = SocialPostReader.Reading(findings: input, stage: .video, rejected: notice)
        var untouched = first
        untouched.reviewed.insert(old.id)
        untouched.checkVideo(check, against: first)
        #expect(untouched.findings.recipes.isEmpty && untouched.reviewed.isEmpty)
        var skipped = first
        skipped.excluded.insert(old.id)
        skipped.checkVideo(check, against: first)
        #expect(skipped.findings.recipes.isEmpty && skipped.excluded.isEmpty)
        var changed = first
        changed.findings.recipes[0].drink.name = "My own latte"
        changed.reviewed.insert(old.id)
        changed.checkVideo(check, against: first)
        let kept = try #require(changed.findings.recipes.first)
        #expect(kept.drink.name == "My own latte" && kept.components.isEmpty)
        #expect(!kept.warnings.isEmpty && changed.selectedIDs.isEmpty && changed.reviewed.isEmpty)
        #expect(changed.readyIDs(automatic: true).isEmpty)
    }

    @Test func componentWithdrawalDuringReviewCannotReintroduceItsInstructions() throws {
        let caption = "Pear Latte\n40 ml espresso\n140 ml milk\n2 tsp pear syrup\nStir well.\n\nPear Syrup\n1 cup water\n1 cup sugar\nSimmer well."
        var input = SocialReader.read(source: link, caption: caption)
        input.credit = try #require(earlyCafeList().findings.credit)
        let old = try #require(input.recipes.first)
        try #require(old.selected.count == 1)
        let initial = SocialTicket(owner: alice, source: link, findings: input)
        let denial = SocialReader.Rejections(drinkTitles: ["pear syrup"])
        let check = SocialPostReader.Reading(findings: input, stage: .video, rejected: denial)
        var open = initial
        open.reviewed.insert(old.id)
        open.checkVideo(check, against: initial)
        var later = initial
        later.media = .preview
        later.reviewed.insert(old.id)
        later.confirm(.whenReady)
        later.finishPost(input, rejected: denial)
        for ticket in [open, later] {
            let retained = try #require(ticket.findings.recipes.first)
            #expect(retained.drink.name == old.drink.name && retained.components.isEmpty)
            #expect(retained.drink.steps == old.drink.steps)
            #expect(retained.drink.items.map(\.quantity) == old.drink.items.map(\.quantity))
            #expect(retained.drink.items.allSatisfy { $0.componentID == nil })
            #expect(!retained.warnings.isEmpty && ticket.selectedIDs.isEmpty)
            #expect(ticket.readyIDs(automatic: true).isEmpty && ticket.confirmed.isEmpty)
            #expect(!ticket.reviewed.contains(old.id))
        }
    }

    @Test func anIncompleteCheckCanKeepACompleteRecipeWithoutPreselectingIt() throws {
        let text = "Recipe: Golden Tea\n150 ml black tea\n1 tsp amber syrup\nStir well."
        var found = SocialReader.read(source: link, caption: text)
        let recipe = try #require(found.recipes.first)
        try #require(recipe.isCompleteForSocialSave)
        var early = SocialTicket(owner: alice, source: link, findings: found)
        #expect(early.selectedIDs == [recipe.id])
        early.confirm(.selection)
        early.findings.incomplete = true
        #expect(early.selectedIDs == [recipe.id])
        found.incomplete = true
        var ticket = SocialTicket(owner: alice, source: link, findings: found)
        #expect(ticket.selectedIDs.isEmpty)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        ticket.minimize()
        var reopened = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(ticket))
        #expect(reopened.valid && reopened.selectedIDs.isEmpty)
        reopened.reviewed.insert(recipe.id)
        reopened.confirm(.selection)
        #expect(reopened.readyIDs(automatic: false) == [recipe.id])
    }

    @Test func anEmptyAliasPreservesOnlyItsIndependentVetoesAcrossARetry() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let pairs = [
            ("https://www.tiktok.com/t/TestOne", "https://www.tiktok.com/t/TestTwo",
             "https://www.tiktok.com/@unit/video/999111000222"),
            ("https://www.instagram.com/share/reel/TestOne", "https://www.instagram.com/share/reel/TestTwo",
             "https://www.instagram.com/unit/reel/QueueTest")
        ]
        let cases: [(SocialReader.Rejections, Bool)] = [
            (.init(cafes: true), false), (.init(recipes: true), false), (.init(recipes: true, cafes: true), false),
            (.init(cafes: true, possibleAddressReference: true), false), (.init(conflictingLocation: true), false),
            (.init(), true), (.init(), false)
        ]
        func enqueue(_ source: String) throws -> SocialTicket {
            var item = SocialTicket(owner: alice, source: source, findings: .init())
            item.requestPreview()
            item.readOnDevice = true
            return try store.submitSocial(item)
        }
        for (first, second, destination) in pairs {
            let request = try #require(SocialPostLink(first))
            let credit = try #require(SocialPreviewCredit(request: request, original: first, resolved: destination))
            for (veto, partial) in cases {
                var original = try enqueue(first)
                var alias = try enqueue(second)
                original.findings.credit = credit
                let pending = try store.replaceSocial(original)
                try #require(pending.media == .preview && pending.findings.isEmpty)
                var empty = SocialFindings(credit: credit)
                empty.incomplete = partial
                var stale = alias
                alias = try store.replaceSocial(alias)
                stale.finishPost(empty, rejected: veto)
                alias.finishPost(empty, rejected: veto)
                #expect(throws: RecipeImportError.changedAccount) { try store.replaceSocial(stale, rejected: veto) }
                try store.activate(bob)
                #expect(throws: RecipeImportError.changedAccount) { try store.replaceSocial(alias, rejected: veto) }
                try store.activate(alice)
                let saved = try store.replaceSocial(alias, rejected: veto)
                let report = try store.socialReport(owner: alice)
                try #require(report.tickets == [saved] && report.unreadable == 0)
                var retry = try #require(report.tickets.first)
                let blocked = veto.cafes && !veto.possibleAddressReference
                let review = partial || veto.possibleAddressReference || veto.conflictingLocation
                #expect(retry.id == pending.id && retry.source == first && retry.media == .preview)
                #expect(retry.senderRejections.cafes == blocked && retry.senderRejections.recipes == veto.recipes)
                #expect(retry.findings.incomplete == review && retry.readyIDs(automatic: true).isEmpty)
                var fresh = SocialReader.read(source: first,
                    caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
                fresh.cafes = [.init(name: "Clover Pie Coffee", city: "Orange Ridge")]
                fresh.credit = credit
                try #require(fresh.recipes.count == 1)
                retry.finishPost(fresh)
                let finished = try store.replaceSocial(retry)
                #expect(finished.findings.cafes.isEmpty == blocked && finished.findings.recipes.isEmpty == veto.recipes)
                #expect(finished.senderRejections.isEmpty && finished.savedItems.isEmpty && finished.completed.isEmpty)
                if review { #expect(finished.readyIDs(automatic: true).isEmpty) }
                try store.discardSocial(finished)
            }
        }
    }

    let link = "https://www.instagram.com/reel/Abcde"
    let alice = "user." + UUID().uuidString.lowercased()
    let bob = "user." + UUID().uuidString.lowercased()
    let date = Date()
    let store = RecipeInbox(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    var findings: SocialFindings {
        SocialReader.read(source: link, caption: "📍 Juniper Coffee | Eastside | Austin\nRecipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
    }

    @Test func aRoundupDescribesAllPendingPlacesAndThenJustTheRemainingOne() throws {
        let stops = SocialReader.read(source: link, caption: SocialEvidenceTests.roundup)
        var ticket = SocialTicket(owner: alice, source: link, findings: stops)
        #expect(ticket.title == "SAN + 1 more")
        #expect(ticket.reviewHeading == "2 cafes to try")
        ticket.excluded.insert(try #require(stops.cafes.first).id)
        ticket.confirm(.review)
        #expect(ticket.title == "La Macaria")
        #expect(ticket.reviewHeading == "A cafe to try")
    }

    @Test func repeatShareOnlyResumesAnOwnersExactAvailablePost() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var draft = SocialTicket(owner: alice, source: link, findings: findings)
        draft.confirm(.review)
        let held = try store.submitSocial(draft)
        let tracked = try #require(SocialPostLink("https://instagram.com/morning/reel/Abcde/?igsh=example"))
        #expect(try store.sharedPost(owner: alice, link: tracked) == held)
        let different = try #require(SocialPostLink("https://instagram.com/reel/abcde"))
        #expect(try store.sharedPost(owner: alice, link: different) == nil)
        try store.activate(alice, sharesEnabled: false)
        #expect(throws: RecipeImportError.self) { try store.sharedPost(owner: alice, link: tracked) }
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.sharedPost(owner: alice, link: tracked) }
        #expect(try store.sharedPost(owner: bob, link: tracked) == nil)
    }

    @Test func pendingRepeatShareMustRecognizeNewWarningsBeforeAnotherRead() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var original = try earlyCafeList()
        original.saveWhenReady(continuing: original)
        let queued = try store.submitSocial(original)
        let source = try #require(SocialPostLink(link))
        let host = SocialHostEvidence(caption: "External use only\nSong: Harbor Lantern Cafe", evidence: [], incomplete: false)
        let prior = try #require(try store.sharedPost(owner: alice, link: source))
        let proposal = try #require(SocialPostRequest.pendingCorrection(prior, owner: alice, link: source, host: host))
        #expect(proposal.senderRejections.recipes)
        #expect(proposal.senderRejections.excludes("Harbor Lantern Cafe"))
        #expect(proposal.findings == prior.findings)
        #expect(try store.sharedPost(owner: alice, link: source) == queued)
        let updated = try store.replaceSocial(proposal)
        #expect(updated.id == queued.id && updated.revision == queued.revision + 1)
        #expect(updated.media == .preview && updated.readOnDevice == true && updated.expires == queued.expires)
        #expect(SocialPostRequest.pendingCorrection(updated, owner: alice, link: source, host: host) == nil)
        let payload = String(decoding: try JSONEncoder().encode(updated), as: UTF8.self).lowercased()
        #expect(!payload.contains("lantern") && !payload.contains("external"))
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(queued) }
        var read = updated
        var checked = updated.findings
        checked.awaitingMedia = nil
        checked.recipes = findings.recipes
        checked.cafes.append(.init(name: "Harbor Lantern Cafe"))
        read.finishPost(checked)
        #expect(read.findings.recipes.isEmpty && read.findings.cafes == prior.findings.cafes)
        #expect(read.senderRejections.isEmpty && read.readyIDs(automatic: true).isEmpty)
        #expect(try store.replaceSocial(read).valid)
    }

    @Test func aRepeatWarningCanOnlyChangeAnUntouchedExactPendingShare() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let source = try #require(SocialPostLink(link))
        let other = try #require(SocialPostLink("https://www.instagram.com/share/reel/Other"))
        var original = try earlyCafeList()
        original.findings.cafes.append(.init(name: "Blue Oak"))
        original.saveWhenReady(continuing: original)
        let queued = try store.submitSocial(original)
        let host = SocialHostEvidence(caption: "Book: Blue Oak", evidence: [], incomplete: false)
        let credit = SocialHostEvidence(caption: "Song: Desert Nights", evidence: [], incomplete: true)
        #expect(SocialPostRequest.pendingCorrection(queued, owner: alice, link: source, host: nil) == nil)
        #expect(SocialPostRequest.pendingCorrection(queued, owner: alice, link: source, host: credit) == nil)
        #expect(SocialPostRequest.pendingCorrection(queued, owner: bob, link: source, host: host) == nil)
        #expect(SocialPostRequest.pendingCorrection(queued, owner: alice, link: other, host: host) == nil)
        let proposal = try #require(SocialPostRequest.pendingCorrection(queued, owner: alice, link: source, host: host))
        #expect(proposal.findings.cafes == [queued.findings.cafes[0]])
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(proposal) }
        try store.activate(alice)
        var finished = queued
        finished.interruptRead(URLError(.badServerResponse))
        let review = try store.replaceSocial(finished)
        #expect(review.action == .review && review.findings.cafes.count == 2)
        #expect(SocialPostRequest.pendingCorrection(review, owner: alice, link: source, host: host) == nil)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(proposal) }
        #expect(try store.sharedPost(owner: alice, link: source) == review)
    }

    @Test func correctingAnOfflineRepeatPreservesTheRetryAndDoesNotFollowAliases() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let source = try #require(SocialPostLink(link))
        let alias = try #require(SocialPostLink("https://www.instagram.com/reels/Abcde"))
        var first = SocialTicket(owner: alice, source: link, findings: .init())
        first.retainSenderChecks(.init(recipes: true), incomplete: false)
        first.requestPreview()
        first.readOnDevice = true
        first.interruptRead(URLError(.notConnectedToInternet))
        let queued = try store.submitSocial(first)
        #expect(try store.sharedPost(owner: alice, link: alias) == queued)
        let host = SocialHostEvidence(caption: "Album: Juniper Coffee", evidence: [], incomplete: true)
        #expect(SocialPostRequest.pendingCorrection(queued, owner: alice, link: alias, host: host) == nil)
        let update = try #require(SocialPostRequest.pendingCorrection(queued, owner: alice, link: source, host: host))
        let held = try store.replaceSocial(update)
        #expect(held.waitingForConnection && held.findings.isEmpty && held.findings.incomplete)
        #expect(held.senderRejections.recipes && held.senderRejections.excludes("Juniper Coffee"))
        #expect(held.expires == queued.expires && held.readOnDevice == true)
        #expect(try store.socialReport(owner: alice).tickets == [held])
        var finished = held
        var checked = findings
        checked.credit = try earlyCafeList().findings.credit
        finished.finishPost(checked)
        #expect(finished.action == .linkOnly && finished.senderRejections.isEmpty)
        #expect(try store.replaceSocial(finished).readyIDs(automatic: true).isEmpty)
    }

    @Test func aRepeatShareNamesOnlyCommittedResultsAndKeepsCreditWhenClearingPendingItems() throws {
        let short = "https://www.tiktok.com/t/fixture"
        let post = "https://www.tiktok.com/@studio/video/9876"
        let request = try #require(SocialPostLink(short))
        var result = SocialReader.read(source: short, caption: SocialEvidenceTests.spice)
        result.credit = SocialPreviewCredit(request: request, original: short, resolved: post)
        result.cafes.append(SocialCafe(name: "Unresolved", city: "Seattle"))
        let recipe = try #require(result.recipes.first)
        var ticket = SocialTicket(owner: alice, source: short, findings: result)
        ticket.reviewed.insert(recipe.id)
        ticket.confirm(.selection)
        ticket.minimize()
        #expect(ticket.savedItems.isEmpty)
        let record = UUID()
        ticket.complete(recipe.id, record: record)
        ticket.complete(recipe.id, record: record)
        #expect(ticket.savedItems.count == 1)
        #expect(ticket.savedItems.first?.name == recipe.drink.name)
        #expect(ticket.savedItems.first?.parts == recipe.selected.map(\.name))
        #expect(!ticket.isFinished && ticket.valid)
        ticket.clearUnfinished()
        #expect(ticket.creator == "@studio" && ticket.matchesPost(post))
        #expect(ticket.isFinished && ticket.findings.recipes.isEmpty)
        let encoded = try JSONEncoder().encode(ticket)
        #expect(try JSONDecoder().decode(SocialTicket.self, from: encoded) == ticket)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("Unresolved"))
        #expect(!String(decoding: encoded, as: UTF8.self).contains("cinnamon"))
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy["savedItemLabels"] = nil
        let earlier = try JSONDecoder().decode(SocialTicket.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(earlier.isFinished && earlier.savedItems.isEmpty && earlier.valid)
    }

    @Test func needsACurrentOwnerAndAnExplicitAction() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        #expect(try store.socialReport(owner: alice).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(ticket) }
        ticket.confirm(.whenReady)
        let first = try store.submitSocial(ticket)
        #expect(try store.submitSocial(ticket) == first)
        var repeatShare = SocialTicket(owner: alice, source: link + "?igsh=tracking", findings: findings)
        repeatShare.confirm(.whenReady)
        #expect(try store.submitSocial(repeatShare).id == first.id)
        #expect(try store.socialReport(owner: alice).tickets.count == 1)
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(ticket) }
        #expect(throws: RecipeImportError.self) { try store.socialReport(owner: alice) }
        #expect(try store.socialReport(owner: bob).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(first) }
        try store.activate(alice, sharesEnabled: false)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(ticket) }
        try store.activate(alice)
        try store.removeAll(for: alice)
        try store.activate(alice)
        #expect(try store.socialReport(owner: alice).tickets.isEmpty)
    }

    @Test func saveWhenReadySeparatesAConfirmedDrinkFromATiedLocation() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        let drink = try #require(ticket.findings.recipes.first)
        let cafe = try #require(ticket.findings.cafes.first)
        ticket.confirm(.whenReady)
        let initial = try store.submitSocial(ticket)
        var current = initial
        #expect(current.readyIDs(automatic: false).isEmpty)
        #expect(current.readyIDs(automatic: true) == [drink.id])
        let record = UUID()
        current.complete(drink.id, record: record)
        let one = try store.replaceSocial(current)
        #expect(one.completed == [drink.id:record])
        #expect(one.pendingIDs == [cafe.id])
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(initial) }
        let reopened = try #require(store.socialReport(owner: alice).tickets.first)
        #expect(reopened == one)
        #expect(reopened.findings.recipes.isEmpty)
        #expect(reopened.readyIDs(automatic: true).isEmpty)
        var resolved = reopened
        let place = SocialMapPlace(id: "branch", name: "Juniper Coffee", address: "Eastside, Austin",
                                   latitude: 30.25, longitude: -97.73, coffeeCategory: true)
        resolved.findings.cafes[0].choose(place)
        resolved.confirm(.selection)
        #expect(resolved.readyIDs(automatic: false) == [cafe.id])
        resolved.complete(cafe.id, record: UUID())
        let done = try store.replaceSocial(resolved)
        #expect(done.completed.count == 2 && done.pendingIDs.isEmpty)
        #expect(done.cafeSources.first?.placeID == "branch")
        #expect(try store.socialReport(owner: alice).tickets.first?.isFinished == true)
    }

    @Test func exclusionSurvivesCompletionAndAPartialReadCannotAutoSave() throws {
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        let drink = try #require(ticket.findings.recipes.first)
        ticket.excluded.insert(drink.id)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).isEmpty)
        #expect(!ticket.pendingIDs.contains(drink.id))
        var uncertain = SocialTicket(owner: alice, source: link, findings: findings)
        uncertain.findings.incomplete = true
        uncertain.confirm(.whenReady)
        #expect(uncertain.readyIDs(automatic: true).isEmpty)
        var missing = SocialTicket(owner: alice, source: link, findings: .init())
        missing.confirm(.whenReady)
        #expect(missing.action == nil)
        missing.confirm(.linkOnly)
        #expect(missing.action == .linkOnly && !missing.isFinished)
        #expect(missing.readyIDs(automatic: true).isEmpty)
    }

    private var portionedDrink: RecipeImport {
        RecipeImport(source: link, creator: "@guide", drink: .init(name: "Juniper Latte", items: [
            .init(name: "milk", amount: 150, unit: "ml"),
            .init(name: "espresso", amount: 2, unit: "shots"),
            .init(name: "salt", unit: "pinch"), .init(name: "ice"), .init(name: "cocoa (optional)"),
            .init(name: "cardamom", unit: "dash")
        ], steps: ["Shake and pour."]), warnings: ["Check the amounts and steps from the post."])
    }

    @Test func quickActionsLeaveUnresolvedPortionsForExplicitReview() {
        let batch = RecipePart(name: "Spiced Foam", items: [.init(name: "cream", amount: 30, unit: "ml"),
            .init(name: "honey", amount: 1, unit: "tsp")], steps: ["Whisk."])
        var complete = portionedDrink
        complete.components = [batch]
        complete.drink.items.append(.init(name: batch.name, amount: 15, unit: "ml", componentID: batch.id))
        let id = complete.id
        var unknown = complete
        unknown.drink.items.append(.init(name: "chocolate"))
        var dose = complete
        dose.drink.items[0].amount = nil
        var range = complete
        range.drink.items[0].amount = nil
        range.drink.items[0].unit = "120–150 ml"
        var serving = complete
        serving.drink.items[serving.drink.items.count - 1].amount = nil
        var method = complete
        method.components[0].steps = []
        var batchDose = complete
        batchDose.components[0].items[1].amount = nil

        for recipe in [unknown, dose, range, serving, method, batchDose] {
            var draft = SocialTicket(owner: alice, source: link, findings: .init(recipes: [recipe], draftSource: .narration))
            var caption = SocialTicket(owner: alice, source: link, findings: .init(recipes: [recipe], captionRecipe: id))
            #expect(draft.draftForConfirmation == nil && caption.captionForConfirmation == nil)
            draft.confirmDraft(id)
            caption.confirmCaption(id, checking: nil)
            #expect(draft.confirmed.isEmpty && caption.confirmed.isEmpty)
            draft.confirm(.whenReady)
            #expect(draft.readyIDs(automatic: true).isEmpty)
            draft.reviewed.insert(id)
            draft.confirm(.selection)
            #expect(draft.readyIDs(automatic: false) == [id])
        }
        var edited = SocialTicket(owner: alice, source: link, findings: .init(recipes: [batchDose], draftSource: .narration))
        edited.findings.recipes[0].components[0].items[1].amount = 2
        edited.confirmDraft(id)
        #expect(edited.readyIDs(automatic: false) == [id])
    }

    @Test func machineDraftWaitsForMediaWhileMeasuredCaptionCanBeConfirmedEarly() throws {
        let recipe = portionedDrink
        let credit = try earlyCafeList().findings.credit
        let first = SocialTicket(owner: alice, source: link, findings: .init(
            recipes: [recipe], credit: credit, draftSource: .narration, awaitingMedia: true))
        var draft = first
        #expect(draft.draftForConfirmation == nil)
        draft.confirmDraft(recipe.id)
        #expect(draft.reviewed.isEmpty && draft.readyIDs(automatic: true).isEmpty)
        draft.saveWhenReady(continuing: first)
        #expect(draft.media == .preview && draft.readyIDs(automatic: true).isEmpty)
        var finished = first.findings
        finished.awaitingMedia = nil
        draft.finishPost(finished)
        #expect(draft.draftForConfirmation?.id == recipe.id && draft.readyIDs(automatic: true).isEmpty)

        var caption = SocialTicket(owner: alice, source: link, findings: .init(
            recipes: [recipe], credit: credit, captionRecipe: recipe.id, awaitingMedia: true))
        caption.confirmCaption(recipe.id, checking: recipe)
        #expect(caption.checkingConfirmedRecipe && caption.readyIDs(automatic: true).isEmpty)
        var checked = caption.findings
        checked.awaitingMedia = nil
        var clean = caption
        clean.finishConfirmedVideo(.init(findings: checked, stage: .video))
        #expect(clean.readyIDs(automatic: true) == [recipe.id])
        checked.recipes[0].warn("Verify the corrected dose.")
        caption.finishConfirmedVideo(.init(findings: checked, stage: .video))
        #expect(caption.action == .review && caption.readyIDs(automatic: true).isEmpty)
    }

    private func earlyCafeList() throws -> SocialTicket {
        let request = try #require(SocialPostLink(link))
        let credit = try #require(SocialPreviewCredit(request: request, original: link,
                                                     resolved: "https://www.instagram.com/guide/reel/Abcde"))
        let first = SocialCafe(name: "Spruce Coffee", city: "Everett", area: "Riverfront")
        var ticket = SocialTicket(owner: alice, source: link, findings: .init(cafes: [first], credit: credit))
        ticket.findings.awaitingMedia = true
        ticket.needsLookup = true
        return ticket
    }

    @Test func leavingDuringAnEarlyLocationSearchFinishesTheSamePostOnce() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let first = try earlyCafeList()
        var ticket = first
        ticket.findings.cafes[0].resolve([.init(id: "one", name: "Spruce Coffee",
            address: "45 Dock St, Riverfront, Everett", latitude: 47, longitude: -122, coffeeCategory: true)])
        ticket.saveWhenReady(continuing: first)
        #expect(ticket.action == .whenReady && ticket.media == .preview && ticket.readOnDevice == true)
        #expect(!ticket.needsLookup && ticket.readyIDs(automatic: true).isEmpty)
        let pending = try store.submitSocial(ticket)
        #expect(try store.submitSocial(ticket) == pending)
        #expect(try store.socialReport(owner: alice).tickets == [pending])
        #expect(SocialPostRequest(pending, inbox: store, allowDevice: true)?.onDevice == true)
        #expect(SocialPostRequest(pending, inbox: store, allowDevice: false) == nil)
        try store.activate(bob)
        #expect(SocialPostRequest(pending, inbox: store, allowDevice: true) == nil)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(pending) }
        try store.activate(alice)
        var resumed = pending
        let names = ["Spruce Coffee", "Juniper Mill", "Shoreline Roasters"]
        let stops = names.map { SocialCafe(name: $0, city: "Everett", area: "Riverfront") }
        resumed.finishPost(.init(cafes: stops, credit: first.findings.credit))
        let finished = try store.replaceSocial(resumed)
        #expect(finished.id == first.id && finished.source == first.source && finished.valid)
        #expect(finished.readOnDevice == nil && finished.media == nil && finished.needsLookup)
        #expect(finished.findings.cafes.map(\.name) == names)
        #expect(try store.socialReport(owner: alice).tickets == [finished])
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(resumed) }
    }

    @Test func aSpecificAreaRefinesOneEarlyHintWhileOtherBranchesStaySeparate() throws {
        var first = try earlyCafeList()
        first.findings.cafes[0].area = ""
        let hint = first.findings.cafes[0]
        let branches = ["North End", "Market Square"].map {
            SocialCafe(name: hint.name, city: hint.city, area: $0)
        }
        let result = SocialFindings(cafes: branches, credit: first.findings.credit)
        var live = first
        live.checkVideo(.init(findings: result, stage: .video), against: first)
        #expect(live.findings.cafes.map(\.area) == ["North End", "Market Square"])
        #expect(live.findings.cafes.first?.id == hint.id && live.selectedIDs.isEmpty)
        #expect(live.findings.cafes.allSatisfy { $0.requiresLocationConfirmation == true })
        var left = first
        left.saveWhenReady(continuing: first)
        left.finishPost(result)
        #expect(left.findings.cafes.map(\.area) == ["North End", "Market Square"])
        #expect(left.findings.cafes.allSatisfy { $0.requiresLocationConfirmation == true })
        #expect(left.valid && left.readyIDs(automatic: true).isEmpty)
        var skipped = first
        skipped.excluded.insert(hint.id)
        skipped.checkVideo(.init(findings: result, stage: .video), against: first)
        #expect(skipped.pendingIDs.isEmpty)
    }

    @Test func aNeighborhoodCanMoveFromCityToAreaOnlyForTheSameVerifiedMapListing() throws {
        var preview = try earlyCafeList()
        let home = preview.findings.cafes[0]
        let shop = SocialMapPlace(id: "store", name: home.name, address: "11 Dock St, Riverfront, Everett",
                                  latitude: 47, longitude: -122, coffeeCategory: true,
                                  locality: home.city, district: home.area)
        preview.findings.cafes[0].city = home.area
        preview.findings.cafes[0].area = ""
        preview.findings.cafes[0].requiresLocationConfirmation = true
        preview.findings.cafes[0].resolve([shop])
        var other = shop
        other.id = "second"
        var disputed = shop
        disputed.district = "Market Square"
        for choices in [[shop], [other], [shop, other], [disputed], []] {
            var detail = SocialCafe(name: home.name, city: home.city, area: home.area)
            detail.requiresLocationConfirmation = true
            detail.resolve(choices)
            let full = SocialFindings(cafes: [detail], credit: preview.findings.credit)
            var live = preview
            live.checkVideo(.init(findings: full, stage: .video), against: preview)
            var resumed = preview
            resumed.saveWhenReady(continuing: preview)
            resumed.finishPost(full)
            #expect(resumed.valid)
            for ticket in [live, resumed] {
                #expect(ticket.selectedIDs.isEmpty)
                #expect(ticket.findings.cafes.count == (choices == [shop] ? 1 : 2))
                #expect(ticket.findings.cafes.contains { $0.city == home.city && $0.area == home.area })
            }
            if choices == [shop] {
                #expect(live.findings.cafes.first?.id == home.id)
                var confirmed = preview
                confirmed.findings.cafes[0].choose(shop)
                confirmed.checkVideo(.init(findings: full, stage: .video), against: preview)
                #expect(confirmed.findings.cafes.count == 1 && confirmed.findings.cafes[0].chosen == shop)
                #expect(confirmed.findings.cafes[0].city == home.area)
            }
        }
    }

    @Test func aCorroboratedNeighborhoodRefinesTheTaggedStoreWithoutBlendingBranches() throws {
        var first = try earlyCafeList()
        first.findings.cafes[0].area = ""
        first.findings.cafes[0].tag = .init(street: "82 Cedar St", district: "", alternateName: nil)
        let hint = first.findings.cafes[0]
        for street in ["82 Cedar Street", "91 Cedar Street"] {
            var refined = SocialCafe(name: hint.name, city: hint.city, area: "Old Market")
            refined.tag = .init(street: street, district: "", alternateName: nil)
            let result = SocialFindings(cafes: [refined], credit: first.findings.credit)
            var live = first
            live.checkVideo(.init(findings: result, stage: .video), against: first)
            var queued = first
            queued.saveWhenReady(continuing: first)
            queued.finishPost(result)
            for ticket in [live, queued] {
                #expect(ticket.findings.cafes.count == (street.starts(with: "82") ? 1 : 2))
                #expect(ticket.findings.cafes.contains { $0.area == "Old Market" && $0.tag?.street == street })
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
            #expect(live.findings.cafes.first?.id == hint.id)
        }
    }

    @Test func anExplicitContradictionRemovesOnlyDisprovedRowsFromAQueuedRead() throws {
        let first = try earlyCafeList()
        var queued = first
        queued.saveWhenReady(continuing: first)
        queued.finishPost(.init(credit: first.findings.credit), rejected: .init(cafes: true))
        #expect(queued.valid && queued.action == .linkOnly && queued.previewStatus == .noDetails)
        #expect(queued.findings.isEmpty && queued.findings.credit == first.findings.credit)
        #expect(queued.readyIDs(automatic: true).isEmpty && !queued.needsLookup)
    }

    @Test func twoStreetNumbersInOneDistrictRemainIndependentAcrossChecks() throws {
        var first = try earlyCafeList()
        first.findings.cafes[0].area = "Depot Square"
        first.findings.cafes[0].tag = .init(street: "8 Willow Rd", district: "", alternateName: nil)
        let original = first.findings.cafes[0]
        var other = SocialCafe(name: original.name, city: original.city, area: original.area)
        other.tag = .init(street: "88 Willow Rd", district: "", alternateName: nil)
        let result = SocialFindings(cafes: [other], credit: first.findings.credit)
        var live = first, queued = first
        live.checkVideo(.init(findings: result, stage: .video), against: first)
        queued.saveWhenReady(continuing: first)
        queued.finishPost(result)
        for ticket in [live, queued] {
            #expect(Set(ticket.findings.cafes.compactMap(\.tag?.street)) == ["8 Willow Rd", "88 Willow Rd"])
            #expect(ticket.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aCreditOnAnEmptyLinkIsBindingAcrossBothRetryAndReshare() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let short = "https://www.tiktok.com/t/SundayWalk"
        let request = try #require(SocialPostLink(short))
        let a = try #require(SocialPreviewCredit(request: request, original: short,
            resolved: "https://www.tiktok.com/@walker/video/753"))
        let b = try #require(SocialPreviewCredit(request: request, original: short,
            resolved: "https://www.tiktok.com/@baker/video/284"))
        var original = SocialTicket(owner: alice, source: short, findings: .init())
        original.requestPreview()
        original.finishPreview(.init(credit: a))
        let stored = try store.submitSocial(original)
        let moved = SocialFindings(cafes: [.init(name: "Another Coffee House")], credit: b)
        var pending = stored
        pending.requestPreview()
        pending.readOnDevice = true
        pending.finishPost(moved)
        #expect(pending.valid && pending.media == nil && pending.action == .linkOnly)
        #expect(pending.findings.credit == a && pending.findings.isEmpty)
        var other = SocialTicket(owner: alice, source: short, findings: moved)
        other.confirm(.review)
        #expect(throws: RecipeImportError.self) { try store.submitSocial(other) }
        #expect(try store.socialReport(owner: alice).tickets == [stored])
    }

    @Test func mediaFailuresCanOnlyBindTheCheckedShareAndItsOriginalRevision() throws {
        let source = "https://www.tiktok.com/t/Footpath"
        let request = try #require(SocialPostLink(source))
        let page = try #require(SocialPreviewCredit(request: request, original: source,
            resolved: "https://www.tiktok.com/@streetguide/video/983"))
        let original = SocialTicket(owner: alice, source: source, findings: .init())
        let fault = original.failedMedia(URLError(.timedOut), verified: page)
        #expect(SocialTicket.isConnectionFailure(fault))
        var live = original
        let accepted = live.retainVerifiedIdentity(from: fault)
        #expect(accepted)
        #expect(live.findings.credit == page && live.canCheckLink && live.findings.isEmpty)
        live.confirm(.linkOnly)
        #expect(live.valid && live.findings.credit == page && live.action == .linkOnly)
        var changed = original
        changed.revision += 1
        let stale = changed.retainVerifiedIdentity(from: fault)
        #expect(!stale)
        #expect(changed.findings.credit == nil)
        var other = SocialTicket(owner: alice, source: source, findings: .init())
        let unrelated = other.retainVerifiedIdentity(from: fault)
        #expect(!unrelated)
        #expect(other.findings.credit == nil)
        for error in [RecipeImportError.changedAccount as Error, CancellationError(), URLError(.cancelled)] {
            var cancelled = original
            cancelled.retainVerifiedIdentity(from: original.failedMedia(error, verified: page))
            #expect(cancelled.findings.credit == nil)
        }
        var blocked = original
        blocked.requestPreview()
        blocked.readOnDevice = true
        blocked.interruptRead(original.failedMedia(RecipeImportError.unreadable, verified: page))
        #expect(blocked.valid && blocked.action == .linkOnly && !blocked.waitingForConnection)
        #expect(blocked.findings.credit == page && blocked.readyIDs(automatic: true).isEmpty)
    }

    @Test func interruptedCaptionChecksKeepTheOriginalCluesPrivateAndReviewable() throws {
        let first = try earlyCafeList()
        var ticket = first
        ticket.saveWhenReady(continuing: first)
        ticket.interruptRead(URLError(.timedOut))
        #expect(ticket.waitingForConnection && !ticket.needsLookup && ticket.valid)
        #expect(ticket.findings == first.findings && ticket.readyIDs(automatic: true).isEmpty)
        let bytes = try JSONEncoder().encode(ticket)
        for failure in 0...2 {
            var failed = try JSONDecoder().decode(SocialTicket.self, from: bytes)
            switch failure {
            case 0: failed.interruptRead(URLError(.networkConnectionLost))
            case 1: failed.finishPreview(.init())
            default:
                let request = try #require(SocialPostLink(link))
                let different = try #require(SocialPreviewCredit(request: request, original: link,
                    resolved: "https://www.instagram.com/another/reel/Abcde"))
                failed.finishPost(.init(cafes: [.init(name: "Unrelated")], credit: different))
            }
            #expect(failed.action == .review && failed.findings.incomplete && failed.valid)
            #expect(failed.findings.cafes == first.findings.cafes && failed.findings.credit == first.findings.credit)
            #expect(failed.needsLookup && failed.readOnDevice == nil && failed.media == nil)
            #expect(failed.readyIDs(automatic: true).isEmpty)
        }
    }

    @MainActor @Test func anEmptyOrRejectedReadStillBindsItsOriginalPost() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let first = try earlyCafeList()
        let credit = try #require(first.findings.credit)
        let blank = SocialTicket(owner: alice, source: first.source, findings: .init())
        let request = try #require(SocialPostRequest(blank, inbox: store, directShare: true, allowDevice: true))
        for veto in [false, true] {
            let reading = SocialPostReader.Reading(findings: .init(credit: credit), stage: .frames,
                rejected: .init(recipes: veto, cafes: veto))
            let proposal = try #require(try request.proposal(blank, reading: reading, finishing: false, shared: true))
            var bookmark = proposal.ticket
            #expect(bookmark.findings.credit == credit && bookmark.findings.isEmpty)
            bookmark.confirm(.linkOnly)
            #expect(bookmark.findings.credit == credit && bookmark.valid)
        }
    }

    @Test func aBookmarkCannotForgetWhichCreatorWasCheckedWhileAReshareWaits() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let short = "https://www.tiktok.com/t/FirstLook"
        let link = try #require(SocialPostLink(short))
        let prior = try #require(SocialPreviewCredit(request: link, original: short,
            resolved: "https://www.tiktok.com/@paperbag/video/6157"))
        var bound = SocialTicket(owner: alice, source: short, findings: .init(credit: prior))
        bound.confirm(.linkOnly)
        #expect(bound.findings.credit == prior)
        bound.findings.credit = prior
        let saved = try store.submitSocial(bound)
        var changed = saved
        changed.findings.credit = nil
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(changed) }
        var pending = SocialTicket(owner: alice, source: short, findings: .init())
        pending.requestPreview()
        pending.readOnDevice = true
        let waiting = try store.submitSocial(pending)
        #expect(waiting.findings.credit == prior && waiting.media == .preview)
        #expect(waiting.readOnDevice == true && waiting.matchesPost(prior.canonical))
        #expect(try store.socialReport(owner: alice).tickets == [waiting])
    }

    @Test func aSecondShareWaitsForTheCaptionAlreadyBoundToTheSameVideo() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let original = try #require(SocialPostLink("https://www.tiktok.com/t/BoundTour"))
        let other = try #require(SocialPostLink("https://vm.tiktok.com/AnotherTour"))
        let target = "https://www.tiktok.com/@traveler/video/65470"
        func details(_ request: SocialPostLink) throws -> SocialFindings {
            let source = request.url.absoluteString
            let credit = try #require(SocialPreviewCredit(request: request, original: source, resolved: target))
            return SocialFindings(cafes: [.init(name: "Elm Coffee", city: "Oslo")], credit: credit)
        }
        var first = SocialTicket(owner: alice, source: original.url.absoluteString, findings: try details(original))
        first.findings.awaitingMedia = true
        first.saveWhenReady(continuing: first)
        let waiting = try store.submitSocial(first)
        var second = SocialTicket(owner: alice, source: other.url.absoluteString, findings: .init())
        second.requestPreview()
        second.readOnDevice = true
        var returned = try store.submitSocial(second)
        returned.finishPost(try details(other))
        #expect(try store.replaceSocial(returned) == waiting)
        #expect(try store.socialReport(owner: alice).tickets == [waiting])
    }

    @Test func aRicherAliasRescuesAPendingCaptionBeforeOrAfterItsFirstTimeout() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let first = try earlyCafeList()
        let extra = SocialCafe(name: "Birch Roasters", city: "Everett")
        for interrupted in [false, true] {
            var caption = first
            caption.retainSenderChecks(.init(recipes: interrupted), incomplete: false)
            caption.saveWhenReady(continuing: caption)
            var alias = SocialTicket(owner: alice, source: "https://www.instagram.com/share/reel/LaterEntry", findings: .init())
            alias.retainSenderChecks(.init(recipes: !interrupted), incomplete: false)
            alias.requestPreview()
            alias.readOnDevice = true
            if interrupted { alias = try store.submitSocial(alias) }
            var pending = try store.submitSocial(caption)
            if interrupted {
                pending.interruptRead(URLError(.timedOut))
                pending = try store.replaceSocial(pending)
            } else { alias = try store.submitSocial(alias) }
            var full = SocialReader.read(source: alias.source,
                caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
            #expect(full.recipes.count == 1)
            full.credit = first.findings.credit
            full.cafes = [extra]
            alias.finishPost(full)
            let saved = try store.replaceSocial(alias)
            #expect(saved.id == pending.id && saved.source == pending.source)
            #expect(saved.media == nil && saved.action == .review && saved.needsLookup)
            #expect(saved.valid && saved.findings.incomplete && saved.findings.recipes.isEmpty)
            #expect(saved.findings.cafes == [extra] + first.findings.cafes)
            #expect(saved.readyIDs(automatic: true).isEmpty)
            #expect(throws: RecipeImportError.changedAccount) { try store.replaceSocial(pending) }
            #expect(try store.socialReport(owner: alice).tickets == [saved])
            try store.discardSocial(saved)
        }
    }

    @Test func aLateAliasCannotRewriteAnEditedOrFinishedReviewOrFollowAnAccountSwitch() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        for finished in [false, true] {
            var first = try earlyCafeList()
            first.findings.cafes[0].tip = "My note"
            first.confirm(.review)
            var saved = try store.submitSocial(first)
            var alias = SocialTicket(owner: alice, source: "https://www.instagram.com/share/reel/LastEntry", findings: .init())
            alias.requestPreview()
            alias.readOnDevice = true
            alias = try store.submitSocial(alias)
            if finished {
                saved.complete(saved.findings.cafes[0].id, record: UUID())
                saved = try store.replaceSocial(saved)
                #expect(saved.isFinished)
            }
            alias.finishPost(.init(cafes: [.init(name: "Birch Roasters", city: "Everett")], credit: first.findings.credit))
            try store.activate(bob)
            #expect(throws: RecipeImportError.changedAccount) { try store.replaceSocial(alias) }
            #expect(try store.socialReport(owner: bob).tickets.isEmpty)
            try store.activate(alice)
            #expect(try store.replaceSocial(alias) == saved)
            #expect(try store.socialReport(owner: alice).tickets == [saved])
            try store.discardSocial(saved)
        }
    }

    private let rolledBack = "Recipe: Winter Pine Latte\n135 ml oat milk\n25 ml espresso\nWhisk well."
    private let retained = "Recipe: Citrus Tea\n180 ml black tea\n1 tsp lemon juice\nStir well."

    private func withdrawal(forDrink: Bool) -> SocialHostEvidence {
        let text = forDrink ? rolledBack + "\nPlease disregard this recipe."
                            : "We visited Blue Finch Coffee in Bayhaven.\nWe never went to this cafe."
        return .init(caption: text, evidence: [], incomplete: false)
    }

    @MainActor @Test func aCorrectionInOneShareFragmentDoesNotSuppressOtherMatches() async throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let post = try #require(SocialPostLink(link))
        let credit = try #require(earlyCafeList().findings.credit)
        var pending = SocialTicket(owner: alice, source: link, findings: .init())
        let first = try #require(SocialPostRequest(pending, inbox: store, directShare: true,
                                                   host: withdrawal(forDrink: true), allowDevice: true))
        pending = first.applyingSenderChecks(to: pending)
        pending.requestPreview()
        pending.readOnDevice = true
        let queued = try store.submitSocial(pending)
        // A new drink correction can arrive on a repeat share too.
        var unfiltered = queued
        unfiltered.clearSenderChecks()
        let drinkOnly = try #require(SocialPostRequest.pendingCorrection(unfiltered, owner: alice, link: post,
                                                                        host: withdrawal(forDrink: true)))
        #expect(drinkOnly.senderRejections.excludesDrink("WINTER PINE LATTE"))
        #expect(!drinkOnly.senderRejections.excludesDrink("Citrus Tea"))
        #expect(!drinkOnly.senderRejections.excludes("Winter Pine Latte"))
        let changed = try #require(SocialPostRequest.pendingCorrection(queued, owner: alice, link: post,
                                                                       host: withdrawal(forDrink: false)))
        let retry = try store.replaceSocial(changed)
        for drink in [true, false] {
            #expect(SocialPostRequest.pendingCorrection(retry, owner: alice, link: post,
                                                        host: withdrawal(forDrink: drink)) == nil)
        }
        let data = try JSONEncoder().encode(retry)
        let json = String(decoding: data, as: UTF8.self).lowercased()
        #expect(!json.contains("pine") && !json.contains("finch") && !json.contains("disregard"))
        let restored = try JSONDecoder().decode(SocialTicket.self, from: data)
        let pair = rolledBack + "\n" + retained
        let page = SocialPublicPost(page: post, credit: credit, caption: pair,
                                    movie: URL(string: "https://scontent.cdninstagram.com/unit.mp4"))
        let reader = SocialDeviceReader(load: { _ in page }, senderRejections: restored.senderRejections,
                                        inspect: { _ in .init(framesDecoded: 1) })
        let read = try await reader.read(post, owner: alice, inbox: store, finalOnly: true)
        #expect(read.findings.recipes.map(\.drink.name) == ["Citrus Tea"])
        var complete = SocialReader.read(source: link, caption: pair)
        try #require(complete.recipes.count == 2)
        complete.credit = credit
        complete.cafes = [.init(name: "Blue Finch Coffee"), .init(name: "Winter Pine Latte"),
                          .init(name: "Sunlit Cafe")]
        var finished = restored
        finished.finishPost(complete)
        #expect(finished.findings.recipes.map(\.drink.name) == ["Citrus Tea"])
        #expect(finished.findings.cafes.map(\.name) == ["Winter Pine Latte", "Sunlit Cafe"])
        #expect(finished.senderRejections.isEmpty && restored.permitsReadResult(finished))
        var stale = finished
        stale.findings.recipes = complete.recipes
        #expect(!restored.permitsReadResult(stale))
        #expect(try store.replaceSocial(finished).valid)
    }

    @Test func aLateWithdrawalFollowsTheOriginalRowAcrossEditsAndLeavesTheOtherDrink() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var pair = SocialReader.read(source: link, caption: rolledBack + "\n" + retained)
        pair.credit = try earlyCafeList().findings.credit
        try #require(pair.recipes.count == 2)
        let original = SocialTicket(owner: alice, source: link, findings: pair)
        let request = try #require(SocialPostRequest(SocialTicket(owner: alice, source: link, findings: .init()),
                                                     inbox: store, directShare: true,
                                                     host: withdrawal(forDrink: true), allowDevice: true))
        let filtered = request.applyingSenderChecks(to: original)
        let survivor = pair.recipes[1]
        #expect(filtered.findings.recipes == [survivor])
        var merged = filtered
        merged.checkVideo(.init(findings: pair, stage: .video), against: filtered)
        #expect(merged.findings.recipes == [survivor])
        var edited = original
        edited.findings.recipes[0].drink.name = "My morning drink"
        edited.reviewed = Set(pair.recipes.map(\.id))
        let late = SocialPostReader.Reading(findings: pair, stage: .video, rejected: filtered.senderRejections)
        edited.checkVideo(late, against: original)
        #expect(edited.findings.recipes.count == 2 && edited.findings.recipes.last == survivor)
        #expect(edited.findings.recipes.first?.drink.name == "My morning drink")
        #expect(edited.findings.recipes.first?.warnings.isEmpty == false)
        #expect(edited.reviewed == [survivor.id] && edited.draftForConfirmation == nil)
    }

    @Test func aCompletedAliasRemembersAnExcludedTitleEvenIfItsOtherDraftIsUnchanged() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let credit = try #require(earlyCafeList().findings.credit)
        func draft(_ source: String) -> SocialFindings {
            var value = SocialReader.read(source: source, caption: retained)
            value.credit = credit
            return value
        }
        var first = SocialTicket(owner: alice, source: link, findings: draft(link))
        first.findings.awaitingMedia = true
        first.saveWhenReady(continuing: first)
        let pending = try store.submitSocial(first)
        var other = SocialTicket(owner: alice, source: "https://www.instagram.com/share/reel/Shorter", findings: .init())
        let request = try #require(SocialPostRequest(other, inbox: store, directShare: true,
                                                     host: withdrawal(forDrink: true), allowDevice: true))
        let verdict = request.applyingSenderChecks(to: other).senderRejections
        other.requestPreview()
        other.readOnDevice = true
        other = try store.submitSocial(other)
        other.finishPost(draft(other.source), rejected: verdict)
        let merged = try store.replaceSocial(other, rejected: verdict)
        #expect(merged.id == pending.id && merged.media == .preview)
        var resumed = try #require(store.socialReport(owner: alice).tickets.first)
        var fresh = SocialReader.read(source: link, caption: retained + "\n" + rolledBack)
        try #require(fresh.recipes.count == 2)
        fresh.credit = credit
        resumed.finishPost(fresh)
        #expect(resumed.findings.recipes.map(\.drink.name) == ["Citrus Tea"])
        #expect(try store.replaceSocial(resumed).valid)
    }

    @MainActor @Test func anEmptyPartialCheckSurvivesAReopenButNeverTaintsTheNextRead() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let credit = try #require(earlyCafeList().findings.credit)
        let empty = SocialFindings(credit: credit)
        let blank = SocialTicket(owner: alice, source: link, findings: .init())
        let request = try #require(SocialPostRequest(blank, inbox: store, directShare: true, allowDevice: true))
        for stage in [SocialPostReader.Reading.Stage.frames, .partial, .details, .captionOnly, .photos, .video] {
            let partial = stage != .video && stage != .photos
            let result = SocialPostReader.Reading(findings: empty, stage: stage)
            let direct = try #require(try request.proposal(blank, reading: result, finishing: false, shared: true))
            var kept = direct.ticket
            kept.keepCheckedLink(incomplete: !stage.checkedMedia)
            #expect(kept.valid && kept.checkedPartOfLink == partial && kept.findings.credit == credit)
            #expect(kept.media == nil && kept.readOnDevice == nil && kept.canCheckLink)
            var pending = blank
            pending.requestPreview()
            pending.readOnDevice = true
            let read = try #require(try request.proposal(pending, reading: result, finishing: true, shared: true))
            let data = try JSONEncoder().encode(read.ticket)
            var restored = try JSONDecoder().decode(SocialTicket.self, from: data)
            #expect(restored.valid && restored.action == .linkOnly && restored.previewStatus == .noDetails)
            #expect(restored.findings.incomplete == partial && restored.findings.credit == credit)
            #expect(restored.canCheckLink && restored.readyIDs(automatic: true).isEmpty)
            var reshared = restored
            reshared.retainSenderChecks(.init(), incomplete: true)
            reshared.requestPreview()
            #expect(reshared.findings.incomplete && !reshared.checkedPartOfLink)
            restored.requestPreview()
            restored.readOnDevice = true
            #expect(!restored.findings.incomplete && restored.previewStatus == nil)
            var fresh = findings
            fresh.credit = credit
            var finished = restored
            finished.finishPost(fresh)
            #expect(!finished.findings.incomplete && restored.permitsReadResult(finished))
        }
    }

    @Test func aFreshRecipeIDAloneDoesNotReplaceThePendingCaption() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let credit = try #require(earlyCafeList().findings.credit)
        func recipe(_ source: String) -> SocialFindings {
            var found = SocialReader.read(source: source,
                caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
            found.credit = credit
            return found
        }
        var first = SocialTicket(owner: alice, source: link, findings: recipe(link))
        first.findings.awaitingMedia = true
        first.saveWhenReady(continuing: first)
        let pending = try store.submitSocial(first)
        #expect(pending.media == .preview)
        var alias = SocialTicket(owner: alice, source: "https://www.instagram.com/share/reel/OtherDraft", findings: .init())
        alias.requestPreview()
        alias.readOnDevice = true
        alias = try store.submitSocial(alias)
        alias.finishPost(recipe(alias.source))
        #expect(alias.findings.recipes.first?.id != pending.findings.recipes.first?.id)
        #expect(try store.replaceSocial(alias) == pending)
        #expect(try store.socialReport(owner: alice).tickets == [pending])
    }

    @Test func earlyBranchHintsDoNotHideLaterAddressesOrApplyAChoiceToBoth() throws {
        var first = try earlyCafeList()
        let original = first.findings.cafes[0]
        let early = SocialMapPlace(id: "broad", name: original.name, address: "26 Wharf, Riverfront, Everett",
                                   latitude: 47, longitude: -122, coffeeCategory: true)
        first.findings.cafes[0].resolve([early])
        #expect(first.findings.cafes.first?.chosen == early)
        let details = ["8 Main St", "21 Main St"].map { street in
            var result = SocialCafe(name: original.name, city: original.city, area: original.area)
            result.tag = .init(street: street, district: "", alternateName: nil)
            result.requiresLocationConfirmation = true
            return result
        }
        for count in [1, 2] {
            let match = SocialFindings(cafes: Array(details.prefix(count)), credit: first.findings.credit)
            var live = first
            live.checkVideo(.init(findings: match, stage: .video), against: first)
            var queued = first
            queued.saveWhenReady(continuing: first)
            queued.finishPost(match)
            #expect(live.findings.cafes.first?.id == original.id)
            for item in [live, queued] {
                #expect(item.findings.cafes.compactMap(\.tag?.street) == details.prefix(count).compactMap(\.tag?.street))
                #expect(item.selectedIDs.isEmpty)
                #expect(item.findings.cafes.allSatisfy { $0.requiresLocationConfirmation == true })
            }
            var skipped = first
            skipped.excluded.insert(original.id)
            skipped.checkVideo(.init(findings: match, stage: .video), against: first)
            #expect(skipped.pendingIDs.isEmpty)
        }
        var revised = first
        revised.findings.cafes[0].choose(early)
        revised.checkVideo(.init(findings: .init(cafes: [details[0]], credit: first.findings.credit),
                                 stage: .video), against: first)
        #expect(revised.findings.cafes.count == 1 && revised.findings.cafes[0].chosen == early)
    }

    @MainActor @Test func aDistrictDisputeAtAnOtherwiseIdenticalNumberedShopNeedsManualReview() async throws {
        var preview = try earlyCafeList()
        var hint = preview.findings.cafes[0]
        hint.requiresLocationConfirmation = true
        hint.name = "Rain, Cedar & Co Coffee Shop"
        hint.tag = .init(street: "42 Cedar Ave", district: "", alternateName: nil)
        let shop = SocialMapPlace(id: "known", name: "Rain, Cedar & Co", address: "42 Cedar Avenue, Everett, WA",
                                  latitude: 47, longitude: -122, coffeeCategory: true, locality: "Everett", district: "Port")
        var wrongBranch = shop
        wrongBranch.id = "another"
        wrongBranch.address = "46 Cedar Avenue, Everett, WA"
        var wrongCity = shop
        wrongCity.locality = "Bellevue"
        wrongCity.address = "42 Cedar Avenue, Bellevue, WA"
        var wrongShop = shop
        wrongShop.name = "Cedar & Co"
        var copy = shop
        copy.id = "duplicate"
        var nearby = shop
        nearby.coffeeCategory = false
        var broad = hint
        broad.tag = nil
        broad.resolve([shop])
        #expect(broad.differentDistrict == nil)
        for response in [[shop], [shop, copy], [wrongBranch], [wrongCity], [wrongShop], [nearby]] {
            var result = hint
            let matches = try await SocialMapLookup.matches(for: result) { _ in response }
            result.resolve(matches)
            #expect(result.differentDistrict == (response == [shop] ? shop : nil))
            #expect(result.taggedMatch == nil && result.choices.isEmpty && result.selectedID == nil)
        }
        preview.findings.cafes[0] = hint
        var expanded = hint
        expanded.resolve([shop])
        let full = SocialFindings(cafes: [expanded], credit: preview.findings.credit)
        var live = preview
        live.checkVideo(.init(findings: full, stage: .video), against: preview)
        live.confirm(.review)
        var resumed = preview
        resumed.saveWhenReady(continuing: preview)
        resumed.finishPost(full)
        for var ticket in [live, resumed] {
            #expect(ticket.valid && ticket.taggedPlaceToConfirm == nil)
            #expect(ticket.findings.cafes.first?.differentDistrict == shop)
            #expect(ticket.readyIDs(automatic: true).isEmpty)
            ticket.findings.cafes[0].differentDistrict = wrongBranch
            #expect(!ticket.valid)
            ticket.findings.cafes[0].choose(shop)
            #expect(ticket.valid && ticket.findings.cafes.first?.chosen == shop)
        }
    }

    @Test func aNewAddressConflictCanRevokeOnlyAnAutomaticChoice() throws {
        let first = try earlyCafeList()
        let original = first.findings.cafes[0]
        let automatic = SocialMapPlace(id: "first", name: original.name, address: "16 Dock St, Riverfront, Everett",
                                      latitude: 47, longitude: -122, coffeeCategory: true)
        var contrary = SocialMapPlace(id: "second", name: original.name, address: "Eastside, Everett",
                                     latitude: 47, longitude: -122, coffeeCategory: true)
        contrary.district = "Eastside"
        var place = SocialCafe(name: original.name, city: original.city, area: original.area, tip: "Try the pour-over")
        place.directoryChecked = true
        place.requiresLocationConfirmation = true
        place.differentDistrict = contrary
        let full = SocialFindings(cafes: [place], credit: first.findings.credit)
        var ticket = first
        ticket.findings.cafes[0].resolve([automatic])
        #expect(ticket.findings.cafes.first?.chosen == automatic)
        ticket.checkVideo(.init(findings: full, stage: .video), against: first)
        #expect(ticket.findings.cafes.count == 1 && ticket.selectedIDs.isEmpty)
        #expect(ticket.findings.cafes.first?.id == original.id)
        #expect(ticket.findings.cafes.first?.tip == place.tip)
        #expect(ticket.findings.cafes.first?.differentDistrict == contrary)
        #expect(ticket.findings.cafes.first?.directoryChecked == true)
        var confirmed = first
        confirmed.findings.cafes[0].choose(automatic)
        confirmed.checkVideo(.init(findings: full, stage: .video), against: first)
        #expect(confirmed.findings.cafes.first?.chosen == automatic)
        #expect(confirmed.findings.cafes.first?.differentDistrict == nil)
        var queued = first
        queued.findings.cafes[0].tip = "Order at the back."
        queued.findings.cafes[0].tag = .init(street: "9 Port St", district: "", alternateName: nil)
        queued.saveWhenReady(continuing: queued)
        queued.finishPost(.init(cafes: [original], credit: first.findings.credit))
        #expect(queued.findings.cafes.first?.tip == "Order at the back.")
        #expect(queued.findings.cafes.first?.tag?.street == "9 Port St")
        #expect(queued.findings.cafes.first?.requiresLocationConfirmation == true)
    }

    @Test func finishingTheFirstMapLookupStillLeavesTheMoviePendingUnlessTheUserChooses() throws {
        let first = try earlyCafeList()
        let place = SocialMapPlace(id: "one", name: "Spruce Coffee", address: "2 Dock St, Riverfront, Everett",
                                   latitude: 47, longitude: -122, coffeeCategory: true)
        var found = first
        found.findings.cafes[0].resolve([place])
        found.needsLookup = false
        #expect(found.findings.cafes[0].chosen == place)
        #expect(found.canContinueReading(first) && !found.canContinueReading(nil))
        var leaving = found
        leaving.saveWhenReady(continuing: first)
        #expect(leaving.media == .preview && leaving.readyIDs(automatic: true).isEmpty)

        var other = first
        other.findings.cafes.append(SocialCafe(name: "Elm Roasters", city: "Everett"))
        var changed = other
        changed.findings.cafes[0].resolve([place])
        changed.findings.cafes[1].choose(.init(id: "picked", name: "Elm Roasters", address: "4 Mill St, Everett",
            latitude: 47, longitude: -122, coffeeCategory: true))
        changed.needsLookup = false
        #expect(!changed.canContinueReading(other))
        changed.saveWhenReady(continuing: other)
        #expect(changed.readOnDevice == nil && changed.media == nil)
        #expect(changed.readyIDs(automatic: true) == [other.findings.cafes[1].id])
        #expect(changed.findings.cafes[0].choices == [place] && changed.findings.cafes[0].chosen == nil)
    }

    @Test func aLaterConflictingDoseCannotAutoSaveAnEarlyRecipeBesideACafe() throws {
        var first = try earlyCafeList()
        first.findings.recipes = findings.recipes
        let written = try #require(first.findings.recipes.first)
        let dose = try #require(written.drink.items.firstIndex(where: { $0.name == "maple syrup" }))
        #expect(written.isCompleteForSocialSave && written.drink.items[dose].amount == 15)
        var ticket = first
        ticket.saveWhenReady(continuing: first)
        ticket.minimize()
        #expect(ticket.valid && ticket.media == .preview && ticket.readyIDs(automatic: true).isEmpty)
        var late = first.findings
        late.recipes = findings.recipes
        late.recipes[0].drink.items[dose].amount = 25
        ticket.finishPost(late)
        let review = try #require(ticket.findings.recipes.first)
        #expect(ticket.media == nil && ticket.needsLookup && ticket.findings.cafes.count == 1)
        #expect(ticket.findings.incomplete && ticket.readyIDs(automatic: true).isEmpty)
        #expect(review.drink.items[dose].amount == 15 && !review.warnings.isEmpty)
        #expect(!ticket.selectedIDs.contains(review.id) && ticket.captionForConfirmation == nil)

        let cafe = try #require(first.findings.cafes.first)
        var skipped = first
        skipped.excluded.insert(cafe.id)
        skipped.saveWhenReady(continuing: first)
        #expect(skipped.media == nil && skipped.findings.cafes.isEmpty)
        #expect(skipped.readyIDs(automatic: true).isEmpty && !skipped.selectedIDs.contains(written.id))
        var picked = first
        picked.findings.cafes[0].choose(.init(id: "branch", name: cafe.name, address: "4 Mill St, Everett",
            latitude: 47, longitude: -122, coffeeCategory: true))
        picked.saveWhenReady(continuing: first)
        #expect(picked.readyIDs(automatic: true) == [cafe.id])
        var verified = first
        verified.reviewed.insert(written.id)
        verified.saveWhenReady(continuing: first)
        #expect(verified.readyIDs(automatic: true) == [written.id])
    }

    @Test func aDecoratedTitleDoesNotCreateAnotherCopyOfTheSameMeasuredDrink() throws {
        var early = try earlyCafeList()
        early.findings.recipes = findings.recipes
        early.findings.recipes[0].drink.name += " ☀️"
        let original = early.findings.recipes[0]
        for sharedPortions in [true, false] {
            var later = early.findings
            later.recipes = findings.recipes
            if !sharedPortions {
                later.recipes[0].drink.items = [.init(name: "lime", amount: 8, unit: "ml"),
                                                 .init(name: "tea", amount: 90, unit: "ml")]
            }
            var resumed = early
            resumed.saveWhenReady(continuing: early)
            resumed.finishPost(later)
            var live = early
            live.checkVideo(.init(findings: later, stage: .video), against: early)
            for ticket in [resumed, live] {
                #expect(ticket.findings.recipes.count == (sharedPortions ? 1 : 2))
                #expect(ticket.findings.recipes.contains { $0.id == original.id })
                #expect(ticket.readyIDs(automatic: true).isEmpty)
            }
        }
    }

    @Test func aReReadCannotDropHostOnlyCluesOrRelaxTheOriginalReview() throws {
        var first = try earlyCafeList()
        first.findings.incomplete = true
        first.findings.recipes = findings.recipes
        _ = try #require(first.findings.recipes.first)
        first.findings.recipes[0].sourceText = "only transient text"
        var pending = first
        pending.saveWhenReady(continuing: first)
        pending.minimize()
        #expect(pending.valid && pending.media == .preview)
        let encoded = try JSONEncoder().encode(pending)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("only transient text"))
        var different = pending
        different.finishPost(.init(cafes: [.init(name: "Another place")], credit: first.findings.credit))
        #expect(different.findings.cafes.count == 2 && different.findings.recipes.count == 1)
        #expect(different.valid && different.findings.incomplete && different.readyIDs(automatic: true).isEmpty)
        var same = pending.findings
        same.incomplete = false
        pending.finishPost(same)
        #expect(pending.findings.incomplete && pending.readyIDs(automatic: true).isEmpty)
    }

    @Test func leavingAfterOneConfirmedChoiceCannotApproveOtherRowsOrStrandTheChoice() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var first = try earlyCafeList()
        first.findings.recipes = findings.recipes
        first.findings.cafes.append(.init(name: "Driftwood", city: "Everett"))
        let chosen = SocialMapPlace(id: "explicit", name: "Spruce Coffee", address: "16 Wharf Rd, Everett",
                                    latitude: 47, longitude: -122, coffeeCategory: true)
        var live = first
        live.findings.cafes[0].choose(chosen)
        live.saveWhenReady(continuing: first)
        _ = try store.submitSocial(live)
        var later = try #require(store.socialReport(owner: alice).tickets.first)
        #expect(later.media == nil && later.findings.awaitingMedia != true)
        #expect(later.confirmed == [first.findings.cafes[0].id])
        #expect(later.readyIDs(automatic: true) == later.confirmed)
        later.findings.cafes[1].resolve([.init(id: "second", name: "Driftwood", address: "22 Wharf Rd, Everett",
                                             latitude: 47, longitude: -122, coffeeCategory: true)])
        #expect(later.readyIDs(automatic: true) == later.confirmed)
        later.complete(first.findings.cafes[0].id, record: UUID())
        #expect(later.readyIDs(automatic: true).isEmpty && !later.isFinished)
        #expect(try store.replaceSocial(later).pendingIDs == later.pendingIDs)
    }

    @Test func anEarlyCheckCannotReplaceDecisionsEditsOrAnotherOwnersFindings() throws {
        let first = try earlyCafeList()
        var selected = first
        let row = try #require(first.findings.cafes.first)
        selected.findings.cafes[0].choose(.init(id: "branch", name: row.name, address: "2 Dock St, Everett",
            latitude: 47, longitude: -122, coffeeCategory: true))
        selected.saveWhenReady(continuing: first)
        #expect(selected.confirmed == [row.id] && selected.media == nil && selected.readOnDevice == nil)
        var skipped = first
        skipped.findings.cafes.append(SocialCafe(name: "A second place"))
        let before = skipped
        skipped.excluded.insert(row.id)
        skipped.saveWhenReady(continuing: before)
        #expect(skipped.findings.cafes.count == 1 && skipped.media == nil && skipped.readOnDevice == nil)
        var mixed = first
        mixed.findings.recipes = findings.recipes
        let initial = mixed
        _ = try #require(initial.findings.recipes.first)
        mixed.findings.recipes[0].drink.name = "Personal edit"
        mixed.saveWhenReady(continuing: initial)
        #expect(mixed.findings.recipes[0].drink.name == "Personal edit" && mixed.media == nil)
        let other = SocialTicket(owner: bob, source: first.source, findings: first.findings, id: first.id)
        for prior in [other, try earlyCafeList()] {
            var copy = first
            copy.saveWhenReady(continuing: prior)
            #expect(copy.media == nil && copy.readOnDevice == nil)
        }
    }

    @Test func saveWhenReadyHonorsABranchAlreadyChosenBeforeLeaving() throws {
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        let cafe = try #require(ticket.findings.cafes.first)
        let place = SocialMapPlace(id: "picked", name: cafe.name, address: "Eastside, Austin",
                                   latitude: 30.25, longitude: -97.73, coffeeCategory: true)
        var unconfirmed = ticket
        ticket.findings.cafes[0].choose(place)
        ticket.confirm(.whenReady)
        #expect(ticket.readyIDs(automatic: true).contains(cafe.id))
        unconfirmed.confirm(.whenReady)
        unconfirmed.findings.cafes[0].choose(place)
        #expect(!unconfirmed.readyIDs(automatic: true).contains(cafe.id))
    }

    @Test func aSeparateCafeSlideDoesNotHoldUpACompleteWrittenRecipe() throws {
        let written = "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice."
        let results = SocialReader.read(source: link, caption: written,
                                        supplemental: [.init(kind: .slide, position: 1, text: "📍 Juniper Coffee | Austin")])
        let drink = try #require(results.recipes.first)
        var ticket = SocialTicket(owner: alice, source: link, findings: results)
        ticket.confirm(.whenReady)
        #expect(ticket.findings.cafes.count == 1)
        #expect(ticket.readyIDs(automatic: true) == [drink.id])
        let second = SocialReader.read(source: link, caption: written, supplemental: [
            .init(kind: .slide, position: 1, text: "Recipe: Iced tea\n3 g black tea\n120 ml water\nSteep and pour.")
        ])
        #expect(second.recipes.count == 2)
        #expect(second.recipes.filter(\.isCompleteForSocialSave).map(\.drink.name) == ["Maple cold brew"])
    }

    @Test func aLongKeptLinkCanStillBecomeAFreshReview() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var linkOnly = SocialTicket(owner: alice, source: link, findings: .init(),
                                    created: Date().addingTimeInterval(-10 * 86_400))
        linkOnly.confirm(.linkOnly)
        var pending = try store.submitSocial(linkOnly)
        pending.findings = findings
        pending.confirm(.review)
        pending = try store.replaceSocial(pending)
        let report = try store.socialReport(owner: alice)
        #expect(report.tickets.first?.id == pending.id)
        #expect(pending.expires > Date().addingTimeInterval(6 * 86_400))
    }

    @Test func exportDistinguishesAnUnusedInboxFromSomebodyElsesRecords() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        #expect(try store.socialExport(owner: alice).tickets.isEmpty)
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        ticket.confirm(.review)
        let saved = try store.submitSocial(ticket)
        let exported = try store.socialExport(owner: alice)
        #expect(exported.unreadable == 0 && exported.tickets == [saved])
        #expect(exported.tickets.first?.findings.recipes.first?.sourceText.isEmpty == true)
        try store.activate(bob)
        #expect(try store.socialExport(owner: bob).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.socialExport(owner: alice) }
        #expect(throws: RecipeImportError.self) { try store.socialReport(owner: alice) }
        try store.activate(alice, sharesEnabled: false)
        #expect(try store.socialExport(owner: alice).tickets == [saved])
        #expect(throws: RecipeImportError.self) { try store.socialExport(owner: "guest") }
    }

    @Test func mediaExpiresIndependentlyAndCannotBeOpenedByTheNextAccount() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var pending = SocialTicket(owner: alice, source: link, findings: .init())
        pending.media = .movie
        pending.confirm(.whenReady)
        let input = store.root.appendingPathComponent("input.mov")
        try Data([17, 2, 3]).write(to: input)
        let current = try store.submitSocial(pending, movie: input)
        let url = try store.socialMovie(current)
        #expect(FileManager.default.fileExists(atPath: url.path))
        try store.activate(bob)
        #expect(throws: RecipeImportError.self) { try store.socialMovie(current) }
        try store.activate(alice)
        let later = try store.socialReport(owner: alice, now: current.created.addingTimeInterval(86_401))
        #expect(later.tickets.first?.unavailable == true && later.tickets.first?.media == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(try store.socialReport(owner: alice, now: current.expires).tickets.isEmpty)
    }

    @Test func differentCreatorsAndTheSameCafeHaveSeparateRemovableCredits() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate("guest")
        let place = SocialMapPlace(id: "one", name: "Clover Coffee", address: "Eastside, Austin",
                                   latitude: 30, longitude: -97, coffeeCategory: true)
        let record = UUID()
        for number in 1...2 {
            var cafe = SocialCafe(name: place.name, tip: "Order \(number)")
            cafe.choose(place)
            var ticket = SocialTicket(owner: "guest", source: link + String(number), findings: .init(cafes: [cafe]))
            ticket.confirm(.selection)
            ticket = try store.submitSocial(ticket)
            ticket.complete(cafe.id, record: record)
            _ = try store.replaceSocial(ticket)
        }
        let rows = try store.socialReport(owner: "guest").tickets
        try #require(rows.count == 2)
        #expect(Set(rows.flatMap(\.cafeSources).map(\.tip)) == ["Order 1", "Order 2"])
        try store.discardSocial(rows[0])
        #expect(try store.socialReport(owner: "guest").tickets == [rows[1]])
    }

    @Test func staleCallbacksCannotReviveACanceledOrExpiredDraft() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var ticket = SocialTicket(owner: alice, source: link, findings: findings)
        ticket.confirm(.whenReady)
        let first = try store.submitSocial(ticket)
        try store.discardSocial(first)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(first) }
        #expect(try store.socialReport(owner: alice).tickets.isEmpty)
        var second = SocialTicket(owner: alice, source: link, findings: findings)
        second.confirm(.whenReady)
        let another = try store.submitSocial(second)
        let later = date.addingTimeInterval(8 * 86_400)
        #expect(try store.socialReport(owner: alice, now: later).tickets.isEmpty)
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(another) }
    }

    @MainActor @Test func aMixedCaptionCannotRecoverAnItemRejectedByTheSenderAfterDeferral() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let blank = SocialTicket(owner: alice, source: link, findings: .init())
        let host = SocialHostEvidence(caption: "Private wording from the sender",
            evidence: [.init(kind: .slide, position: 1, text: "External use only")], incomplete: false)
        let request = try #require(SocialPostRequest(blank, inbox: store, directShare: true, host: host, allowDevice: true))
        let preview = try earlyCafeList().findings
        let first = try #require(try request.proposal(blank, reading: .init(findings: preview, stage: .caption),
                                                     finishing: false, shared: true)).ticket
        var queued = first
        queued.saveWhenReady(continuing: first)
        _ = try store.submitSocial(queued)
        let pending = try #require(store.socialReport(owner: alice).tickets.first)
        let saved = String(decoding: try JSONEncoder().encode(pending), as: UTF8.self)
        #expect(!saved.contains(host.caption) && !saved.contains("External use only"))
        var full = preview
        full.awaitingMedia = nil
        full.recipes = findings.recipes
        #expect(full.recipes.first?.isCompleteForSocialSave == true)
        let resumed = try #require(SocialPostRequest(pending, inbox: store, allowDevice: true))
        var finished = try #require(try resumed.proposal(pending, reading: .init(findings: full, stage: .video),
                                                        finishing: true, shared: true)).ticket
        #expect(finished.findings.recipes.isEmpty)
        try #require(finished.findings.cafes.count == 1)
        finished.findings.cafes[0].resolve([.init(id: "exact", name: "Spruce Coffee",
            address: "45 Dock St, Riverfront, Everett", latitude: 47, longitude: -122, coffeeCategory: true)])
        #expect(finished.readyIDs(automatic: true) == [finished.findings.cafes[0].id])
        #expect(try store.replaceSocial(finished).findings.recipes.isEmpty)
    }

    @MainActor @Test func leavingBeforeTheFirstPageKeepsFictionalPlacesOutOfMapsAcrossAnOfflineRetry() async throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let blank = SocialTicket(owner: alice, source: link, findings: .init())
        let host = SocialHostEvidence(caption: "Fictional cafe from our storyboard", evidence: [], incomplete: false)
        let request = try #require(SocialPostRequest(blank, inbox: store, directShare: true, host: host, allowDevice: true))
        var waiting = request.applyingSenderChecks(to: blank)
        waiting.requestPreview()
        waiting.readOnDevice = true
        var pending = try store.submitSocial(waiting)
        pending.interruptRead(URLError(.notConnectedToInternet))
        _ = try store.replaceSocial(pending)
        let retry = try #require(store.socialReport(owner: alice).tickets.first)
        #expect(retry.waitingForConnection && retry.senderRejections.cafes && !retry.senderRejections.recipes)
        #expect(!String(decoding: try JSONEncoder().encode(retry), as: UTF8.self).contains(host.caption))

        let credit = try #require(earlyCafeList().findings.credit)
        let place = SocialCafe(name: "Juniper Coffee", city: "Austin", area: "Eastside")
        let page = SocialPublicPost(page: request.link, credit: credit,
            caption: "📍 Juniper Coffee | Eastside | Austin\nRecipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.",
            movie: URL(string: "https://scontent.cdninstagram.com/synthetic.mp4"), venueToCheck: place)
        let reader = SocialDeviceReader(load: { _ in page }, senderRejections: retry.senderRejections,
            searchVenue: { _ in Issue.record("Looked up a rejected cafe."); return [] },
            inspect: { _ in .init(framesDecoded: 1) })
        let checked = try await reader.read(request.link, owner: alice, inbox: store, finalOnly: true)
        #expect(checked.findings.cafes.isEmpty)
        let resumed = try #require(SocialPostRequest(retry, inbox: store, allowDevice: true))
        let finished = try #require(try resumed.proposal(retry, reading: checked, finishing: true, shared: true)).ticket
        let drink = try #require(finished.findings.recipes.first)
        #expect(finished.readyIDs(automatic: true) == [drink.id])
        #expect(finished.senderRejections.isEmpty && !finished.needsLookup)
        var wrong = finished
        wrong.findings.cafes = [place]
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(wrong) }
        #expect(try store.replaceSocial(finished).valid)
    }

    @MainActor @Test func senderChecksAreScopedToAnAuthorizedPendingReadAndAnIncompleteShareNeedsReview() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let blank = SocialTicket(owner: alice, source: link, findings: .init())
        let host = SocialHostEvidence(caption: "Fictional place", evidence: [], incomplete: true)
        let request = try #require(SocialPostRequest(blank, inbox: store, directShare: true, host: host, allowDevice: true))
        let otherOwner = SocialTicket(owner: bob, source: link, findings: .init())
        let anotherLink = SocialTicket(owner: alice, source: "https://www.instagram.com/reel/Another", findings: .init())
        #expect(request.applyingSenderChecks(to: otherOwner) == otherOwner)
        #expect(request.applyingSenderChecks(to: anotherLink) == anotherLink)
        var pending = request.applyingSenderChecks(to: blank)
        pending.requestPreview()
        #expect(!pending.valid)
        pending.readOnDevice = true
        let stored = try store.submitSocial(pending)
        var stripped = stored
        stripped.confirm(.linkOnly)
        stripped.requestPreview()
        stripped.readOnDevice = true
        #expect(throws: RecipeImportError.self) { try store.replaceSocial(stripped) }
        var final = stored
        var result = findings
        result.credit = try earlyCafeList().findings.credit
        final.finishPost(result)
        #expect(final.findings.cafes.isEmpty && final.findings.recipes.count == 1)
        #expect(final.findings.incomplete && final.readyIDs(automatic: true).isEmpty)
        #expect(try store.replaceSocial(final).valid)
    }

    @Test func aFailedFinalReadKeepsAnExplicitBranchWhileEveryUnconfirmedRowWaits() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var live = try earlyCafeList()
        live.findings.recipes = findings.recipes
        let chosen = SocialMapPlace(id: "chosen", name: "Spruce Coffee", address: "42 Wharf St, Riverfront, Everett",
                                    latitude: 47, longitude: -122, coffeeCategory: true)
        live.findings.cafes[0].choose(chosen)
        let confirmed = live.findings.cafes[0].id
        live.findings.cafes.append(SocialCafe(name: "Another Coffee", city: "Everett", area: "Waterfront"))
        live.finalReadUnavailable()
        #expect(live.findings.awaitingMedia != true && live.findings.incomplete)
        live.confirm(.whenReady)
        var stored = try store.submitSocial(live)
        stored.findings.cafes[1].resolve([.init(id: "later", name: "Another Coffee", address: "12 Pier St, Waterfront, Everett",
                                                latitude: 47, longitude: -122, coffeeCategory: true)])
        #expect(stored.findings.cafes[1].chosen != nil && stored.findings.recipes[0].isCompleteForSocialSave)
        #expect(stored.readyIDs(automatic: true) == [confirmed])
        stored.complete(confirmed, record: UUID())
        #expect(try store.replaceSocial(stored).readyIDs(automatic: true).isEmpty)
    }

    @MainActor @Test func aSenderTitleIsStillExcludedBeforeMapsOnADeferredRetry() async throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let host = SocialHostEvidence(caption: "", evidence: [.init(kind: .slide, position: 1,
            text: "Song: Harbor Lantern Cafe")], incomplete: false)
        let initial = SocialTicket(owner: alice, source: link, findings: .init())
        let share = try #require(SocialPostRequest(initial, inbox: store, directShare: true, host: host, allowDevice: true))
        var blank = share.applyingSenderChecks(to: initial)
        blank.requestPreview()
        blank.readOnDevice = true
        var pending = try store.submitSocial(blank)
        pending.interruptRead(URLError(.notConnectedToInternet))
        _ = try store.replaceSocial(pending)
        let retry = try #require(store.socialReport(owner: alice).tickets.first)
        #expect(retry.senderRejections.excludes("2. HARBOR LANTERN CAFE"))
        #expect(!retry.senderRejections.excludes("Harbor Lantern Cafe Annex"))
        let encoded = String(decoding: try JSONEncoder().encode(retry), as: UTF8.self)
        #expect(!encoded.lowercased().contains("lantern"))
        let exported = try #require(store.socialExport(owner: alice).tickets.first)
        #expect(exported.senderRejections.isEmpty)

        let request = try #require(SocialPostLink(link))
        let credit = try #require(earlyCafeList().findings.credit)
        let wrong = SocialCafe(name: "Harbor Lantern Cafe", city: "Everett", area: "Riverfront")
        let page = SocialPublicPost(page: request, credit: credit,
            caption: "📍 Harbor Lantern Cafe | Riverfront | Everett",
            movie: URL(string: "https://scontent.cdninstagram.com/synthetic.mp4"), venueToCheck: wrong)
        let reader = SocialDeviceReader(load: { _ in page }, senderRejections: retry.senderRejections,
            searchVenue: { _ in Issue.record("Looked up the title as a cafe."); return [] },
            inspect: { _ in .init(framesDecoded: 1) })
        let checked = try await reader.read(request, owner: alice, inbox: store, finalOnly: true)
        #expect(checked.findings.cafes.isEmpty)
        var completed = retry
        completed.finishPost(.init(cafes: [wrong, .init(name: "Spruce Coffee")], credit: credit))
        #expect(completed.findings.cafes.map(\.name) == ["Spruce Coffee"])
        #expect(completed.senderRejections.isEmpty)
        var invalid = completed
        invalid.findings.cafes = [wrong]
        #expect(!retry.permitsReadResult(invalid))
        #expect(try store.replaceSocial(completed).valid)
    }

    @Test func titleComparisonsAreScopedBoundedAndRemovedWhenTheReadEnds() throws {
        let veto = SocialReader.rejections("Music: Hazel Cafe", [])
        func ticket(_ rejection: SocialReader.Rejections) -> SocialTicket {
            var pending = SocialTicket(owner: alice, source: link, findings: .init())
            pending.retainSenderChecks(rejection, incomplete: false)
            pending.requestPreview()
            pending.readOnDevice = true
            return pending
        }
        var first = ticket(veto)
        let second = ticket(veto)
        let check = try #require(first.senderRejections.titleChecks[first.id]?.first)
        #expect(first.valid && second.valid)
        #expect(second.senderRejections.titleChecks[second.id]?.contains(check) == false)
        #expect(first.senderRejections.excludes("Song: Hazel Cafe"))
        let legacy = ticket(.init(recipes: true))
        let encoded = try JSONEncoder().encode(legacy)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("senderTitles"))
        #expect(try JSONDecoder().decode(SocialTicket.self, from: encoded) == legacy)
        #expect(!ticket(.init(titleChecks: [UUID(): [Data([1])]])).valid)
        let excessive = Set((0..<256).map { "title \($0)" })
        #expect(!ticket(.init(objects: excessive)).valid)
        first.finishPreview(nil)
        #expect(first.valid && first.action == .linkOnly && first.senderRejections.isEmpty)
    }

    @Test func pendingAliasesRetainIndependentTitleChecksAndPreserveUnrelatedNames() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var first = try earlyCafeList()
        first.retainSenderChecks(SocialReader.rejections("Book: Clover Cafe", []), incomplete: false)
        first.saveWhenReady(continuing: first)
        let prior = try store.submitSocial(first)
        var second = SocialTicket(owner: alice, source: "https://www.instagram.com/share/reel/Second", findings: .init())
        second.retainSenderChecks(SocialReader.rejections("Album: Pine Coffee", []), incomplete: false)
        second.requestPreview()
        second.readOnDevice = true
        var alias = try store.submitSocial(second)
        var read = prior.findings
        read.awaitingMedia = nil
        alias.finishPost(read)
        let joined = try store.replaceSocial(alias)
        #expect(joined.id == prior.id && joined.media == .preview)
        #expect(joined.senderRejections.excludes("Clover Cafe"))
        #expect(joined.senderRejections.excludes("Pine Coffee"))
        #expect(!joined.senderRejections.excludes("Spruce Coffee"))
        #expect(joined.findings.cafes.map(\.name) == ["Spruce Coffee"])
        #expect(!joined.permitsReadResult(prior))
        #expect(try store.socialReport(owner: alice).tickets == [joined])
        var finished = joined
        read.cafes += [.init(name: "Clover Cafe"), .init(name: "Pine Coffee")]
        finished.finishPost(read)
        #expect(finished.findings.cafes.map(\.name) == ["Spruce Coffee"])
        #expect(finished.senderRejections.isEmpty)
        #expect(try store.replaceSocial(finished).valid)
    }

    @Test func aSecondShortShareCannotLoseItsVetoWhenJoiningAPendingCaption() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let first = try earlyCafeList()
        var next = first
        next.saveWhenReady(continuing: first)
        let prior = try store.submitSocial(next)
        var other = SocialTicket(owner: alice, source: "https://www.instagram.com/share/reel/Second", findings: .init())
        other.retainSenderChecks(.init(recipes: true), incomplete: false)
        other.requestPreview()
        other.readOnDevice = true
        var duplicate = try store.submitSocial(other)
        var result = first.findings
        result.awaitingMedia = nil
        duplicate.finishPost(result)
        let merged = try store.replaceSocial(duplicate)
        #expect(merged.id == prior.id && merged.senderRejections.recipes)
        #expect(try store.socialReport(owner: alice).tickets == [merged])
        var ready = merged
        result.recipes = findings.recipes
        ready.finishPost(result)
        #expect(ready.findings.recipes.isEmpty && ready.findings.cafes.count == 1)
    }

    @Test func markedPreparationCoalescesOnlyWithTheExactLinkedBatch() throws {
        let credit = try #require(earlyCafeList().findings.credit)
        let heading = RecipePart(name: "Weekend ideas", items: [
            .init(name: "Garden syrup:"), .parse("70 g cane sugar"), .parse("80 ml water"),
            .parse("3 mint leaves")
        ], steps: ["Simmer and strain."])
        let early = RecipeImport(source: link, creator: credit.handle, drink: heading, warnings: ["Check the herbs."])
        let batch = RecipePart(name: "garden syrup", items: [
            .parse("70 g cane sugar"), .parse("80 ml water"), .init(name: "mint", amount: 3, unit: "leaves")
        ], steps: heading.steps)
        let cup = RecipePart(name: "Mint Tea", items: [
            .parse("110 ml tea"), .init(name: batch.name, amount: 20, unit: "ml", componentID: batch.id)
        ], steps: ["Stir together."])
        let drink = RecipeImport(source: link, creator: credit.handle, drink: cup, components: [batch],
                                 warnings: ["Check the tea."])
        func preview(_ original: RecipeImport) -> SocialTicket {
            SocialTicket(owner: alice, source: link, findings: .init(recipes: [original], credit: credit, awaitingMedia: true))
        }
        for scenario in ["match", "verbatim", "unmarked", "named", "quantity", "other herb", "unit",
                         "steps", "tools", "version", "stored use", "extra use", "no link", "different title",
                         "no preparation", "other title", "saved ingredient", "ordinary unit"] {
            var original = early
            var later = drink
            switch scenario {
            case "verbatim": later.components[0].items[2] = .parse("3 mint leaves")
            case "unmarked": original.drink.items[0].name = "Garden syrup"
            case "named": original.drink.name = "Cloud Matcha"
            case "quantity": later.components[0].items[2].amount = 4
            case "other herb": later.components[0].items[2].name = "lemon balm"
            case "unit": later.components[0].items[2].unit = "sprigs"
            case "steps": later.components[0].steps.append("Chill.")
            case "tools": original.drink.tools = ["Strainer"]
            case "version": original.drink.items[0].savedVersionID = UUID()
            case "stored use": later.drink.items[1].savedVersionID = UUID()
            case "extra use": later.drink.items.append(.parse("10 ml garden syrup"))
            case "no link": later.drink.items[1].componentID = nil
            case "different title": later.components[0].name = "garden-syrup"
            case "no preparation":
                original.drink.steps = ["Stir and serve."]
                later.components[0].steps = original.drink.steps
            case "other title":
                original.drink.items[0].name = "Garden syrup concentrate:"
            case "saved ingredient": original.drink.items[1].savedVersionID = UUID()
            case "ordinary unit":
                original.drink.items[3].name = "mint ml"
                later.components[0].items[2].unit = "ml"
            default: break
            }
            let first = preview(original)
            let result = SocialFindings(recipes: [later], credit: credit)
            var shown = first
            shown.checkVideo(.init(findings: result, stage: .frames), against: first)
            shown.confirm(.whenReady)
            var deferred = first
            deferred.saveWhenReady(continuing: first)
            deferred = try JSONDecoder().decode(SocialTicket.self, from: JSONEncoder().encode(deferred))
            deferred.finishPost(result)
            for ticket in [shown, deferred] {
                #expect(ticket.valid && ticket.id == first.id && ticket.created == first.created)
                #expect(ticket.findings.incomplete && ticket.readyIDs(automatic: true).isEmpty)
                #expect(ticket.draftForConfirmation == nil && ticket.captionForConfirmation == nil)
                if scenario == "match" || scenario == "verbatim" {
                    #expect(ticket.findings.recipes.count == 1)
                    let item = try #require(ticket.findings.recipes.first { $0.id == later.id })
                    #expect(item.drink == cup && item.selected == later.components)
                    #expect(item.warnings.contains("Check the herbs.") && item.warnings.contains("Check the tea."))
                } else {
                    #expect(ticket.findings.recipes.count == 2)
                    #expect(ticket.findings.recipes.contains { $0.id == original.id && $0.drink == original.drink })
                }
            }
        }
        let first = preview(early)
        let full = SocialPostReader.Reading(findings: .init(recipes: [drink], credit: credit), stage: .video)
        for choice in ["open", "edit", "exclude", "review"] {
            var kept = first
            if choice == "edit" { kept.findings.recipes[0].drink.items[2].amount = 60 }
            if choice == "exclude" { kept.excluded.insert(early.id) }
            if choice == "review" { kept.reviewed.insert(early.id) }
            let original = kept.findings.recipes[0].drink
            kept.checkVideo(full, against: first, keepRecipeCard: choice == "open")
            #expect(kept.findings.recipes.first?.drink == original)
            #expect(kept.findings.recipes.last?.components.first?.included == false)
        }

        var saved = first
        saved.reviewed.insert(early.id)
        saved.confirm(.selection)
        saved.complete(early.id, record: UUID())
        let receipt = saved
        saved.checkVideo(full, against: first)
        #expect(saved == receipt)

        var edited = first
        edited.findings.recipes[0].drink.name = "My private notes"
        let rejected = SocialPostReader.Reading(findings: .init(credit: credit), stage: .frames, rejected: .init(recipes: true))
        edited.checkVideo(rejected, against: first)
        #expect(edited.findings.recipes.map(\.drink.name) == ["My private notes"])
        #expect(edited.selectedIDs.isEmpty)
    }

    @MainActor @Test func aPreviewedPreparationCanAppearInsideTheDrinkWithoutAnExtraStandaloneCard() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        let credit = try #require(earlyCafeList().findings.credit)
        let part = RecipePart(name: "Fig syrup", items: [.parse("60 g figs"), .parse("90 ml water")],
                              steps: ["Simmer, then strain."])
        var syrup = RecipeImport(source: link, creator: credit.handle, drink: part, asComponent: true)
        syrup.warn("Check the fruit.")
        var first = SocialTicket(owner: alice, source: link, findings: .init(recipes: [syrup], credit: credit))
        first.findings.awaitingMedia = true
        var later = part
        later.id = UUID()
        later.items[0].id = UUID()
        var dose = RecipePortion.parse("15 ml fig syrup")
        dose.componentID = later.id
        let drink = RecipePart(name: "Fig tea", items: [.parse("180 ml tea"), dose], steps: ["Stir together."])
        let linked = RecipeImport(source: link, creator: credit.handle, drink: drink, components: [later])
        for change in ["none", "method", "amount", "yield", "reference", "creator", "use"] {
            var full = linked
            switch change {
            case "method": full.components[0].steps = ["Heat until thick."]
            case "amount": full.components[0].items[0].amount = 70
            case "yield": full.components[0].yield = "4 drinks"
            case "reference": full.drink.items[1].componentID = nil
            case "creator": full.creator = "another"
            case "use": full.drink.items[1].amount = nil
            default: break
            }
            let result = SocialFindings(recipes: [full], credit: credit)
            var shown = first
            shown.checkVideo(.init(findings: result, stage: .video), against: first)
            shown.confirm(.whenReady)
            var deferred = first
            deferred.saveWhenReady(continuing: first)
            deferred.finishPost(result)
            for ticket in [shown, deferred] {
                #expect(ticket.readyIDs(automatic: true).isEmpty)
                #expect(ticket.findings.incomplete)
                if change == "none" {
                    #expect(ticket.findings.recipes.count == 1)
                    let only = try #require(ticket.findings.recipes.first)
                    #expect(only.drink == drink && only.selected == [later])
                    #expect(only.warnings.contains("Check the fruit."))
                    #expect(only.id == linked.id && ticket.valid)
                    let saved = HomeRecipeWorkspaceStore(root: store.root)
                    saved.activate(.guest)
                    let id = try saved.accept(only, owner: .guest)
                    let batch = try #require(saved.workspace.libraryItems.first { $0.isComponent })
                    #expect(saved.workspace.record(id)?.original?.content.ingredients.last?.recipe == batch.reference)
                    #expect(batch.versions.count == 1 && saved.workspace.libraryItems.count == 2)
                } else {
                    #expect(ticket.findings.recipes.contains { $0.drink == part && $0.asComponent })
                }
            }
        }
        let read = SocialFindings(recipes: [linked], credit: credit)
        for name in [part.name.lowercased(), part.name.uppercased(), "Fig-syrup", "Fig syrup concentrate"] {
            var serving = linked
            serving.components[0].name = name
            serving.drink.items[1].name = name
            var preview = first
            let result = SocialFindings(recipes: [serving], credit: credit)
            preview.checkVideo(.init(findings: result, stage: .video), against: first)
            var laterRead = first
            laterRead.saveWhenReady(continuing: first)
            laterRead.finishPost(result)
            for ticket in [preview, laterRead] {
                let same = name.lowercased() == part.name.lowercased()
                #expect(ticket.findings.recipes.count == (same ? 1 : 2))
                #expect(ticket.readyIDs(automatic: true).isEmpty && ticket.findings.incomplete)
                if same {
                    #expect(ticket.findings.recipes.first?.selected.first?.name == name)
                    #expect(ticket.findings.recipes.first?.drink == serving.drink)
                }
            }
        }
        for choice in ["open", "edited", "excluded", "approved"] {
            var kept = first
            if choice == "edited" { kept.findings.recipes[0].drink.name = "My own syrup" }
            if choice == "approved" { kept.reviewed.insert(syrup.id) }
            if choice == "excluded" { kept.excluded.insert(syrup.id) }
            let original = kept.findings.recipes[0].drink
            kept.checkVideo(.init(findings: read, stage: .video), against: first, keepRecipeCard: choice == "open")
            #expect(kept.findings.recipes.first?.drink == original)
            #expect(kept.findings.recipes.last?.components.first?.included == false)
            #expect(kept.findings.incomplete)
        }
    }

    @MainActor @Test func anUnreadableAdvertisedTrackKeepsAUsefulCaptionForReview() async throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let source = try #require(SocialPostLink(link))
        let credit = try #require(earlyCafeList().findings.credit)
        let page = SocialPublicPost(page: source, credit: credit,
            caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.",
            movie: URL(string: "https://scontent.cdninstagram.com/clip.mp4"),
            subtitles: URL(string: "https://scontent.cdninstagram.com/clip.vtt"))
        let reader = SocialDeviceReader(load: { _ in page }, subtitles: { _ in [] },
                                        inspect: { _ in .init(framesDecoded: 3) })
        let checked = try await reader.read(source, owner: alice, inbox: store, finalOnly: true)
        #expect(checked.findings.recipes.first?.isCompleteForSocialSave == true)
        #expect(checked.findings.incomplete)
        #expect(checked.stage == .partial)
        var next = SocialTicket(owner: alice, source: link, findings: .init())
        next.requestPreview()
        next.readOnDevice = true
        next.finishPost(checked.findings)
        #expect(next.readyIDs(automatic: true).isEmpty)
    }

    @MainActor @Test func aDroppedDescriptionAlwaysPreventsAnAutomaticCaptionSave() async throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let source = try #require(SocialPostLink(link))
        let credit = try #require(earlyCafeList().findings.credit)
        let caption = "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice."
        for hasMovie in [false, true] {
            let page = SocialPublicPost(page: source, credit: credit, caption: caption,
                movie: hasMovie ? URL(string: "https://scontent.cdninstagram.com/synthetic.mp4") : nil,
                accessibilityText: String(repeating: "a", count: 901))
            let reader = SocialDeviceReader(load: { _ in page }, inspect: { _ in .init(framesDecoded: 1) })
            let checked = try await reader.read(source, owner: alice, inbox: store, finalOnly: true)
            #expect(checked.findings.recipes.first?.isCompleteForSocialSave == true)
            #expect(checked.findings.incomplete)
            var next = SocialTicket(owner: alice, source: link, findings: .init())
            next.requestPreview()
            next.readOnDevice = true
            next.finishPost(checked.findings)
            #expect(next.readyIDs(automatic: true).isEmpty)
        }
    }

    @Test func aPendingAliasCannotRemoveAnotherCreatorsBookmarkEvenDuringRecovery() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var bookmark = try earlyCafeList()
        bookmark.confirm(.linkOnly)
        let prior = try store.submitSocial(bookmark)
        let short = "https://www.instagram.com/share/reel/TimedOut"
        let alias = try #require(SocialPostLink(short))
        let conflict = try #require(SocialPreviewCredit(request: alias, original: short,
            resolved: "https://www.instagram.com/other/reel/Abcde"))
        var request = SocialTicket(owner: alice, source: short, findings: .init())
        request.requestPreview()
        request.readOnDevice = true
        var queued = try store.submitSocial(request)
        queued.interruptRead(queued.failedMedia(URLError(.timedOut), verified: conflict))
        let parked = try store.replaceSocial(queued)
        #expect(parked.action == .linkOnly && parked.source == short && parked.findings.credit == nil)
        let records = try store.socialReport(owner: alice).tickets
        #expect(records.count == 2 && records.contains(prior))
        // Simulate the window between writing a second file and cleanup.
        try store.socialDirectory(owner: alice) { directory in
            _ = try SocialFiles.write(queued, in: directory)
        }
        #expect(try store.socialReport(owner: alice).tickets.contains(prior))
    }

    @Test func recoveryCannotAssumeAReelCodeAloneEstablishedTheCreator() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var bookmark = try earlyCafeList()
        bookmark.confirm(.linkOnly)
        let prior = try store.submitSocial(bookmark)
        let original = try #require(prior.findings.credit)
        var rich = SocialTicket(owner: alice, source: original.canonical,
                                findings: .init(cafes: [.init(name: "Willow Coffee", city: "Everett")]))
        rich.confirm(.review)
        let stored = try store.socialDirectory(owner: alice) { directory in
            try SocialFiles.create(rich, directory: directory, movie: nil)
        }
        #expect(stored.creator == nil)
        for _ in 0..<2 {
            let records = try store.socialReport(owner: alice).tickets
            #expect(records.count == 2 && records.contains(prior) && records.contains(stored))
        }
    }

    @Test func aRereadOfAnEmptyAliasCannotDiscardAnotherPendingSendersRestrictions() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let credit = try #require(earlyCafeList().findings.credit)
        for vetoFirst in [true, false] {
            func enqueue(_ label: String, restricted: Bool) throws -> SocialTicket {
                let short = "https://www.instagram.com/share/reel/" + label
                var pending = SocialTicket(owner: alice, source: short, findings: .init())
                if restricted { pending.retainSenderChecks(.init(recipes: true), incomplete: true) }
                pending.requestPreview()
                pending.readOnDevice = true
                return try store.submitSocial(pending)
            }
            var a = try enqueue("FirstPending", restricted: vetoFirst)
            var b = try enqueue("OtherPending", restricted: !vetoFirst)
            a.interruptRead(a.failedMedia(URLError(.timedOut), verified: credit))
            let pending = try store.replaceSocial(a)
            #expect(pending.waitingForConnection)
            var found = SocialReader.read(source: b.source,
                caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
            found.credit = credit
            #expect(found.recipes.first?.isCompleteForSocialSave == true)
            b.finishPost(found)
            let held = try store.replaceSocial(b)
            #expect(held.readyIDs(automatic: true).isEmpty)
            #expect(held.findings.recipes.isEmpty)
            #expect(held.senderRejections.recipes && held.findings.incomplete)
            #expect(try store.socialReport(owner: alice).tickets == [held])
            try store.discardSocial(held)
        }
    }

    @Test func providerCancellationCannotTurnQueuedEvidenceIntoAReview() throws {
        let first = try earlyCafeList()
        var queued = first
        queued.saveWhenReady(continuing: first)
        #expect(queued.readOnDevice == true && !queued.needsLookup)
        let errors: [Error] = [CancellationError(), URLError(.cancelled), RecipeImportError.changedAccount]
        for error in errors {
            var next = queued
            next.interruptRead(error)
            #expect(next == queued)
        }
    }

    @Test func aSuccessfulSecondReadCanRescueTheFirstRequestWithoutBypassingEitherSender() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let credit = try #require(earlyCafeList().findings.credit)
        for block in [0, 1, 2] {
            func enqueue(_ index: Int) throws -> SocialTicket {
                let short = "https://www.instagram.com/share/reel/Entry\(index)"
                var ticket = SocialTicket(owner: alice, source: short, findings: .init())
                if block == index { ticket.retainSenderChecks(.init(cafes: true), incomplete: true) }
                ticket.requestPreview()
                ticket.readOnDevice = true
                return try store.submitSocial(ticket)
            }
            var first = try enqueue(1)
            var second = try enqueue(2)
            first.interruptRead(first.failedMedia(URLError(.timedOut), verified: credit))
            let pending = try store.replaceSocial(first)
            #expect(pending.waitingForConnection)
            var found = SocialReader.read(source: second.source,
                caption: "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice.")
            let original = try #require(found.recipes.first)
            found.credit = credit
            found.cafes = [.init(name: "Pine Coffee", city: "Somerton")]
            second.finishPost(found)
            let rescued = try store.replaceSocial(second)
            #expect(rescued.id == pending.id && rescued.source == pending.source)
            #expect(rescued.media == nil && rescued.action == .review && rescued.readyIDs(automatic: true).isEmpty)
            #expect(rescued.findings.recipes.first?.id == original.id)
            #expect(rescued.findings.recipes.first?.source == pending.source)
            #expect(rescued.findings.recipes.first?.creator == credit.handle)
            #expect(rescued.findings.cafes.count == (block == 0 ? 1 : 0))
            #expect(rescued.findings.incomplete && rescued.valid)
            let reloaded = RecipeInbox(root: store.root)
            #expect(try reloaded.socialReport(owner: alice).tickets == [rescued])
            #expect(throws: RecipeImportError.changedAccount) { try store.replaceSocial(pending) }
            try store.discardSocial(rescued)
        }
    }

    @MainActor @Test func aFailedVideoCannotFileAnOtherwiseAutomaticCaptionWithoutReview() async throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        let page = try #require(SocialPostLink(link))
        let credit = try #require(earlyCafeList().findings.credit)
        let text = "Recipe: Maple cold brew\n120 ml cold brew\n15 ml maple syrup\nStir over ice."
        let post = SocialPublicPost(page: page, credit: credit, caption: text,
                                    movie: URL(string: "https://scontent.cdninstagram.com/synthetic.mp4"))
        for timedOut in [true, false] {
            let reader = SocialDeviceReader(load: { _ in post }, inspect: { _ in
                if timedOut { throw URLError(.timedOut) }
                return .init(framesDecoded: 0)
            })
            let early = try await reader.read(page, owner: alice, inbox: store, finalOnly: false)
            let first = SocialTicket(owner: alice, source: link, findings: early.findings)
            #expect(early.stage == .caption && first.findings.recipes.first?.isCompleteForSocialSave == true)
            let final = try await reader.read(page, owner: alice, inbox: store, finalOnly: true, matching: credit)
            var pending = first
            pending.saveWhenReady(continuing: first)
            pending.finishPost(final.findings)
            pending.minimize()
            #expect(pending.findings.recipes.count == 1 && pending.findings.incomplete)
            #expect(pending.readyIDs(automatic: true).isEmpty && pending.valid)
            var live = first
            live.checkVideo(final, against: first)
            live.confirm(.whenReady)
            #expect(live.readyIDs(automatic: true).isEmpty)
        }
    }

    @MainActor @Test func aShortReelWithAConflictingCreatorCannotBorrowAnotherReceipt() throws {
        defer { try? FileManager.default.removeItem(at: store.root) }
        try store.activate(alice)
        var original = try earlyCafeList()
        original.findings.awaitingMedia = nil
        original.confirm(.review)
        let prior = try store.submitSocial(original)
        let short = "https://www.instagram.com/share/reel/SecondCreator"
        let alias = try #require(SocialPostLink(short))
        var blank = SocialTicket(owner: alice, source: short, findings: .init())
        let request = try #require(SocialPostRequest(blank, inbox: store, directShare: true, allowDevice: true))
        let same = SocialPostReader.Reading(findings: prior.findings, stage: .video)
        #expect(try request.proposal(blank, reading: same, finishing: false, shared: true)?.ticket == prior)
        var other = prior.findings
        let conflict = try #require(SocialPreviewCredit(request: alias, original: short,
            resolved: "https://www.instagram.com/another/reel/Abcde"))
        other.credit = conflict
        let reading = SocialPostReader.Reading(findings: other, stage: .video)
        #expect(throws: RecipeImportError.self) {
            try request.proposal(blank, reading: reading, finishing: false, shared: true)
        }
        blank.requestPreview()
        blank.readOnDevice = true
        var queued = try store.submitSocial(blank)
        queued.finishPost(other)
        let parked = try store.replaceSocial(queued)
        #expect(parked.id == blank.id && parked.source == short && parked.action == .linkOnly)
        #expect(parked.findings.isEmpty && parked.findings.credit == nil && parked.readyIDs(automatic: true).isEmpty)
        let records = try store.socialReport(owner: alice).tickets
        #expect(records.count == 2 && records.contains(prior) && records.contains(parked))
    }

    @Test func aNewPrintedStreetCanRefineAnEmptyTagButNeverReplaceAConfirmedBranch() throws {
        var first = try earlyCafeList()
        first.findings.cafes[0].tag = .init(street: "", district: "Riverfront", alternateName: nil)
        let previous = first.findings.cafes[0]
        var printed = SocialCafe(name: previous.name, city: previous.city, area: previous.area)
        printed.tag = .init(street: "88 Cove Avenue", district: previous.area, alternateName: nil, cityOnly: true)
        let later = SocialFindings(cafes: [printed], credit: first.findings.credit)
        var live = first
        live.checkVideo(.init(findings: later, stage: .video), against: first)
        #expect(live.findings.cafes.map(\.id) == [previous.id])
        #expect(live.findings.cafes.first?.tag == printed.tag)
        #expect(live.findings.cafes.first?.chosen == nil && live.findings.cafes.first?.requiresLocationConfirmation == true)
        let chosen = SocialMapPlace(id: "mine", name: previous.name, address: "11 Cove Ave, Everett",
                                     latitude: 40, longitude: -82, coffeeCategory: true)
        var picked = first
        picked.findings.cafes[0].choices = [chosen]
        picked.findings.cafes[0].selectedID = chosen.id
        picked.findings.cafes[0].confirmedManually = true
        picked.checkVideo(.init(findings: later, stage: .video), against: first)
        #expect(picked.findings.cafes.map(\.chosen) == [chosen])
        #expect(picked.findings.cafes.first?.tag == previous.tag)
    }

    @Test func aPrintedAddressAndDistrictCanCompleteAnEmptyTagInOneRead() throws {
        var initial = try earlyCafeList()
        initial.findings.cafes[0].area = ""
        initial.findings.cafes[0].tag = .init(street: "", district: "", alternateName: nil)
        let earlier = initial.findings.cafes[0]
        var later = SocialCafe(name: earlier.name, city: earlier.city, area: "Harbor")
        later.tag = .init(street: "31 Water Lane", district: "Harbor", alternateName: nil, cityOnly: true)
        let final = SocialFindings(cafes: [later], credit: initial.findings.credit)
        var live = initial
        live.checkVideo(.init(findings: final, stage: .video), against: initial)
        #expect(live.findings.cafes.map(\.id) == [earlier.id])
        #expect(live.action == nil && !live.valid)
        live.confirm(.review)
        #expect(live.action == .review)
        var queued = initial
        queued.saveWhenReady(continuing: initial)
        queued.finishPost(final)
        for result in [live, queued] {
            #expect(result.findings.cafes.map(\.query) == [later.query])
            #expect(result.findings.cafes.first?.tag == later.tag)
            #expect(result.findings.cafes.first?.requiresLocationConfirmation == true)
            #expect(result.readyIDs(automatic: true).isEmpty)
            #expect(result.valid)
        }
    }

    @Test func aPrivateAddressDisclaimerOnAnotherTrackCanRetractAnEarlyVenue() throws {
        let first = try earlyCafeList()
        let frame = SocialEvidence(kind: .frame, position: 6, text: "Spruce Coffee\n26 Main Street, Evergreen")
        let voice = SocialEvidence(kind: .speech, position: 9, text: "This is my home address.")
        let rejection = SocialReader.rejections("", [frame, voice])
        #expect(rejection.cafes && !rejection.recipes)
        var live = first
        let final = SocialFindings(credit: first.findings.credit)
        live.checkVideo(.init(findings: final, stage: .video, rejected: rejection), against: first)
        #expect(live.findings.cafes.isEmpty && !live.needsLookup)
        #expect(!SocialReader.rejections("Making my favorite latte at home.", [frame]).cafes)
    }
}
#endif
