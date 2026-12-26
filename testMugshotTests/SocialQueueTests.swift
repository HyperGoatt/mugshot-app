#if DEBUG
import Foundation
import Testing
@testable import testMugshot

struct SocialQueueTests {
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
}
#endif
